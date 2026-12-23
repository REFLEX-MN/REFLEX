import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { fetchSupplierProduct, parsePinduoduoId, parseSupplierLink } from "../src/lib/providers/supplier-catalog";

const sku = { sku_id: 36410965966, properties_name: "0:0:颜色:黑色;1:1:尺码:M", price: "16.56", quantity: 221 };
const item = {
    num_iid: "1999629976",
    title: "短袖",
    pic_url: "//t00img.yangkeduo.com/tee.jpeg",
    item_imgs: [{ url: "https://t00img.yangkeduo.com/tee.jpeg" }, { url: "https://localhost/test" }],
    skus: { sku: [sku] },
};

describe("Pinduoduo supplier", () => {
    const request = vi.fn<typeof fetch>();
    beforeEach(() => {
        request.mockReset();
        vi.stubGlobal("fetch", request);
        vi.stubEnv("PINDUODUO_ENABLED", "true");
        vi.stubEnv("ONEBOUND_KEY", "example");
        vi.stubEnv("ONEBOUND_SECRET", "private");
    });
    afterEach(() => {
        vi.unstubAllEnvs();
        vi.unstubAllGlobals();
    });

    it("accepts explicit IDs and full links without contacting untrusted hosts", () => {
        expect(parsePinduoduoId(" 123 ")).toBe("123");
        expect(parsePinduoduoId("https://mobile.yangkeduo.com/goods.html?goods_id=123&x=1")).toBe("123");
        for (const link of ["https://pinduoduo.com.evil.com/?goods_id=123", "https://mobile.yangkeduo.com/a",
            "https://pinduoduo.com/?goods_id=123&goods_id=2", "-1", "1.5"]) {
            expect(() => parsePinduoduoId(link)).toThrow();
        }
        expect(request).not.toHaveBeenCalled();
    });

    it("keeps 1688 offers separate and requires a single-piece tier and purchase spec", async () => {
        const link = "https://detail.1688.com/offer/1999629976.html?from=share";
        expect(parseSupplierLink(link)).toEqual({ supplier: "1688", goodsId: item.num_iid });
        expect(parseSupplierLink(item.num_iid).supplier).toBe("pinduoduo");
        expect(() => parseSupplierLink(link.replace("1688.com", "1688.com.invalid"))).toThrow();
        vi.stubEnv("ALIBABA_1688_ENABLED", "false");
        await expect(fetchSupplierProduct(item.num_iid, "1688")).rejects.toMatchObject({ code: "1688_disabled" });
        vi.stubEnv("ALIBABA_1688_ENABLED", "true");
        const spec_id = "594b40c111b019af610a0078e4316373";
        const offer = { ...item, pic_url: "//cbu01.alicdn.com/a.jpg", priceRange: [[1, "19.90"], [5, "12.00"]],
            skus: { sku: [{ ...sku, spec_id }] } };
        request.mockResolvedValueOnce(Response.json({ error_code: "0000", item: offer }));
        const listing = await fetchSupplierProduct(item.num_iid, "1688");
        expect(listing.images).toEqual(["https://cbu01.alicdn.com/a.jpg"]);
        expect(listing.variants[0]).toMatchObject({ specId: spec_id, priceFen: 1990 });
        expect(String(request.mock.calls[0][0])).toContain("/1688/item_get/");
        for (const changes of [{ priceRange: [[2, 9]] }, { priceRange: [] }, { skus: { sku: [sku] } },
            { pic_url: "https://alicdn.com.invalid/tee.jpg" }]) {
            request.mockResolvedValueOnce(Response.json({ error_code: "0000", item: { ...offer, ...changes } }));
            await expect(fetchSupplierProduct(item.num_iid, "1688")).rejects.toMatchObject({ statusCode: 502 });
        }
    });

    it("requests uncached detail and keeps per-SKU pricing, labels and zero stock", async () => {
        const second = { sku_id: "123", properties_name: "0:0:颜色:黑色;1:2:尺码:L", price: 17.9, quantity: "0" };
        request.mockResolvedValue(Response.json({ error_code: "0000", item: { ...item, skus: { sku: [sku, second] } } }));
        expect(await fetchSupplierProduct(item.num_iid, "pinduoduo")).toEqual({
            goodsId: item.num_iid, title: item.title, description: "", images: ["https://t00img.yangkeduo.com/tee.jpeg"],
            variants: [
                { skuId: "36410965966", label: "黑色 / M", stock: 221, priceFen: 1656 },
                { skuId: "123", label: "黑色 / L", stock: 0, priceFen: 1790 },
            ],
        });
        const [input, options] = request.mock.calls[0];
        const url = new URL(String(input));
        expect(url.origin + url.pathname).toBe("https://api-gw.onebound.cn/pinduoduo/item_get/");
        expect(Object.fromEntries(url.searchParams)).toMatchObject({ cache: "no", num_iid: item.num_iid });
        expect(options?.redirect).toBe("error");
    });

    it.each([
        { num_iid: "111" },
        { skus: { sku: [sku, sku] } },
        { skus: { sku: [{ ...sku, quantity: null }] } },
        { skus: { sku: [{ ...sku, price: "" }] } },
        { skus: { sku: [{ ...sku, price: 0 }] } },
        { item_imgs: [], pic_url: "http://t00img.yangkeduo.com/tee.jpeg" },
    ])("rejects unreliable product data %j", async (changes) => {
        request.mockResolvedValue(Response.json({ error_code: "0000", item: { ...item, ...changes } }));
        await expect(fetchSupplierProduct(item.num_iid, "pinduoduo")).rejects.toMatchObject({ statusCode: 502 });
    });

    it("requires opt-in and does not return credential-bearing transport errors", async () => {
        vi.stubEnv("ONEBOUND_SECRET", "");
        await expect(fetchSupplierProduct(item.num_iid, "pinduoduo")).rejects.toMatchObject({ code: "pinduoduo_not_configured" });
        expect(request).not.toHaveBeenCalled();
        vi.stubEnv("ONEBOUND_SECRET", "private");
        request.mockRejectedValue(new Error("failed fetch ?secret=private"));
        await expect(fetchSupplierProduct(item.num_iid, "pinduoduo")).rejects.toThrow("Could not retrieve the Pinduoduo product");
    });
});

it("accepts only full Taobao and Alibaba.com product links and fails closed without a seller catalog", async () => {
    const taobao = "https://item.taobao.com/item.htm?id=123";
    const alibaba = "https://www.alibaba.com/product-detail/shirt_456.html";
    expect(parseSupplierLink(taobao)).toEqual({ supplier: "taobao", goodsId: "123" });
    expect(parseSupplierLink(alibaba)).toEqual({ supplier: "alibaba", goodsId: "456" });
    for (const link of [taobao + "&id=456", alibaba.replace(".com", ".com.example"), taobao.replace("https", "http")]) {
        expect(() => parseSupplierLink(link)).toThrow();
    }
    vi.stubEnv("DIRECT_SELLERS_ENABLED", "false");
    try {
        await expect(fetchSupplierProduct("456", "alibaba")).rejects.toMatchObject({ code: "contracts_disabled" });
    } finally {
        vi.unstubAllEnvs();
    }
});
