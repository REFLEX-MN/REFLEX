import { createHmac } from "node:crypto";
import { z } from "zod";
import { readBody, type Lead } from "./collector";
import { localize } from "./language";
import { approvedImage, marketLink } from "./links";

const secret = z.string().trim().min(1);
const credentials = z.object({ appKey: secret, appSecret: secret, accessToken: secret });
const product = z.object({
    item_id: z.union([z.string(), z.number().int().safe().transform(String)]).pipe(z.string().regex(/^[1-9]\d{0,19}$/)),
    mi_id: secret.optional(),
    title: z.string().optional(),
    multi_language_info: z.object({ title: z.string().optional() }).nullish(),
    main_image_url: z.string().nullish(),
    pic_urls: z.array(z.string()).nullish(),
});
const envelope = z.object({
    code: z.union([z.string(), z.number()]),
    biz_error_code: z.union([z.string(), z.number()]).nullish(),
    data: z.unknown(),
});
type Path = "/traffic/item/search" | "/traffic/item/get";
type Params = Record<string, string>;

export function signTaobao(path: Path, params: Params, appSecret: string) {
    const message = path + Object.keys(params).sort().map(key => key + params[key]).join("");
    return createHmac("sha256", appSecret).update(message, "utf8").digest("hex").toUpperCase();
}

// Do not surface raw provider errors, which may echo credentials or signed requests.
export class TaobaoFailure extends Error {}

async function request(path: Path, input: Params) {
    let config;
    try {
        config = credentials.parse(JSON.parse(process.env.TAOBAO_GLOBAL_JSON ?? ""));
    } catch {
        throw new TaobaoFailure("configuration_required");
    }
    const params = { ...input, language: "en", app_key: config.appKey, access_token: config.accessToken,
        timestamp: String(Date.now()), sign_method: "sha256" };
    const response = await fetch("https://api.taobao.global/rest" + path, {
        method: "POST", redirect: "error", signal: AbortSignal.timeout(10000),
        body: new URLSearchParams({ ...params, sign: signTaobao(path, params, config.appSecret) }),
    });
    if (!response.ok) {
        await response.body?.cancel();
        throw new TaobaoFailure(response.status === 429 ? "rate_limited" :
            [401, 403].includes(response.status) ? "access_denied" : "http_error");
    }
    const result = envelope.parse(JSON.parse((await readBody(response, 2_000_000)).toString("utf8")));
    if (String(result.code) !== "0" || !["0", "null", ""].includes(String(result.biz_error_code ?? ""))) {
        throw new TaobaoFailure("api_rejected");
    }
    return result.data;
}

// TaoWorld IDs stay server-side. A listing lead never establishes stock or price.
function parseProduct(value: unknown) {
    const row = product.parse(value);
    const title = (row.multi_language_info?.title?.trim() || row.title?.trim() || "").slice(0, 300);
    if (title.length < 2) throw new TaobaoFailure("invalid_product");
    const image = approvedImage(row.main_image_url || row.pic_urls?.[0] || "");
    const lead: Lead = { market: "taobao", link: marketLink("taobao", row.item_id), title };
    if (image && image.length <= 2048) lead.image = image;
    return { lead, miId: row.mi_id };
}

export async function searchTaobao(query: string) {
    const keyword = localize(query, "zh");
    if (!keyword || keyword.length > 100 || keyword.includes("://")) throw new TaobaoFailure("invalid_keyword");
    const data = await request("/traffic/item/search", { keyword, page_no: "1", page_size: "20" });
    const rows = z.object({ data: z.array(z.unknown()).max(20) }).parse(data).data;
    const unique = new Map<string, ReturnType<typeof parseProduct>>();
    for (const row of rows) {
        const item = parseProduct(row);
        unique.set(item.lead.link, item);
    }
    return [...unique.values()];
}

export async function taobaoDetail(miId: string) {
    const data = await request("/traffic/item/get", { item_resource: "taobao", mi_id: secret.parse(miId) });
    return parseProduct(data).lead;
}

export async function taobaoLeads(query: string) {
    const market = "taobao" as const;
    try {
        const leads = (await searchTaobao(query)).map(item => item.lead);
        return { market, status: leads.length ? "ok" : "no_public_results", leads };
    } catch (error) {
        return { market, status: error instanceof TaobaoFailure ? error.message : "unavailable", leads: [] };
    }
}
