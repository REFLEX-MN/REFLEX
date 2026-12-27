// Run against a fresh demo Firestore emulator. No supplier or storefront requests.
import assert from "node:assert/strict";
import { db } from "../src/firebase";
import { Feed, ingest, Search, search } from "../src/lib/markets/catalog";
import { saveLeads } from "../src/lib/markets/leads";
import { marketLink, markets, type Market } from "../src/lib/markets/links";
import { LeadBatch } from "../src/lib/markets/offer";

const lead = (market: Market, n: number) => ({
    link: marketLink(market, String(1000000 + n)), title: "Black hoodie " + n,
});
const offer = (market: Market, n: number, observedAt: number) => ({
    ...lead(market, n), observedAt, seller: "test", currency: "CNY", minimum: 1,
    images: ["https://img.alicdn.com/fixture.jpg"],
    variants: [{ skuId: "M", label: "black M", priceMinor: 1999, stock: 9 }],
});
const count = async (name: string) => (await db.collection(name).count().get()).data().count;

async function main() {
    assert.equal(process.env.GCLOUD_PROJECT, "demo-reflex-markets");
    assert.match(process.env.FIRESTORE_EMULATOR_HOST ?? "", /^127\.0\.0\.1:\d+$/);
    process.env.DIRECT_CATALOG_ENABLED = "true";
    process.env.MARKET_PUBLIC_SEARCH = "false";
    process.env.MARKET_API_SOURCES = "";
    process.env.TAOBAO_GLOBAL_ENABLED = "false";
    const empty = ["marketOffers", "marketLeads", "products", "supplierPurchases"];
    for (const name of empty) assert.equal(await count(name), 0, "Use a fresh emulator");
    const batch = LeadBatch.parse({ leads: Array.from({ length: 200 }, (_, n) => lead("alibaba", n)) });
    const writes = await Promise.all(Array.from({ length: 4 }, (_, n) => saveLeads(batch, "tester" + n)));
    assert.equal(writes.reduce((total, row) => total + row.updated, 0), 200);
    assert.equal(await count("marketLeads"), 200);
    console.log("Four concurrent 200-row imports:", writes);
    const now = Date.now() - 30000;
    for (const m of markets) {
        await saveLeads({ leads: Array.from({ length: 200 }, (_, n) => lead(m, 200 + n)) }, "tester");
        await ingest(Feed.parse({ offers: Array.from({ length: 50 }, (_, n) => offer(m, n + 500, now)) }).offers, "tester");
    }
    assert.equal(await count("marketLeads"), 1800);
    assert.equal(await count("marketOffers"), 400);
    const latest = offer("taobao", 201, now + 500);
    await Promise.all([
        saveLeads({ leads: [lead("taobao", 201)] }, "tester"),
        ...[now + 500, now + 50, now + 100].map(observedAt =>
            ingest(Feed.parse({ offers: [{ ...latest, observedAt }] }).offers, "tester")),
    ]);
    assert.equal(await count("marketLeads"), 1799);
    assert.equal(await count("marketOffers"), 401);
    const detail = await search(Search.parse({ q: latest.link }));
    assert.equal(detail.savedLeads.length, 0);
    assert.equal(detail.results[0]?.observedAt, latest.observedAt);
    console.log("Lead promotion and out-of-order seller updates passed");
    const failures: string[] = [];
    const durations: number[] = [];
    for (const q of ["hoodie", "хар малгайтай цамц", "黑色连帽卫衣", ""]) {
        await Promise.all(markets.map(async market => {
            const start = performance.now();
            const result = await search(Search.parse({ q, markets: [market], live: true }));
            durations.push(Math.round(performance.now() - start));
            const { savedLeads, results } = result;
            assert(!result.publicSearch.length && !result.publicEnabled);
            assert([...savedLeads, ...results].every(row => row.market === market));
            if (savedLeads.length !== 50 || results.length !== 50 || !result.truncated) {
                failures.push([q || "(recent)", market, savedLeads.length, results.length].join(" "));
            }
        }));
    }
    for (const name of ["products", "supplierPurchases"]) assert.equal(await count(name), 0);
    durations.sort((a, b) => a - b);
    console.log({ searches: durations.length, p95ms: durations[Math.ceil(0.95 * durations.length) - 1], failures });
    assert.equal(failures.length, 0, "Market-specific results lost before ranking");
}
main().catch(error => { console.error(error); process.exitCode = 1; }).finally(() => db.terminate());
