import { afterEach, beforeEach, expect, it, vi } from "vitest";
import { apiMarkets, apiSecretNames, marketApiSearch } from "../src/lib/markets/market-apis";
import { marketLink, markets, type Market } from "../src/lib/markets/links";
import { LeadBatch } from "../src/lib/markets/offer";

const fetchMock = vi.fn<typeof fetch>();
const id = "727759045119";
const title = "Black hoodie";
const key = { appKey: "unit", appSecret: "secret" };
const token = { ...key, accessToken: "token" };
const tbk = (type: number) => ({ tbk_dg_material_optional_upgrade_response: { result_list: { map_data: [
    { item_id: "opaque", item_basic_info: { title, user_type: type },
        publish_info: { click_url: "//item.taobao.com/item.htm?id=" + id + "&tracker=remove" } },
] } } });

// Independently calculated using Python hashlib/hmac for the frozen clock and "hoodie".
const cases: Record<Market, [string, string, unknown]> = {
    aliexpress: ["api-sg.aliexpress.com", "467DB60A2509C02EFB3C7B40A576FBD1", {
        aliexpress_affiliate_product_query_response: { resp_result: { resp_code: 200, result: { products: {
            product: [{ product_id: id, product_title: title, sale_price: 5, product_main_image_url: "https://untrusted.org/1" }],
        } } } },
    }],
    alibaba: ["eco.taobao.com", "C2E1CC912608EA434950E986F9690976", {
        alibaba_icbu_product_list_response: { products: { alibaba_product_brief_response: [
            { id, subject: title, status: "approved", display: true },
            { id: 65, subject: "Draft", status: "draft" }, { id: 86, subject: "Hidden", status: "approved", display: false },
        ] } },
    }],
    tmall: ["eco.taobao.com", "087FABD9810D70C595CC86B9C3BE9A72", tbk(1)],
    taobao: ["eco.taobao.com", "F6869AF92F8B7C8B6394B104303A0DD0", tbk(0)],
    jd: ["api.jd.com", "0A98456F6C3FCB66BA34E7FE77AC832A", {
        jd_union_open_goods_query_responce: { queryResult: JSON.stringify({ code: 200, data: [{ skuId: Number(id), skuName: title }] }) },
    }],
    pinduoduo: ["gw-api.pinduoduo.com", "0E2F660E6882FA9915216369C65D37D5", {
        goods_search_response: { goods_list: [{ goods_id: id, goods_name: title }, { goods_id: id, goods_name: title }] },
    }],
    "1688": ["gw.open.1688.com", "4CF3D1387EDBB64823750842F760CC2AF4B860DE", {
        result: { success: true, code: "200", result: { data: [{ offerId: id, subjectTrans: title }] } },
    }],
    douyin: ["openapi-fxg.jinritemai.com", "6f18fdbb2d8a27f8a9777f330920b26eaf8ead74b2e47cbde7a45b4c92f23afe", {
        code: 10000, data: { products: [{ detail_url: marketLink("douyin", id), title, price: 15 }] },
    }],
};

beforeEach(() => {
    vi.stubGlobal("fetch", fetchMock);
    vi.spyOn(Date, "now").mockReturnValue(1700000000000);
    vi.stubEnv("MARKET_API_SOURCES", markets.join(","));
    vi.stubEnv("TAOBAO_AFFILIATE_JSON", JSON.stringify({ ...key, adzoneId: "33" }));
    for (const name of ["PDD_SEARCH_JSON", "ALIEXPRESS_AFFILIATE_JSON", "JD_UNION_JSON"]) vi.stubEnv(name, JSON.stringify(key));
    for (const name of ["ALIBABA_SELLER_JSON", "ALI1688_SEARCH_JSON", "DOUYIN_SEARCH_JSON"]) vi.stubEnv(name, JSON.stringify(token));
});
afterEach(() => {
    fetchMock.mockReset();
    vi.restoreAllMocks();
    vi.unstubAllEnvs();
    vi.unstubAllGlobals();
});

it.each(markets)("signs %s requests and returns only reviewed-schema fields", async market => {
    const [host, signature, body] = cases[market];
    fetchMock.mockResolvedValue(Response.json(body));
    const result = await marketApiSearch(market, "hoodie");
    expect(result).toEqual({ market, status: "ok", leads: [{ market, link: marketLink(market, id), title }] });
    LeadBatch.parse({ leads: result.leads.map(({ link, title }) => ({ link, title })) });
    const [address, init] = fetchMock.mock.calls[0];
    const url = new URL(String(address));
    expect(url.origin).toBe("https://" + host);
    expect(init).toMatchObject({ method: "POST", redirect: "error" });
    const params = init?.body instanceof URLSearchParams ? init.body : url.searchParams;
    expect(params.get(market === "1688" ? "_aop_signature" : "sign")).toBe(signature);
    expect(String(address) + String(init?.body)).not.toContain(key.appSecret);
});

it.each(markets)("rejects a 200 business error and strips provider messages for %s", async market => {
    fetchMock.mockResolvedValue(Response.json({ error_response: { msg: "secret" }, code: 40003, data: null }));
    expect(await marketApiSearch(market, "hat")).toEqual({ market, status: "api_rejected", leads: [] });
});

it("preserves JSON numeric IDs larger than JavaScript safe integers", async () => {
    fetchMock.mockResolvedValue(new Response('{"code":10000,"data":{"products":[{"product_id":3400312511185213726,"title":"Hat"}]}}'));
    expect((await marketApiSearch("douyin", "hat")).leads[0].link).toBe(marketLink("douyin", "3400312511185213726"));
});

it("shares one TBK binding and does not confuse store types or invent links from opaque IDs", async () => {
    vi.stubEnv("MARKET_API_SOURCES", "taobao, tmall,taobao");
    expect(apiMarkets()).toEqual(["taobao", "tmall"]);
    expect(apiSecretNames()).toEqual(["TAOBAO_AFFILIATE_JSON"]);
    fetchMock.mockResolvedValueOnce(Response.json(tbk(1)))
        .mockResolvedValueOnce(Response.json({ goods_search_response: { goods_list: [{ goods_name: "Hat", goods_sign: "opaque" }] } }));
    expect((await marketApiSearch("taobao", "hat")).status).toBe("no_usable_links");
    expect((await marketApiSearch("pinduoduo", "hat")).status).toBe("no_usable_links");
});

it("fails closed on missing secrets, unsupported queries and rate limits", async () => {
    vi.stubEnv("MARKET_API_SOURCES", "");
    expect(apiSecretNames()).toEqual([]);
    vi.stubEnv("ALI1688_SEARCH_JSON", JSON.stringify(key));
    expect((await marketApiSearch("1688", "hoodie")).status).toBe("configuration_required");
    expect((await marketApiSearch("alibaba", "https://example.com")).status).toBe("invalid_keyword");
    expect(fetchMock).not.toHaveBeenCalled();
    fetchMock.mockResolvedValue(new Response(null, { status: 429 }));
    expect((await marketApiSearch("jd", "hat")).status).toBe("rate_limited");
    expect(fetchMock).toHaveBeenCalledTimes(1);
});

it("checks nested response status and rejects malformed data", async () => {
    fetchMock.mockResolvedValueOnce(Response.json({ jd_union_open_goods_query_responce: { queryResult: '{"code":403,"data":[]}' } }))
        .mockResolvedValueOnce(Response.json({ result: { success: false, result: [] } }))
        .mockResolvedValueOnce(Response.json({ aliexpress_affiliate_product_query_response: { resp_result: { resp_code: 403 } } }))
        .mockResolvedValueOnce(Response.json({ code: 10000, data: {} }))
        .mockRejectedValueOnce(Error("token=private"));
    for (const name of ["jd", "1688", "aliexpress"] as const) expect((await marketApiSearch(name, "hat")).status).toBe("api_rejected");
    expect((await marketApiSearch("douyin", "hat")).status).toBe("invalid_response");
    expect(await marketApiSearch("douyin", "hat")).toEqual({ market: "douyin", status: "unavailable", leads: [] });
});
