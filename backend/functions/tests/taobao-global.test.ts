import { afterEach, beforeEach, expect, it, vi } from "vitest";
import { searchTaobao, taobaoDetail, taobaoLeads } from "../src/lib/markets/taobao-global";

const credentials = { appKey: "unit-app", appSecret: "unit-secret", accessToken: "unit-token" };
const row = { item_id: "727759045119", mi_id: "private-id", title: "卫衣",
    multi_language_info: { title: "Hoodie" }, main_image_url: "https://img.alicdn.com/product.jpg",
    inventory: "12", price: "99.00" };
const lead = { market: "taobao", link: "https://item.taobao.com/item.htm?id=727759045119",
    title: "Hoodie", image: row.main_image_url };
const request = vi.fn<typeof fetch>();
beforeEach(() => {
    vi.stubEnv("TAOBAO_GLOBAL_JSON", JSON.stringify(credentials));
    vi.stubGlobal("fetch", request);
});
afterEach(() => {
    request.mockReset();
    vi.restoreAllMocks();
    vi.unstubAllGlobals();
    vi.unstubAllEnvs();
});

it("signs UTF-8 parameters before form encoding and limits the response to unique leads", async () => {
    vi.spyOn(Date, "now").mockReturnValue(1700000000000);
    request.mockResolvedValue(Response.json({ code: "0", biz_error_code: "null", data: { data: [row, row] } }));
    expect(await taobaoLeads("hoodie")).toEqual({ market: "taobao", status: "ok", leads: [lead] });
    const [url, options] = request.mock.calls[0];
    expect(url).toBe("https://api.taobao.global/rest/traffic/item/search");
    expect(options).toMatchObject({ method: "POST", redirect: "error" });
    const params = new URLSearchParams(String(options?.body));
    expect(params.get("keyword")).toBe("连帽卫衣");
    expect(params.get("sign")).toBe("67482D61B39B5FA504500EF4051F7DA1A472F931F32C5755DFED6C96D24D812D");
    expect(params.toString()).not.toContain(credentials.appSecret);
});

it("uses the TaoWorld ID for details and drops untrusted photos", async () => {
    request.mockResolvedValueOnce(Response.json({ code: 0, data: { data: [row] } }))
        .mockResolvedValueOnce(Response.json({ code: "0", data: { ...row, main_image_url: undefined,
            pic_urls: ["https://example.com/private"] } }));
    const [result] = await searchTaobao("hoodie");
    expect(await taobaoDetail(result.miId!)).toEqual({ ...lead, image: undefined });
    const [url, options] = request.mock.calls[1];
    expect(url).toBe("https://api.taobao.global/rest/traffic/item/get");
    const params = new URLSearchParams(String(options?.body));
    expect(params.get("mi_id")).toEqual("private-id");
    expect(params.has("item_id")).toBe(false);
    expect(params.has("item_url")).toBe(false);
});

it.each([
    [{ code: "MissingParameter", message: "unit-token", data: { data: [row] } }, "api_rejected"],
    [{ code: "0", biz_error_code: "Denied", data: { data: [row] } }, "api_rejected"],
    [{ code: "0", data: { data: [] } }, "no_public_results"],
    [{ code: "0", data: { data: [{ ...row, item_id: 1e18 }] } }, "unavailable"],
    [{ code: "0", data: {} }, "unavailable"],
] as const)("handles provider response %# without disclosing raw errors", async (body, status) => {
    request.mockResolvedValue(Response.json(body));
    expect(await taobaoLeads("hat")).toEqual({ market: "taobao", status, leads: [] });
});

it("does not send queries when unconfigured, or retry quota failures", async () => {
    request.mockResolvedValue(new Response(null, { status: 429 }));
    expect((await taobaoLeads("hat")).status).toBe("rate_limited");
    vi.stubEnv("TAOBAO_GLOBAL_JSON", "{}");
    expect((await taobaoLeads("hat")).status).toBe("configuration_required");
    expect(request).toHaveBeenCalledTimes(1);
});
