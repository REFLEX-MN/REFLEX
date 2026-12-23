import { z } from "zod";
import type { Supplier } from "./commerce";
import { contractListing } from "../direct-sellers";
import { badRequest, HttpError, serviceUnavailable } from "../errors";

const productId = /^[1-9]\d{0,19}$/;
const shopHost = /(^|\.)(yangkeduo|pinduoduo)\.com$/i;

export function parsePinduoduoId(link: string): string {
    const value = link.trim();
    if (productId.test(value)) return value;
    // Never follow submitted URLs, including opaque share redirects.
    const url = URL.parse(value);
    if (url && ["https:", "http:"].includes(url.protocol) && shopHost.test(url.hostname)
        && !url.username && !url.password && !url.port) {
        const ids = url.searchParams.getAll("goods_id");
        if (ids.length === 1 && productId.test(ids[0])) return ids[0];
    }
    badRequest("invalid_pinduoduo_id", "Provide a Pinduoduo ID or a full supported product link");
}

export function parseSupplierLink(link: string): { supplier: Supplier; goodsId: string } {
    const url = URL.parse(link.trim());
    if (url && url.protocol === "https:" && !url.username && !url.password && !url.port) {
        const ids = url.searchParams.getAll("id");
        if (url.hostname === "item.taobao.com" && url.pathname === "/item.htm"
            && ids.length === 1 && productId.test(ids[0])) return { supplier: "taobao", goodsId: ids[0] };
        const item = /^\/product-detail\/[a-zA-Z0-9_-]*_([1-9]\d{0,19})\.html$/.exec(url.pathname);
        if (url.hostname === "www.alibaba.com" && item) return { supplier: "alibaba", goodsId: item[1] };
    }
    if (url?.hostname === "detail.1688.com" && url.protocol === "https:"
        && !url.username && !url.password && !url.port) {
        const offer = /^\/offer\/([1-9]\d{0,14})\.html$/.exec(url.pathname);
        if (offer) return { supplier: "1688", goodsId: offer[1] };
    }
    return { supplier: "pinduoduo", goodsId: parsePinduoduoId(link) };
}

const id = z.union([z.string().regex(productId), z.number().int().positive().safe().transform(String)]);
const priceFen = z.union([z.string(), z.number()]).transform(String)
    .pipe(z.string().regex(/^\d{1,9}(\.\d{1,2})?$/))
    .transform((yuan) => Math.round(Number(yuan) * 100)).pipe(z.number().positive());
const quantity = z.union([z.string().regex(/^\d+$/), z.number()]).transform(Number)
    .pipe(z.number().int().nonnegative().safe());

const sku = z.object({
    sku_id: id,
    spec_id: z.unknown(),
    properties_name: z.string().trim().min(1),
    price: priceFen,
    quantity,
}).transform((row) => ({
    skuId: row.sku_id,
    ...(typeof row.spec_id === "string" && /^[a-f0-9]{32}$/i.test(row.spec_id) ? { specId: row.spec_id } : {}),
    label: row.properties_name.split(";").map((part) => part.replace(/^\d+:\d+:[^:]+:/, "").trim())
        .filter(Boolean).join(" / "),
    priceFen: row.price,
    stock: row.quantity,
}));

// https://open.onebound.cn/help/api/pinduoduo.item_get.html
const responseSchema = z.object({
    error_code: z.union([z.literal("0000"), z.literal(0)]),
    item: z.object({
        num_iid: id,
        priceRange: z.unknown(),
        title: z.string().trim().min(1),
        desc: z.string().nullish(),
        pic_url: z.string().nullish(),
        item_imgs: z.array(z.object({ url: z.string() })).nullish(),
        skus: z.object({ sku: z.array(sku).min(1) }),
    }),
});

export type SupplierProduct = {
    goodsId: string;
    title: string;
    description: string;
    images: string[];
    variants: z.infer<typeof sku>[];
};

function productImage(value: string, supplier: Supplier): string[] {
    const url = URL.parse(value.startsWith("//") ? "https:" + value : value);
    const hosts = supplier === "1688" ? /(^|\.)alicdn\.com$/i : /(^|\.)(yangkeduo|pinduoduo|pddpic|pddimg)\.com$/i;
    if (!url || url.protocol !== "https:" || url.username || url.password || url.port
        || !hosts.test(url.hostname)) return [];
    return [url.href];
}

export async function fetchSupplierProduct(goodsId: string, supplier: Supplier): Promise<SupplierProduct> {
    if (supplier === "1688" && process.env.ALIBABA_1688_ENABLED !== "true") {
        serviceUnavailable("1688_disabled", "1688 import is disabled");
    }
    if (supplier === "pinduoduo" && process.env.PINDUODUO_ENABLED !== "true") {
        serviceUnavailable("pinduoduo_disabled", "Pinduoduo import is disabled");
    }
    if (!productId.test(goodsId)) badRequest("invalid_supplier_id", "Invalid goods ID");
    if (supplier === "alibaba" || supplier === "taobao") {
        if (process.env.DIRECT_SELLERS_ENABLED !== "true") serviceUnavailable("contracts_disabled", "Direct sellers disabled");
        return contractListing(supplier, goodsId);
    }
    const key = process.env.ONEBOUND_KEY?.trim();
    const secret = process.env.ONEBOUND_SECRET?.trim();
    if (!key || !secret) serviceUnavailable(supplier + "_not_configured", "OneBound credentials are missing");

    const url = new URL(`https://api-gw.onebound.cn/${supplier}/item_get/`);
    url.search = new URLSearchParams({ key, secret, num_iid: goodsId, cache: "no", result_type: "json" }).toString();
    let payload: unknown;
    try {
        const response = await fetch(url, { redirect: "error", signal: AbortSignal.timeout(15000) });
        if (!response.ok) throw new Error();
        payload = await response.json();
    } catch {
        // OneBound requires URL credentials. Never surface the request URL or raw response.
        serviceUnavailable(supplier + "_unavailable", "Could not retrieve the " + (supplier === "1688" ? supplier : "Pinduoduo") + " product");
    }

    const parsed = responseSchema.safeParse(payload);
    const invalid = new HttpError(502, supplier + "_invalid_product", "Missing or inconsistent supplier data");
    if (!parsed.success || parsed.data.item.num_iid !== goodsId) throw invalid;
    const item = parsed.data.item;
    const images = [...new Set([item.pic_url ?? "", ...(item.item_imgs ?? []).map((img) => img.url)]
        .flatMap((image) => productImage(image, supplier)))];
    const variants = item.skus.sku;
    if (supplier === "pinduoduo") {
        for (const variant of variants) delete variant.specId;
    }
    if (!images.length || variants.some((v) => !v.label)
        || new Set(variants.map((v) => v.skuId)).size !== variants.length) throw invalid;
    if (supplier === "1688") {
        // Only sell offers with an explicit single-piece tier. Never quote a bulk discount.
        const tiers = z.array(z.tuple([quantity, priceFen])).min(1).safeParse(item.priceRange);
        if (!tiers.success || tiers.data[0][0] !== 1 || variants.some((v) => !v.specId)
            || new Set(variants.map((v) => v.specId)).size !== variants.length) throw invalid;
        for (const variant of variants) variant.priceFen = Math.max(variant.priceFen, tiers.data[0][1]);
    }
    return { goodsId, title: item.title, description: item.desc ?? "", images, variants };
}
