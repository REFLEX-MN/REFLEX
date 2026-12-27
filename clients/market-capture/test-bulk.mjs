// Isolated extension host. Run the actual injected function on rendered fixture
// pages, including lazy images, nested cards, duplicates and hidden links.
import assert from "node:assert/strict";
import { chromium } from "playwright";
import { readFile } from "node:fs/promises";
const sites = [
    ["https://s.taobao.com/search?q=test", "https://item.taobao.com/item.htm?id=1"],
    ["https://list.tmall.com/search_product.htm?q=test", "https://detail.tmall.com/item.htm?id=1"],
    ["https://s.1688.com/selloffer/offer_search.htm?keywords=test", "https://detail.1688.com/offer/1.html"],
    ["https://mobile.yangkeduo.com/search_result.html?search_key=test", "https://mobile.yangkeduo.com/goods.html?goods_id=1"],
    ["https://www.alibaba.com/trade/search?SearchText=test", "https://www.alibaba.com/product-detail/test_1.html"],
    ["https://search.jd.com/Search?keyword=test", "https://item.jd.com/1.html"],
    ["https://www.douyin.com/search/test?type=goods", "https://haohuo.jinritemai.com/views/product/item2?id=1"],
    ["https://www.aliexpress.com/w/wholesale-test.html", "https://www.aliexpress.com/item/1.html"],
];
const browser = await chromium.launch({ channel: process.env.CHROME_CHANNEL ?? "chrome", headless: true });
try {
    const page = await browser.newPage();
    const active = await browser.newPage();
    const errors = [];
    page.on("pageerror", error => errors.push(error.message));
    page.setDefaultTimeout(5000);
    let current;
    const storage = {};
    await active.route("**/*", async route => {
        const href = current[1];
        const tracking = href.includes("?") ? "&" : "?";
        return route.fulfill({ contentType: "text/html", body: `
        <a href="${href}${tracking}ref=private"><h3>Black <b>hoodie</b></h3><img data-src="//img.alicdn.com/a.jpg"></a>
        <a href="${href}">Duplicate</a>
        <a href="${href.replace('1.html','2.html').replace('=1','=2')}">Blue sweater</a>
        <a hidden href="${href.replace('1.html','3.html').replace('=1','=3')}">Hidden</a>
        <a href="https://item.taobao.com.invalid/item.htm?id=9">Untrusted</a>` });
    });
    await page.exposeFunction("readTab", () => current[0]);
    await page.exposeFunction("runCapture", code => active.evaluate("(" + code + ")()"));
    await page.exposeFunction("getBatch", () => storage);
    await page.exposeFunction("saveBatch", data => { Object.assign(storage, data); });
    await page.addInitScript(() => {
        window.chrome = window.chrome || {};
        chrome.storage = { local: { get: getBatch, set: saveBatch } };
        chrome.tabs = { query: async () => [{ id: 1, url: await readTab() }] };
        chrome.scripting = { executeScript: async ({ func }) => [{ result: await runCapture(func.toString()) }] };
    });
    for (current of sites) {
        await active.goto(current[0]);
        await page.goto(new URL("build/capture.html", import.meta.url).href);
        await page.locator("#review").waitFor({ state: "visible" });
        assert.equal(await page.locator("#cards input").count(), 2);
        await page.click("#all");
        await page.locator("#cards input").last().uncheck();
        await page.click("#selected");
        await page.getByText("Saved locally.", { exact: false }).waitFor();
    }
    const download = page.waitForEvent("download");
    await page.click("#exportLeads");
    const file = await download;
    const batch = JSON.parse(await readFile(await file.path(), "utf8"));
    assert.deepEqual(batch.leads.map(row => row.link), sites.map(site => site[1]));
    assert(batch.leads.every(row => row.title === "Black hoodie" && row.image === "https://img.alicdn.com/a.jpg"));
    assert(!JSON.stringify(batch).includes("stock"));
    assert.deepEqual(errors, []);
    console.log("All eight bulk capture fixtures, cross-page selection, deduplication, image validation and export passed.");
} finally { await browser.close(); }
