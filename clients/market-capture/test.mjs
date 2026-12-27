// Run against the built popup with an isolated browser and a stubbed extension
// host. No logged-in browser profile, network or actual seller data is used.
import assert from "node:assert/strict";
import { chromium } from "playwright";
import { readFile } from "node:fs/promises";
const browser = await chromium.launch({ channel: process.env.CHROME_CHANNEL ?? "chrome", headless: true });
try {
    const page = await browser.newPage();
    const messages = [];
    page.on("pageerror", error => messages.push(error.message));
    await page.route("https://**/*", route => route.abort());
    await page.addInitScript(() => {
        const link = "https://item.taobao.com/item.htm?id=111&tracking=private";
        let local = {};
        window.chrome = window.chrome || {};
        chrome.storage = { local: {
            get: async () => local, set: async data => { local = data; }, remove: async () => { local = {}; },
        } };
        chrome.tabs = { query: async () => [{ id: 1, url: link }] };
        chrome.scripting = { executeScript: async () => [{ result: {
            link, title: "黑色连帽卫衣", photos: ["https://img.alicdn.com/a.jpg", "https://example.org/not-allowed"],
        } }] };
    });
    await page.goto(new URL("build/capture.html", import.meta.url).href);
    page.setDefaultTimeout(5000);
    await page.waitForSelector("#editor", { state: "visible" });
    assert.equal(await page.inputValue("#photos"), "https://img.alicdn.com/a.jpg");
    await page.fill("#seller", "shop1");
    await page.selectOption("#currency", "CNY");
    await page.fill("#minimum", "1");
    for (const [key, value] of Object.entries({ SKU: "v01", Label: "黑色 / M", Price: "12.39", Stock: "8" })) {
        await page.getByPlaceholder(key).fill(value);
    }
    await page.check("#confirm");
    await page.click("#editor .primary");
    const downloadEvent = page.waitForEvent("download");
    await page.click("#export");
    const download = await downloadEvent;
    const batch = JSON.parse(await readFile(await download.path(), "utf8"));
    assert.equal(batch.offers[0].link, "https://item.taobao.com/item.htm?id=111");
    assert.deepEqual(batch.offers[0].variants, [{ skuId: "v01", label: "黑色 / M", priceMinor: 1239, stock: 8 }]);
    assert.deepEqual(messages, []);
    console.log("Capture form, review, tracking removal and JSON export passed.");
} finally { await browser.close(); }
