import { createHash, createHmac } from "node:crypto";
import { z } from "zod";
import { readBody, type Lead } from "./collector";
import { localize } from "./language";
import { approvedImage, identify, marketLink, markets, type Market } from "./links";

// Each credential is bound only to the staff API and only for selected markets.
const secrets = {
    taobao: "TAOBAO_AFFILIATE_JSON", tmall: "TAOBAO_AFFILIATE_JSON",
    "1688": "ALI1688_SEARCH_JSON", alibaba: "ALIBABA_SELLER_JSON",
    aliexpress: "ALIEXPRESS_AFFILIATE_JSON", pinduoduo: "PDD_SEARCH_JSON",
    jd: "JD_UNION_JSON", douyin: "DOUYIN_SEARCH_JSON",
} as const;

export function apiMarkets() {
    const selected = process.env.MARKET_API_SOURCES?.split(",").map(s => s.trim()) ?? [];
    return markets.filter(m => selected.includes(m));
}

export function apiSecretNames() {
    return [...new Set(apiMarkets().map(m => secrets[m]))];
}

const field = z.string().trim().min(1);
const schema = z.object({
    appKey: field.regex(/^[A-Za-z0-9_-]+$/), appSecret: field,
    accessToken: field.optional(), adzoneId: field.regex(/^\d+$/).optional(),
    trackingId: field.optional(), pid: field.optional(),
});
type Auth = z.infer<typeof schema>;
type Params = Record<string, string>;
class Failure extends Error {}

function credentials(market: Market): Auth {
    try {
        const auth = schema.parse(JSON.parse(process.env[secrets[market]] ?? ""));
        if (["alibaba", "1688", "douyin"].includes(market) && !auth.accessToken) throw Error();
        if (["taobao", "tmall"].includes(market) && !auth.adzoneId) throw Error();
        return auth;
    } catch {
        throw new Failure("configuration_required");
    }
}

const sorted = (params: Params) => Object.keys(params).sort().map(k => k + params[k]).join("");
const chinaTime = (ms: number) => new Date(ms + 8 * 3600000).toISOString().slice(0, 19).replace("T", " ");
// These providers support the legacy, secret-wrapped MD5 request format.
function signedForm(url: string, params: Params, key: string) {
    const sign = createHash("md5").update(key + sorted(params) + key).digest("hex").toUpperCase();
    return { url, body: new URLSearchParams({ ...params, sign }) };
}

function buildRequest(market: Market, keyword: string, auth: Auth, now: number) {
    const { appKey, appSecret, accessToken } = auth;
    const timestamp = chinaTime(now);
    const top = (method: string, fields: Params) => signedForm("https://eco.taobao.com/router/rest", {
        method, app_key: appKey, sign_method: "md5", format: "json", timestamp, v: "2.0", page_size: "20", ...fields,
    }, appSecret);
    switch (market) {
        case "aliexpress":
            return signedForm("https://api-sg.aliexpress.com/sync", {
                method: "aliexpress.affiliate.product.query", app_key: appKey, timestamp: String(now),
                sign_method: "md5", format: "json", v: "2.0", keywords: keyword, page_no: "1", page_size: "20",
                target_language: "EN", ...(auth.trackingId ? { tracking_id: auth.trackingId } : {}),
            }, appSecret);
        case "alibaba":
            return top("alibaba.icbu.product.list", { session: accessToken!, language: "ENGLISH", subject: keyword, current_page: "1" });
        case "taobao":
        case "tmall":
            return top("taobao.tbk.dg.material.optional.upgrade", { q: keyword, adzone_id: auth.adzoneId!,
                is_tmall: String(market === "tmall"), page_no: "1" });
        case "pinduoduo":
            return signedForm("https://gw-api.pinduoduo.com/api/router", {
                type: "pdd.ddk.goods.search", client_id: appKey, timestamp: String(Math.floor(now / 1000)),
                keyword, data_type: "JSON", page: "1", page_size: "20", ...(auth.pid ? { pid: auth.pid } : {}),
                ...(accessToken ? { access_token: accessToken } : {}),
            }, appSecret);
        case "jd":
            return signedForm("https://api.jd.com/routerjson", {
                method: "jd.union.open.goods.query", app_key: appKey, sign_method: "md5", format: "json", timestamp,
                v: "1.0", "360buy_param_json": JSON.stringify({ goodsReqDTO: { keyword, pageIndex: 1, pageSize: 20 } }),
            }, appSecret);
        case "1688": {
            const path = "param2/1/com.alibaba.fenxiao.crossborder/product.search.keywordQuery/" + appKey;
            const params = { access_token: accessToken!,
                offerQueryParam: JSON.stringify({ keyword, country: "en", beginPage: 1, pageSize: 20 }) };
            const sign = createHmac("sha1", appSecret).update(path + sorted(params)).digest("hex").toUpperCase();
            return { url: "https://gw.open.1688.com/openapi/" + path, body: new URLSearchParams({ ...params, _aop_signature: sign }) };
        }
        case "douyin": {
            const params = { app_key: appKey, method: "buyin.kolMaterialsProductsSearch", timestamp, v: "2" };
            const body = JSON.stringify({ page: 1, page_size: 20, search_type: 0, sort_type: 0, title: keyword });
            const input = sorted({ ...params, param_json: body });
            const sign = createHmac("sha256", appSecret).update(appSecret + input + appSecret).digest("hex");
            const query = new URLSearchParams({ ...params, access_token: accessToken!, sign, sign_method: "hmac-sha256" });
            return { url: "https://openapi-fxg.jinritemai.com/buyin/kolMaterialsProductsSearch?" + query, body };
        }
    }
}

// Node 22 exposes the original token. Large numeric IDs must never be rounded.
function decode(text: string): unknown {
    return JSON.parse(text, (_key: string, value: unknown, context?: { source?: string }) =>
        typeof value === "number" && !Number.isSafeInteger(value) && context?.source && /^\d+$/.test(context.source)
            ? context.source : value);
}

type Row = Record<string, unknown>;
const obj = (v: unknown): Row => v && typeof v === "object" && !Array.isArray(v) ? v as Row : {};
function list(value: unknown, total?: unknown): Row[] {
    if (value == null && (total === 0 || total === "0")) return [];
    if (!Array.isArray(value)) throw new Failure("invalid_response");
    return value.slice(0, 20).map(obj);
}

function rows(market: Market, raw: Row): Row[] {
    if (raw.error_response || raw.error_code) throw new Failure("api_rejected");
    switch (market) {
        case "taobao":
        case "tmall": {
            const result = obj(raw.tbk_dg_material_optional_upgrade_response);
            return list(obj(result.result_list).map_data, result.total_results);
        }
        case "aliexpress": {
            const reply = obj(obj(raw.aliexpress_affiliate_product_query_response).resp_result);
            if (String(reply.resp_code) !== "200") throw new Failure("api_rejected");
            const result = obj(reply.result);
            return list(obj(result.products).product, result.current_record_count);
        }
        case "alibaba": {
            const result = obj(raw.alibaba_icbu_product_list_response);
            return list(obj(result.products).alibaba_product_brief_response, result.total_item);
        }
        case "pinduoduo": {
            const result = obj(raw.goods_search_response);
            return list(result.goods_list, result.total_count);
        }
        case "jd": {
            const reply = obj(raw.jd_union_open_goods_query_responce ?? raw.jd_union_open_goods_query_response);
            const data = reply.queryResult ?? reply.result;
            const result = obj(typeof data === "string" ? decode(data) : data);
            if (String(result.code) !== "200") throw new Failure("api_rejected");
            return list(result.data, result.totalCount);
        }
        case "1688": {
            const result = obj(raw.result);
            if (String(result.success) !== "true" || (result.code != null && String(result.code) !== "200")) {
                throw new Failure("api_rejected");
            }
            const page = obj(result.result);
            return list(page.data ?? page.offerList ?? result.result, page.totalRecords);
        }
        case "douyin":
            if (String(raw.code) !== "10000") throw new Failure("api_rejected");
            return list(obj(raw.data).products, obj(raw.data).total);
    }
}

function fields(market: Market, row: Row) {
    switch (market) {
        case "taobao":
        case "tmall": {
            const basic = obj(row.item_basic_info);
            const store = String(basic.user_type);
            if (store !== (market === "tmall" ? "1" : "0")) return;
            return { id: row.item_id, url: obj(row.publish_info).click_url, title: basic.title, image: basic.pict_url };
        }
        case "alibaba":
            if (row.status !== "approved" || row.display === false || row.display === "false") return;
            return { id: row.id, url: row.pc_detail_url, title: row.subject };
        case "aliexpress": return { id: row.product_id, title: row.product_title, image: row.product_main_image_url };
        case "1688": return { id: row.offerId, title: row.subjectTrans || row.subject, image: row.imageUrl };
        case "pinduoduo": return { id: row.goods_id, title: row.goods_name, image: row.goods_thumbnail_url };
        case "jd": {
            const images = obj(row.imageInfo).imageList;
            return { id: row.skuId, title: row.skuName, image: Array.isArray(images) ? obj(images[0]).url : undefined };
        }
        case "douyin": return { id: row.product_id, url: row.detail_url, title: row.title, image: row.cover };
    }
}

function leadFor(market: Market, row: Row): Lead | undefined {
    const data = fields(market, row);
    if (!data || typeof data.title !== "string") return;
    const title = data.title.replace(/\s+/g, " ").trim().slice(0, 300);
    if (title.length < 2) return;
    const supplied = "url" in data && typeof data.url === "string" ? data.url : "";
    const target = identify(supplied.startsWith("//") ? "https:" + supplied : supplied);
    const numeric = typeof data.id === "string" || Number.isSafeInteger(data.id) ? String(data.id) : "";
    const id = /^[1-9]\d{0,19}$/.test(numeric) ? numeric : target?.id;
    if (!id || (target && target.id !== id)) return;
    if (target && target.market !== market && !(market === "tmall" && target.market === "taobao")) return;
    const link = market === "alibaba" && target ? target.link : marketLink(market, id);
    if (link.length > 2048 || identify(link)?.market !== market) return;
    const image = typeof data.image === "string" ? approvedImage(data.image) : undefined;
    return { market, link, title, ...(image && image.length <= 2048 ? { image } : {}) };
}

export async function marketApiSearch(market: Market, query: string) {
    const leads = new Map<string, Lead>();
    try {
        const keyword = localize(query, ["aliexpress", "alibaba", "1688"].includes(market) ? "en" : "zh");
        if (!keyword || keyword.length > 100 || keyword.includes("://")) throw new Failure("invalid_keyword");
        const { url, body } = buildRequest(market, keyword, credentials(market), Date.now());
        const response = await fetch(url, {
            method: "POST", body, redirect: "error", signal: AbortSignal.timeout(10000),
            headers: typeof body === "string" ? { "content-type": "application/json" } : undefined,
        });
        if (!response.ok) {
            await response.body?.cancel();
            throw new Failure(response.status === 429 ? "rate_limited" :
                [401, 403].includes(response.status) ? "access_denied" : "http_error");
        }
        const items = rows(market, obj(decode((await readBody(response, 2_000_000)).toString("utf8"))));
        for (const row of items) {
            const lead = leadFor(market, row);
            if (lead) leads.set(lead.link, lead);
        }
        const status = leads.size ? "ok" : items.length ? "no_usable_links" : "no_public_results";
        return { market, status, leads: [...leads.values()] };
    } catch (error) {
        // Never log provider responses, token-bearing URLs or transport errors.
        return { market, status: error instanceof Failure ? error.message : "unavailable", leads: [] as Lead[] };
    }
}
