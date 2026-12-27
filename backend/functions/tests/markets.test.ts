import { afterEach, describe, expect, it, vi } from "vitest";
import { approvedImage, identify, marketLink, markets, searchMarket } from "../src/lib/markets/links";
import { localize, terms } from "../src/lib/markets/language";
import { collect, extract, publicCollector, searchPage } from "../src/lib/markets/collector";
import { Feed, similarity } from "../src/lib/markets/catalog";
import { createWorldLookup } from "../src/lib/markets/world";
import { groupOptions } from "../src/lib/markets/import";
import { pullFeeds } from "../src/lib/markets/feeds";

afterEach(() => {
    vi.unstubAllGlobals();
    vi.unstubAllEnvs();
});

describe.each(markets)("%s direct listing", market => {
    const id = market === "1688" ? "123456789012345" : "1234567890123456789";
    const link = marketLink(market, id);
    it("preserves exact ID and removes tracking parameters", () => {
        const url = new URL(link);
        url.searchParams.set("utm", "share");
        expect(identify(url.href)).toEqual({ market, id, key: market + "_" + id, link });
        url.username = "other";
        expect(identify(url.href)).toBeUndefined();
        url.username = "";
        url.hostname += ".example.org";
        expect(identify(url.href)).toBeUndefined();
    });

    it("extracts structured product data and ignores other items on the detail page", () => {
        const page = '<a href="' + link + '">Edit selections</a>' +
            '<script type="application/ld+json">' + JSON.stringify({ "@graph": [
                { "@type": "Product", url: marketLink(market, "1"), name: "other" },
                { "@type": "Product", "@id": id, name: "Black hoodie", image: ["//img.alicdn.com/black.jpeg"],
                    offers: { lowPrice: "12.34", priceCurrency: "CNY" } },
            ] }) + "</script>";
        expect(extract(page, link, market)).toEqual([{ market, title: "Black hoodie", link,
            image: "https://img.alicdn.com/black.jpeg", price: "12.34", currency: "CNY" }]);
    });

    it("deduplicates organic links and encodes supplied queries as text", () => {
        const page = searchPage(market, "黑色 &foo=value");
        expect(new URL(page).searchParams.has("foo")).toBe(false);
        expect(extract(('<a href="' + link + '"><img alt="Hoodie"></a>').repeat(3), page, market))
            .toMatchObject([{ market, link, title: "Hoodie" }]);
    });
});

it("never accepts generic mobile landing pages, redirects or duplicate IDs", async () => {
    const page = marketLink("pinduoduo", "123");
    expect(extract('<meta property="og:title" content="拼多多商城"><meta property="og:image" content="//foo.pddpic.com/a">', page, "pinduoduo")).toEqual([]);
    expect(identify(page + "&goods_id=2")).toBeUndefined();
    expect(approvedImage("https://img.alicdn.com.invalid/test")).toBeUndefined();
    expect(approvedImage("https://127.0.0.1/")).toBeUndefined();
    const request = vi.fn().mockResolvedValue(new Response(null, { status: 302 }));
    vi.stubGlobal("fetch", request);
    expect((await collect("pinduoduo", page)).status).toBe("unavailable");
    expect(request.mock.calls[0][1].redirect).toBe("error");
});

it("matches apparel across languages while retaining brand and model", () => {
    expect(localize("REFLEX 黑色宽松连帽卫衣 909")).toBe("REFLEX хар сул загвартай малгайтай цамц 909");
    expect(localize("хар малгайтай цамц", "zh")).toBe("黑色 连帽卫衣");
    expect(terms("黑色宽松连帽卫衣")).toEqual(expect.arrayContaining(["black", "oversized", "hoodie", "хар"]));
    expect(localize("t-shirt XS")).toBe("футболк XS");
    expect(similarity("ffffffffffffffff", "0000000000000000")).toBe(0);
});

it("validates explicit variant information and two-attempt feed isolation", async () => {
    vi.stubEnv("DIRECT_CATALOG_ENABLED", "true");
    const offer = { seller: "abc", title: "Shirt", currency: "USD", minimum: 2, observedAt: Date.now(),
        link: marketLink("jd", "4"), images: ["https://img.360buyimg.com/a"],
        variants: [{ skuId: "abc", label: "M", priceMinor: 400, stock: 5 }] };
    const valid = (patch: object) => Feed.safeParse({ offers: [{ ...offer, ...patch }] }).success;
    expect(valid({})).toBe(true);
    expect(valid({ variants: [...offer.variants, ...offer.variants] })).toBe(false);
    expect(valid({ variants: [{ ...offer.variants[0], stock: undefined }] })).toBe(false);
    expect(valid({ currency: "MNT" })).toBe(false);
    const request = vi.fn(async (url: string) => {
        if (url.endsWith("jd")) throw Error("fail");
        return Response.json({ offers: [offer] });
    });
    vi.stubGlobal("fetch", request);
    const config = JSON.stringify(["jd", "1688"].map(market => ({ seller: "abc", market, url: "https://example.org/private/" + market })));
    const result = await pullFeeds(config);
    expect(result.map(report => report.ok)).toEqual([false, false]);
    expect(request).toHaveBeenCalledTimes(3);
    expect(JSON.stringify(result)).not.toContain("private");
});

it("reads nested AliExpress headings and lazy images after a search redirect", async () => {
    const request = vi.fn()
        .mockResolvedValueOnce(Response.redirect("https://www.aliexpress.com/w/wholesale-hoodie.html", 301))
        .mockResolvedValueOnce(new Response(`
            <a href="//www.aliexpress.com/item/1005013849866235.html?aff=123">
                <div><img data-src="//ae01.alicdn.com/a.jpg" alt="Generic">
                <h3>Black <strong>hoodie</strong></h3><p>$10</p></div>
            </a>`));
    vi.stubGlobal("fetch", request);
    const result = await collect("aliexpress", "hoodie");
    expect(result.status).toBe("ok");
    expect(result.leads).toEqual([{ market: "aliexpress", title: "Black hoodie",
        link: "https://www.aliexpress.com/item/1005013849866235.html", image: "https://ae01.alicdn.com/a.jpg" }]);
    expect(request.mock.calls[0][1].redirect).toBe("manual");
});

it("limits a Tmall search redirected to Taobao to the selected market", async () => {
    vi.stubGlobal("fetch", vi.fn().mockResolvedValueOnce(Response.redirect("https://s.taobao.com/search?q=test"))
        .mockResolvedValueOnce(new Response(`
        <a href="https://item.taobao.com/item.htm?id=22"><div>Taobao listing</div></a>
        <a href="https://detail.tmall.com/item.htm?id=23"><div class="item-title"><span>Blue sweater</span></div></a>`)));
    expect((await collect("tmall", "test & more")).leads).toEqual([
        { title: "Blue sweater", market: "tmall", link: "https://detail.tmall.com/item.htm?id=23" },
    ]);
});

it.each([
    ["https://www.aliexpress.com.evil.example/w/wholesale-shirt.html", "redirect_rejected"],
    ["https://user@www.aliexpress.com/w/wholesale-shirt.html", "redirect_rejected"],
    ["https://s.taobao.com/search", "redirect_rejected"],
    ["https://www.aliexpress.com/checkout", "redirect_rejected"],
    ["https://cfe.m.jd.com/privatedomain/risk_handler/123", "verification_required"],
    ["https://login.taobao.com/", "login_required"],
])("stops at %s without requesting the destination", async (location, status) => {
    const request = vi.fn().mockResolvedValue(Response.redirect(location));
    vi.stubGlobal("fetch", request);
    expect((await collect("aliexpress", "shirt")).status).toBe(status);
    expect(request).toHaveBeenCalledTimes(1);
});

it("distinguishes a script shell, a rate limit and an ordinary empty result", async () => {
    vi.stubGlobal("fetch", vi.fn().mockResolvedValueOnce(new Response("<div></div><script>showResults()</script>"))
        .mockResolvedValueOnce(new Response("", { status: 429 })).mockResolvedValueOnce(new Response("no products")));
    expect((await collect("1688", "hoodie")).status).toBe("browser_required");
    expect((await collect("jd", "hoodie")).status).toBe("rate_limited");
    expect((await collect("pinduoduo", "hoodie")).status).toBe("no_public_results");
});

const worldCard = (name: string) => `<a href="/item/${name}.htm?spm=track">
    <div><div class="item-title">黑色<b>連帽衛衣</b></div><span>¥300</span></div></a>`;
const worldDetail = (name: string, market: string, itemId: string | number, patch: object = {}) => {
    const data = {
        pageData: { itemId, currentUrl: "https://world.taobao.com/item/" + name + ".htm" },
        httpData: { normalItemResponse: {
            success: true, areaLimit: false, itemExist: true,
            item: { itemId, seoItemType: market, images: ["//img.alicdn.com/photo.jpg"] },
            ...patch,
        } },
    };
    const payload = { appData: null, loaderData: { "pdp-pc": { data } } };
    return new Response("<script>var b = " + JSON.stringify(payload) + ";for (var k in a) {} </script>");
};

it("shares one World search and classifies listings only from matching detail pages", async () => {
    const request = vi.fn().mockResolvedValueOnce(new Response(
        worldCard("a") + worldCard("a") + worldCard("b") +
        '<a href="https://world.taobao.com.invalid/item/e.htm">Other host</a>' +
        '<a href="https://user@world.taobao.com/item/z.htm">Credentials</a>' +
        '<a href="/account/login.htm">Account</a>'))
        .mockResolvedValueOnce(worldDetail("a", "taobao", "9007199254740993"))
        .mockResolvedValueOnce(worldDetail("b", "tmall", 4321));
    vi.stubGlobal("fetch", request);
    const run = publicCollector("малгайтай цамц");
    const [a, b] = await Promise.all([run("taobao"), run("tmall")]);
    expect(request.mock.calls.map(([url]) => decodeURIComponent(url))).toEqual([
        "https://world.taobao.com/product/连帽卫衣.htm",
        "https://world.taobao.com/item/a.htm", "https://world.taobao.com/item/b.htm",
    ]);
    expect(request.mock.calls.every(([, options]) => options.redirect === "error")).toBe(true);
    expect(a.leads).toEqual([{ market: "taobao", link: marketLink("taobao", "9007199254740993"),
        title: "黑色連帽衛衣", image: "https://img.alicdn.com/photo.jpg" }]);
    expect(b.leads).toEqual([{ market: "tmall", link: marketLink("tmall", "4321"),
        title: "黑色連帽衛衣", image: "https://img.alicdn.com/photo.jpg" }]);
    expect(terms(b.leads[0].title)).toContain("hoodie");
    expect(localize("連帽運動衫", "zh")).toBe("连帽卫衣");
});

it("rejects mismatched, restricted, malformed and unclassified World listings and limits fan-out", async () => {
    const request = vi.fn().mockResolvedValueOnce(new Response(Array.from("abcdefghi", worldCard).join("")))
        .mockResolvedValueOnce(worldDetail("other", "tmall", 1))
        .mockResolvedValueOnce(worldDetail("b", "taobao", 2, { item: { itemId: 3, seoItemType: "taobao" } }))
        .mockResolvedValueOnce(worldDetail("c", "tmall", 4, { areaLimit: true }))
        .mockResolvedValueOnce(worldDetail("d", "tmall", 5, { itemExist: false }))
        .mockResolvedValueOnce(worldDetail("e", "other", 6))
        .mockResolvedValueOnce(worldDetail("f", "taobao", Number.MAX_SAFE_INTEGER + 1))
        .mockResolvedValueOnce(new Response('<script>var b = {"appData":broken};for (var k in a) {}</script>'))
        .mockResolvedValueOnce(new Response("gone", { status: 410 }));
    vi.stubGlobal("fetch", request);
    const run = publicCollector("hoodie");
    for (const market of ["taobao", "tmall"] as const) {
        expect(await run(market)).toMatchObject({ status: "no_public_results", leads: [] });
    }
    expect(request).toHaveBeenCalledTimes(9);
});

it("stops World detail batches on verification and keeps already verified leads separate", async () => {
    const request = vi.fn().mockResolvedValueOnce(new Response(Array.from("abc", worldCard).join("")))
        .mockResolvedValueOnce(new Response("<title>安全验证</title>"))
        .mockResolvedValueOnce(worldDetail("b", "tmall", 2));
    vi.stubGlobal("fetch", request);
    const run = publicCollector("hoodie");
    expect(await run("taobao")).toMatchObject({ status: "verification_required", leads: [] });
    expect((await run("tmall")).leads).toHaveLength(1);
    expect(request).toHaveBeenCalledTimes(3);
});

it("uses Alibaba wholesale pages for localized terms and strips tracking on product links", async () => {
    const path = "https://www.alibaba.com/wholesale/black-hoodie.html";
    expect(searchPage("alibaba", "хар малгайтай цамц")).toBe(path);
    expect(searchMarket(path)).toBe("alibaba");
    expect(searchMarket(path.replace("black-hoodie", "a/b"))).toBeUndefined();
    expect(new URL(searchPage("alibaba", "../catalog?a=1")).pathname).toBe("/trade/search");
    const link = "https://www.alibaba.com/product-detail/Custom-Hoodie_1597890.html";
    vi.stubGlobal("fetch", vi.fn().mockResolvedValueOnce(new Response(
        `<a href="${link}?spm=tracking" title="Black &lt;strong&gt;hoodie&lt;/strong&gt;"><img data-src="//s.alicdn.com/x.jpg"><h2>Black hoodie</h2></a>`)));
    expect((await collect("alibaba", "black hoodie")).leads).toEqual([
        { market: "alibaba", link, image: "https://s.alicdn.com/x.jpg", title: "Black hoodie" },
    ]);
});

it.each(["alibaba", "aliexpress"] as const)("rejects unrelated recommendations on %s and accepts localized multi-word titles", async market => {
    const html = ["Power relay 24V", "Red hoodies", "Black pullover hoodies"].map((title, i) =>
        `<a href="${marketLink(market, String(i + 1))}">${title}</a>`).join("");
    vi.stubGlobal("fetch", vi.fn(async () => new Response(html)));
    expect(await collect(market, "nonexistentZXQ791238")).toMatchObject({ status: "no_public_results", leads: [] });
    expect((await collect(market, "хар малгайтай цамц")).leads.map(row => row.title)).toEqual(["Black pullover hoodies"]);
});

it("stops both World searches after a script-only page instead of reporting no matches", async () => {
    const request = vi.fn().mockResolvedValueOnce(new Response(Array.from("abcdef", worldCard).join("")))
        .mockResolvedValueOnce(new Response("<script>load()</script>"))
        .mockResolvedValueOnce(new Response("<script>load()</script>"));
    vi.stubGlobal("fetch", request);
    const run = publicCollector("shirt");
    const results = await Promise.all([run("tmall"), run("taobao")]);
    expect(results.map(row => row.status)).toEqual(["browser_required", "browser_required"]);
    expect(request).toHaveBeenCalledTimes(3);
});

it("keeps good cards importable when a neighboring URL or image is oversized", async () => {
    const long = "x".repeat(2100);
    const page = `<a href="https://www.alibaba.com/product-detail/${long}_123.html">Hoodie one</a>
        <a href="https://www.alibaba.com/product-detail/test_234.html"><img src="https://s.alicdn.com/${long}">Hoodie two</a>`;
    vi.stubGlobal("fetch", vi.fn(async () => new Response(page)));
    const result = await collect("alibaba", "hoodie");
    expect(result.leads).toHaveLength(1);
    expect(result.leads[0]).toMatchObject({ title: "Hoodie two", image: undefined });
});

it("coalesces concurrent staff lookups and pauses both markets when World requests verification", async () => {
    const request = vi.fn().mockResolvedValueOnce(new Response(worldCard("a") + worldCard("b")))
        .mockResolvedValueOnce(new Response("<script>location.href='/captcha'</script>"))
        .mockResolvedValueOnce(worldDetail("b", "tmall", 42))
        .mockResolvedValueOnce(new Response(worldCard("c")))
        .mockResolvedValueOnce(worldDetail("c", "taobao", 57));
    vi.stubGlobal("fetch", request);
    const lookup = createWorldLookup();
    const clock = vi.spyOn(Date, "now").mockReturnValue(5000);
    try {
        const rows = await Promise.all(Array.from({ length: 100 }, (_, i) =>
            publicCollector(i % 2 ? "hoodie" : "малгайтай цамц", lookup)(i % 2 ? "tmall" : "taobao")));
        expect(rows.filter(row => row.status === "verification_required")).toHaveLength(50);
        expect(rows.filter(row => row.leads[0]?.link === marketLink("tmall", "42"))).toHaveLength(50);
        clock.mockReturnValue(304999);
        expect(await publicCollector("jeans", lookup)("tmall")).toMatchObject({ status: "verification_required", leads: [] });
        expect(request).toHaveBeenCalledTimes(3);
        clock.mockReturnValue(305001);
        expect(await publicCollector("jeans", lookup)("taobao")).toMatchObject({ status: "ok" });
        expect(request).toHaveBeenCalledTimes(5);
    } finally { clock.mockRestore(); }
});

it("keeps compact seller labels in the right size group and rejects ambiguous sizes", () => {
    const options = (...labels: string[]) => groupOptions({
        goodsId: "1", title: "Test", currency: "CNY", description: "", images: [], observedAt: 1,
        variants: labels.map((label, i) => ({ label, skuId: String(i), priceFen: 100, stock: 1 })),
    });
    expect(options("Black/M", "Black ／ L", "黑色/均码")).toMatchObject([
        { color: "Black", variants: [{ size: "M" }, { size: "L" }] },
        { color: "黑色", variants: [{ size: "ONE" }] },
    ]);
    for (const label of ["Black/M/L", "黑色/5XL", "Black M", "/M", "M/"]) expect(() => options(label)).toThrow();
});
