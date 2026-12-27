import { z } from "zod";
import { type Offer, money, count } from "./offer";
export { Feed } from "./offer";
import sharp from "sharp";
import { db } from "../../firebase";
import { badRequest, conflict, notFound, serviceUnavailable } from "../errors";
import { approvedImage, identify, listingIdentity, Market, markets } from "./links";
import { categoryFor, localize, queryWords, terms } from "./language";
import { savedLeads } from "./leads";
import { boundedRead, publicCollector } from "./collector";
import { createWorldLookup } from "./world";
import { taobaoLeads } from "./taobao-global";
import { apiMarkets, marketApiSearch } from "./market-apis";

const lookupWorld = createWorldLookup();
const maxAge = 60 * 60_000;
const catalog = () => db.collection("marketOffers");
type Point = { at: number; price: number; stock: number; sold?: number };
type Entry = Offer & { market: Market; key: string; id: string; tokens: string[]; history: Point[];
    imageHash?: string; actorUid: string; firstSeen: number };

export function enabled() {
    if (process.env.DIRECT_CATALOG_ENABLED !== "true") serviceUnavailable("catalog_disabled", "Direct catalog is disabled");
}

export async function fingerprint(data: Buffer) {
    const pixels = await sharp(data, { limitInputPixels: 20_000_000 })
        .rotate().resize(9, 8, { fit: "fill" }).removeAlpha().greyscale().raw().toBuffer();
    let bits = 0n;
    for (let i = 0; i < 72; i++) {
        if (i % 9 !== 8) bits = bits * 2n + BigInt(pixels[i] > pixels[i + 1]);
    }
    return bits.toString(16).padStart(16, "0");
}
function bands(hash: string) {
    return hash.match(/.{4}/g)!.map((part, index) => index + ":" + part);
}
export function similarity(a: string, b: string) {
    let diff = BigInt("0x" + a) ^ BigInt("0x" + b);
    let count = 0;
    while (diff) { diff &= diff - 1n; count++; }
    return Math.round(100 * (64 - count) / 64);
}

export function summarize(entry: Entry, now = Date.now()) {
    const { market, title, seller, observedAt, minimum, currency, history, link, rating, sold, category } = entry;
    const latest = history.at(-1)!;
    const prev = history[0];
    const fresh = observedAt <= now && now - observedAt < maxAge;
    return { market, link, title, localized: localize(title), seller, category, image: entry.images[0],
        observedAt, minimum, currency, stock: latest.stock, priceMinor: latest.price, rating, sold,
        changeMinor: latest.price - prev.price,
        salesChange: sold != null && prev.sold != null && sold >= prev.sold ? sold - prev.sold : undefined,
        status: !fresh ? "stale" : minimum > 1 ? "bulk" : !latest.stock ? "sold_out" : "ready" };
}

// Observation timestamps come from the seller, never the scheduler. Replaying
// an old feed cannot revive stale stock or overwrite a newer snapshot.
export async function ingest(offers: Offer[], actorUid: string) {
    enabled();
    const rows = offers.map(offer => ({ ...offer, ...listingIdentity(offer.link),
        images: offer.images.map(url => approvedImage(url)!) }));
    if (new Set(rows.map(row => row.key)).size !== rows.length) badRequest("duplicate_offer", "Duplicate market listing");
    const refs = rows.map(row => catalog().doc(row.key));
    const now = Date.now();
    if (rows.some(row => row.observedAt > now || row.observedAt < now - 30 * 86400_000)) {
        badRequest("invalid_observation", "Use timestamps within the past 30 days");
    }
    return db.runTransaction(async tx => {
        const existing = await tx.getAll(...refs);
        let updated = 0;
        rows.forEach((row, index) => {
            const old = existing[index].data() as Entry | undefined;
            if (old && old.observedAt >= row.observedAt) return;
            if (old && (old.seller !== row.seller || old.currency !== row.currency)) {
                conflict("offer_identity_changed", "Seller and currency must remain stable");
            }
            const available = row.variants.filter(v => v.stock > 0);
            const point = { at: row.observedAt, price: Math.min(...(available.length ? available : row.variants).map(v => v.priceMinor)),
                stock: row.variants.reduce((n, v) => n + v.stock, 0), sold: row.sold };
            const history = [...(old?.history ?? [])];
            // Preserve the first observation and the last observation in each UTC hour.
            if (history.length > 1 && Math.floor(history.at(-1)!.at / 3600_000) === Math.floor(row.observedAt / 3600_000)) history.pop();
            const imageHash = old?.images[0] === row.images[0] ? old.imageHash : undefined;
            const category = row.category ?? categoryFor(row.title);
            const entry: Entry = { ...row, category, actorUid, firstSeen: old?.firstSeen ?? now,
                tokens: terms([row.title, row.seller, category, ...row.variants.map(v => v.label)].join(" ").slice(0, 1500)),
                imageHash, history: [...history, point].slice(-168) };
            if (!old) tx.delete(db.collection("marketLeads").doc(row.key));
            tx.set(refs[index], { ...entry, bands: imageHash ? bands(imageHash) : [], needsImageIndex: !imageHash });
            updated++;
        });
        return { updated, skipped: rows.length - updated };
    });
}

export async function indexPhotos(limit = 20) {
    enabled();
    const pending = await catalog().where("needsImageIndex", "==", true).limit(limit).get();
    let indexed = 0;
    for (let i = 0; i < pending.docs.length; i += 4) {
        await Promise.all(pending.docs.slice(i, i + 4).map(async doc => {
            const entry = doc.data() as Entry;
            const image = approvedImage(entry.images[0]);
            try {
                if (!image) throw Error("unapproved");
                const imageHash = await fingerprint(await boundedRead(image, 6_000_000, 5000));
                await doc.ref.update({ imageHash, bands: bands(imageHash), needsImageIndex: false }, { lastUpdateTime: doc.updateTime });
                indexed++;
            } catch {
                // A fresh observation queues another attempt. Do not starve later entries.
                await doc.ref.update({ needsImageIndex: false }, { lastUpdateTime: doc.updateTime }).catch(() => {});
            }
        }));
    }
    return { indexed, attempted: pending.size };
}

export async function getEntry(key: string) {
    enabled();
    const entry = (await catalog().doc(key).get()).data() as Entry | undefined;
    if (!entry) notFound("No seller snapshot for this listing. Import a verified feed first.");
    return entry;
}

export async function directListing(key: string, importing = false) {
    const entry = await getEntry(key);
    const status = summarize(entry).status;
    if (importing && status === "stale") conflict("stale_feed", "A new seller snapshot is required");
    if (importing && status !== "ready") conflict("unavailable_offer", "A single available unit is required");
    return { goodsId: entry.id, title: entry.title, description: entry.description, images: entry.images,
        currency: entry.currency, observedAt: entry.observedAt,
        variants: entry.variants.map(v => ({ skuId: v.skuId, label: v.label, priceFen: v.priceMinor,
            stock: entry.minimum === 1 ? v.stock : 0 })) };
}

export const Search = z.object({
    q: z.string().trim().max(2048).default(""),
    markets: z.array(Market).min(1).max(markets.length).optional(),
    live: z.boolean().default(false),
    image: z.string().min(4).max(750_000).optional(),
    seller: z.string().trim().min(1).max(120).optional(),
    sort: z.enum(["recent", "price", "sales", "rating", "trend", "new"]).default("recent"),
    currency: z.enum(["CNY", "USD"]).optional(),
    maxPriceMinor: money.optional(), maxMinimum: count.min(1).optional(),
    minRating: z.number().min(0).max(5).optional(), readyOnly: z.boolean().default(false),
});

export async function search(input: z.infer<typeof Search>) {
    enabled();
    const selected = [...new Set(input.markets ?? markets)];
    const detail = identify(input.q);
    if (!detail && (input.q.length > 100 || input.q.includes("://"))) badRequest("invalid_search", "Use a short keyword or supported product link");
    if ((input.maxPriceMinor || input.sort === "price") && !input.currency) badRequest("currency_required", "Select a currency for price comparisons");
    const words = queryWords(input.q);
    let imageHash: string | undefined;
    if (input.image) {
        try { imageHash = await fingerprint(Buffer.from(input.image, "base64")); }
        catch { badRequest("invalid_image", "Upload a smaller JPEG or PNG"); }
    }
    const publicSearch = process.env.MARKET_PUBLIC_SEARCH === "true";
    const publicSources = new Set(process.env.MARKET_PUBLIC_SOURCES?.split(",").map(m => m.trim()) ?? markets);
    const taobaoSearch = process.env.TAOBAO_GLOBAL_ENABLED === "true" && !detail;
    const apis = new Set(detail ? [] : apiMarkets());
    const sources = selected.filter(m => (!detail || m === detail.market)
        && ((publicSearch && publicSources.has(m)) || apis.has(m) || (m === "taobao" && taobaoSearch)));
    const collect = publicCollector(input.q, lookupWorld);
    const live = input.live && input.q ? Promise.all(sources.map(m => {
        if (apis.has(m)) return marketApiSearch(m, input.q);
        if (m === "taobao" && taobaoSearch) return taobaoLeads(input.q);
        return collect(m);
    })) : undefined;
    let query: FirebaseFirestore.Query = catalog();
    // Apply market selection before the candidate cap. Seven markets times
    // four image bands stays within Firestore's 30-disjunction limit.
    if (!detail && selected.length < markets.length) query = query.where("market", "in", selected);
    if (detail) query = query.where("key", "==", detail.key);
    else if (imageHash) query = query.where("bands", "array-contains-any", bands(imageHash));
    else if (!words.length && input.seller) query = query.where("seller", "==", input.seller);
    else {
        if (words.length) query = query.where("tokens", "array-contains", words[0]);
        query = query.orderBy(input.sort === "new" ? "firstSeen" : "observedAt", "desc");
    }
    // Avoid downloading full SKU lists or descriptions when ranking candidates.
    const docs = await query.select("market", "title", "seller", "observedAt", "minimum", "currency", "history",
        "link", "rating", "sold", "category", "images", "imageHash", "tokens", "firstSeen").limit(251).get();
    const results = docs.docs.slice(0, 250).flatMap(doc => {
        const entry = doc.data() as Entry;
        if (!selected.includes(entry.market) || (!detail && words.some(word => !entry.tokens.includes(word)))
            || (input.seller && entry.seller !== input.seller) || (input.currency && entry.currency !== input.currency)) return [];
        const row = summarize(entry);
        if ((input.maxPriceMinor && row.priceMinor > input.maxPriceMinor) || (input.maxMinimum && row.minimum > input.maxMinimum)
            || (input.readyOnly && row.status !== "ready") || (input.minRating && (row.rating ?? 0) < input.minRating)) return [];
        const score = imageHash && entry.imageHash ? similarity(imageHash, entry.imageHash) : undefined;
        if (imageHash && (score == null || score < 75)) return [];
        return [{ ...row, firstSeen: entry.firstSeen, similarity: score }];
    });
    results.sort((a, b) => {
        if (imageHash) return (b.similarity ?? 0) - (a.similarity ?? 0);
        switch (input.sort) {
            case "price": return a.priceMinor - b.priceMinor;
            case "rating": return (b.rating ?? -1) - (a.rating ?? -1);
            case "sales": return (b.sold ?? -1) - (a.sold ?? -1);
            case "trend": return (b.salesChange ?? -1) - (a.salesChange ?? -1);
            case "new": return b.firstSeen - a.firstSeen;
            default: return b.observedAt - a.observedAt;
        }
    });
    // Discovery records cannot satisfy any stock, image, seller or price filter.
    const saved = imageHash || input.seller || input.readyOnly || input.currency || input.minRating != null
        || input.maxMinimum || !["recent", "new"].includes(input.sort)
        ? { rows: [], truncated: false } : await savedLeads(selected, words, detail?.key);
    return { results: results.slice(0, 50), savedLeads: saved.rows,
        truncated: docs.size > 250 || results.length > 50 || saved.truncated,
        publicSearch: live ? await live : [], publicEnabled: sources.length > 0 };
}
