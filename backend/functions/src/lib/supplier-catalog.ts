import { supplierSchema } from "./providers/commerce";
import { FieldValue } from "firebase-admin/firestore";
import { GoogleAuth } from "google-auth-library";
import { z } from "zod";
import sharp from "sharp";
import { buildFirebaseMediaDownloadUrl } from "./image-cdn";
import { db, storage } from "../firebase";
import { badRequest, conflict, notFound, serviceUnavailable } from "./errors";
import { COLLECTIONS, mapProduct, ProductPreorderSchema, serverTimestamp } from "./firestore";
import { getMarketExchangeRates } from "./market-insights";
import { fetchSupplierProduct, parseSupplierLink, type SupplierProduct } from "./providers/supplier-catalog";
import { purchaseRef } from "./purchasing";
import { hashValue, newId } from "./utils";

const amount = z.number().int().nonnegative().max(100_000_000);
const pricing = z.object({ cargoMnt: amount, markupMnt: amount });
export const SupplierImportSchema = pricing.extend({
    link: z.string().trim().min(1).max(2048),
    preorder: ProductPreorderSchema,
    translate: z.boolean().default(true),
});

const sourceSchema = pricing.extend({
    supplier: supplierSchema.optional(),
    alibabaPath: z.string().optional(),
    goodsId: z.string(),
    variants: z.array(z.object({ skuId: z.string(), specId: z.string().optional(), size: z.string(), label: z.string() })),
});

// Firestore allows customers to read active product documents directly. Keep
// supplier IDs, cost inputs and original labels in a server-only collection.
const sources = () => db.collection("pinduoduoSources");
const productRef = (id: string) => db.collection(COLLECTIONS.products).doc(id);

export async function translateListing(texts: string[]) {
    try {
        const auth = new GoogleAuth({ scopes: ["https://www.googleapis.com/auth/cloud-translation"] });
        const response = await auth.request<unknown>({
            url: "https://translation.googleapis.com/language/translate/v2",
            method: "POST", timeout: 10000,
            data: { q: texts, target: "mn", source: "zh-CN", format: "text" },
        });
        const { data } = z.object({
            data: z.object({ translations: z.array(z.object({ translatedText: z.string().trim().min(1) })).length(texts.length) }),
        }).parse(response.data);
        return data.translations.map((entry) => entry.translatedText);
    } catch {
        serviceUnavailable("translation_unavailable", "Could not translate the product into Mongolian");
    }
}

async function cnySellRate() {
    const rates = await getMarketExchangeRates();
    const rate = rates?.rates.find((entry) => entry.currency === "CNY")?.sellRate;
    if (!rate || !Number.isFinite(rate) || !rates || Date.now() - Date.parse(rates.fetchedAt) > 24 * 3600_000) {
        serviceUnavailable("cny_rate_unavailable", "A recent Khan Bank CNY selling rate is required");
    }
    return rate;
}

export function supplierQuote(
    listing: SupplierProduct,
    source: z.infer<typeof sourceSchema>,
    rate: number,
    reserved: Record<string, number>,
) {
    // The storefront prices a product once. Cover the most expensive approved
    // option and never introduce a new variant without staff review.
    const byId = new Map(listing.variants.map((v) => [v.skuId, v]));
    const available: Record<string, number> = {};
    const stock: Record<string, number> = {};
    const pricesFen: Record<string, number> = {};
    let maxFen = 0;
    for (const { skuId, size, label, specId } of source.variants) {
        const variant = byId.get(skuId);
        const match = variant?.label === label && (!specId || specId === variant.specId) ? variant : undefined;
        available[size] = match?.stock ?? 0;
        stock[size] = Math.max(0, available[size] - (reserved[size] ?? 0));
        pricesFen[size] = match?.priceFen ?? 0;
        maxFen = Math.max(maxFen, pricesFen[size]);
    }
    const price = maxFen ? Math.ceil(maxFen * rate / 100) + source.cargoMnt + source.markupMnt : null;
    if (price != null && (!Number.isSafeInteger(price) || price > 2_000_000_000)) {
        badRequest("invalid_supplier_price", "Supplier price is outside the supported range");
    }
    return { price, stock, available, pricesFen, maxFen, rate };
}

// Serve catalog media from our own bucket. Supplier URLs are already restricted
// to HTTPS image hosts by the provider. Never follow a CDN redirect.
async function importPhotos(urls: string[], productIds: string[]) {
    const bucket = storage.bucket();
    const photos: Array<{ data: Buffer; sortOrder: number }> = [];
    const signal = AbortSignal.timeout(15_000);
    const maxBytes = 8 * 1024 * 1024;
    for (let start = 0; start < Math.min(urls.length, 8); start += 2) {
        const batch = await Promise.allSettled(urls.slice(start, start + 2).map(async (url, index) => {
            const response = await fetch(url, { redirect: "error", signal });
            if (!response.ok || !response.body || Number(response.headers.get("content-length")) > maxBytes) {
                throw new Error("Invalid image response");
            }
            const chunks: Uint8Array[] = [];
            let size = 0;
            for await (const chunk of response.body) {
                size += chunk.length;
                if (size > maxBytes) throw new Error("Image too large");
                chunks.push(chunk);
            }
            const photo = await sharp(Buffer.concat(chunks), { limitInputPixels: 25_000_000 })
                .rotate().resize(1600, 1600, { fit: "inside", withoutEnlargement: true }).jpeg({ quality: 88 }).toBuffer();
            return { data: photo, sortOrder: start + index };
        }));
        for (const entry of batch) if (entry.status === "fulfilled") photos.push(entry.value);
        if (signal.aborted) break;
    }
    if (!photos.length) serviceUnavailable("supplier_photos_unavailable", "No product photos could be imported");
    // Each color is editable independently. Removing a photo from one draft
    // must not delete a sibling's original, or violate primary image uniqueness.
    const images = new Map<string, { url: string; sortOrder: number }[]>();
    for (let offset = 0; offset < productIds.length; offset += 4) {
        await Promise.all(productIds.slice(offset, offset + 4).map(async (id) => {
            const saved = await Promise.all(photos.map(async ({ data, sortOrder }) => {
                const token = newId();
                const path = "products/" + id + "/" + token + ".jpg";
                await bucket.file(path).save(data, {
                    resumable: false, metadata: { contentType: "image/jpeg", metadata: { firebaseStorageDownloadTokens: token } },
                });
                return { url: buildFirebaseMediaDownloadUrl(bucket.name, path, token), sortOrder };
            }));
            images.set(id, saved);
        }));
    }
    return images;
}

// Both native apps decode these exact ProductSize values. Inventory is keyed
// by size alone, so colors must be independently stocked products.
const nativeSizes = ["ONE", "XS", "S", "M", "L", "XL", "XXL", "XXXL", "XXXXL",
    "28", "30", "32", "34", "35", "36", "37", "38", "39", "40", "41", "42", "43", "44", "45", "46"];

export function groupOptions(listing: SupplierProduct) {
    const groups = new Map<string, z.infer<typeof sourceSchema>["variants"]>();
    for (const { skuId, label, specId } of listing.variants) {
        const parts = label.split(" / ");
        const sizes = parts.map((part) => part.toUpperCase().replace(/[【(（\[].*$/, "").trim()
            .replace(/^(均码|均碼|ONE SIZE|FREE SIZE)$/, "ONE").replace(/^([2-4])XL$/, (_, n) => "X".repeat(Number(n)) + "L"));
        const index = sizes.findIndex((size) => nativeSizes.includes(size));
        if (index === -1 && (parts.length > 1 || /^\d+|^[A-Z]+$/i.test(label))) {
            badRequest("unsupported_supplier_size", "A supplier size is unsupported by REFLEX");
        }
        const size = sizes[index] ?? "ONE";
        const color = parts.filter((_, i) => i !== index).join(" / ");
        const group = groups.get(color) ?? [];
        if (group.some((v) => v.size === size)) badRequest("duplicate_supplier_size", "Ambiguous supplier sizes");
        group.push({ skuId, size, label, ...(specId ? { specId } : {}) });
        groups.set(color, group);
    }
    if (groups.size > 20) badRequest("too_many_colors", "At most 20 colors can be imported at once");
    return Array.from(groups, ([color, variants]) => ({
        color, variants: variants.sort((a, b) => nativeSizes.indexOf(a.size) - nativeSizes.indexOf(b.size)),
    }));
}

export async function importSupplierProduct(input: z.infer<typeof SupplierImportSchema>, actorUid: string) {
    const { supplier, goodsId } = parseSupplierLink(input.link);
    const id = hashValue(supplier + ":" + goodsId).slice(0, 32);
    const ref = productRef(id);
    if ((await ref.get()).exists) conflict("already_imported", "Product already imported", { productId: id });
    const listing = await fetchSupplierProduct(goodsId, supplier);
    const groups = groupOptions(listing);
    const rate = await cnySellRate();
    const description = listing.description.replace(/<[^>]*>/g, " ").trim().slice(0, 4000);
    const texts = [listing.title, ...groups.map((g) => g.color || "-"), ...(description ? [description] : [])];
    const copy = input.translate ? await translateListing(texts) : texts;
    const drafts = groups.map(({ color, variants }, i) => {
        const colorName = color ? copy[i + 1] : "";
        const productId = i ? hashValue(id + ":" + color).slice(0, 32) : id;
        const source = { supplier, goodsId, ...pricing.parse(input), variants,
            ...(supplier === "alibaba" ? { alibabaPath: new URL(input.link).pathname } : {}) };
        const { price, stock, available, pricesFen, maxFen, rate: sellRate } = supplierQuote(listing, source, rate, {});
        return {
            productId, source: { ...source, actorUid, pricesFen, maxFen, sellRate },
            fields: {
                name: colorName ? copy[0] + " · " + colorName : copy[0], description: description ? copy.at(-1) : "",
                price, sizes: variants.map((v) => v.size), colors: colorName ? [colorName] : [], stock, preorder: input.preorder,
                status: "draft", active: false, isActive: false, sortOrder: 0,
            },
            available,
        };
    });
    const images = await importPhotos(listing.images, drafts.map((draft) => draft.productId));
    const syncedAt = Date.now();
    await db.runTransaction(async (tx) => {
        if ((await tx.get(ref)).exists) conflict("already_imported", "Product already imported", { productId: id });
        for (const { productId, source, fields, available } of drafts) {
            tx.set(sources().doc(productId), source);
            tx.set(productRef(productId), {
                ...fields, images: images.get(productId), preorderInventory: { syncedAt, available, reserved: {} },
                createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
            });
        }
    });
    return { ...mapProduct(id, (await ref.get()).data() || {}), isSupplierManaged: true };
}

export const SupplierInventorySchema = z.object({
    syncedAt: z.number(),
    available: z.record(z.number().int().nonnegative()),
    reserved: z.record(z.number().int().nonnegative()),
});

const maxStockAge = 60 * 60_000;

// Keep the private SKU mapping for paid orders. Firestore orderBy excludes
// documents without lastAttempt, so only published colors consume API calls.
export function setSupplierSync(tx: FirebaseFirestore.Transaction, id: string, active: boolean) {
    tx.update(sources().doc(id), { lastAttempt: active ? Date.now() : FieldValue.delete() });
}

export async function refreshBeforePublication(id: string) {
    const doc = await productRef(id).get();
    const state = doc.get("preorderInventory");
    if (state && doc.get("status") !== "active" && Date.now() - state.syncedAt > maxStockAge) {
        // The publish transaction rechecks the price after this refresh.
        await syncSupplierProduct(id);
    }
}

export function assertFreshSupplierStock(product: Record<string, unknown>) {
    if (!product.preorderInventory) return;
    const state = SupplierInventorySchema.safeParse(product.preorderInventory);
    if (!state.success || Date.now() - state.data.syncedAt > maxStockAge || !ProductPreorderSchema.safeParse(product.preorder).success) {
        conflict("supplier_stock_unverified", "This preorder needs a fresh stock check");
    }
}

export async function syncSupplierProduct(id: string, listings = new Map<string, Promise<SupplierProduct>>()) {
    const sourceRef = sources().doc(id);
    const ref = productRef(id);
    const stored = await sourceRef.get();
    if (!stored.exists) notFound("Supplier product not found");
    const source = sourceSchema.parse(stored.data());
    const started = Date.now();
    if (stored.get("lastAttempt") != null) {
        // A stale worker must not put an archived color back in rotation.
        await sourceRef.update({ lastAttempt: started }, { lastUpdateTime: stored.updateTime! });
    }
    const supplier = source.supplier ?? "pinduoduo";
    const key = supplier + ":" + source.goodsId;
    const pending = listings.get(key) ?? fetchSupplierProduct(source.goodsId, supplier);
    listings.set(key, pending);
    const listing = await pending;
    const rate = await cnySellRate();
    await db.runTransaction(async (tx) => {
        const current = await tx.get(ref);
        if (!current.exists || !current.get("preorderInventory")) notFound("Product not found");
        const state = SupplierInventorySchema.parse(current.get("preorderInventory"));
        if (state.syncedAt > started) return;
        const quote = supplierQuote(listing, source, rate, state.reserved);
        tx.update(ref, {
            price: quote.price ?? current.get("price"),
            stock: quote.stock,
            preorderInventory: { ...state, available: quote.available, syncedAt: started },
            updatedAt: serverTimestamp(),
        });
        tx.update(sourceRef, { pricesFen: quote.pricesFen, maxFen: quote.maxFen, sellRate: rate });
    });
    return mapProduct(id, (await ref.get()).data() || {});
}

export async function scheduledSourceIds() {
    const rows = await sources().orderBy("lastAttempt").limit(40).get();
    return rows.docs.map((doc) => doc.id);
}

export const PurchaseLinesSchema = z.array(z.object({
    purchaseStatus: z.string().optional(), supplierOrderId: z.string().optional(),
    productId: z.string(), size: z.string(), link: z.string(), skuId: z.string(), label: z.string(), quantity: z.number(),
}));

export async function purchaseLines(orderId: string) {
    const order = await db.collection(COLLECTIONS.orders).doc(orderId).get();
    if (!order.exists) notFound("Order not found");
    if (order.get("paymentStatus") !== "paid" || order.get("status") !== "confirmed") {
        conflict("order_not_awaiting_stock", "Only confirmed paid orders are ready for purchasing");
    }
    const items = z.array(z.object({ productId: z.string(), size: z.string(), quantity: z.number() })).parse(order.get("items"));
    const rows = await db.getAll(...items.map((item) => sources().doc(item.productId)));
    const jobs = await db.getAll(...items.map((_, index) => purchaseRef(orderId, index)));
    return items.flatMap((item, index) => {
        if (!rows[index].exists) return [];
        const source = sourceSchema.parse(rows[index].data());
        const variant = source.variants.find((v) => v.size === item.size);
        if (!variant) conflict("supplier_variant_missing", "Cannot identify the ordered variant");
        return [{
            productId: item.productId, size: item.size, quantity: item.quantity, skuId: variant.skuId, label: variant.label,
            ...(jobs[index]?.exists ? {
                purchaseStatus: jobs[index].get("state"), supplierOrderId: jobs[index].get("supplierOrderId"),
            } : {}),
            link: source.supplier === "1688" ? `https://detail.1688.com/offer/${source.goodsId}.html`
                : source.supplier === "taobao" ? "https://item.taobao.com/item.htm?id=" + source.goodsId
                : source.supplier === "alibaba" ? "https://www.alibaba.com" + source.alibabaPath
                : "https://mobile.yangkeduo.com/goods.html?goods_id=" + source.goodsId,
        }];
    });
}
