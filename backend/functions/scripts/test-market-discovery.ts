import assert from "node:assert/strict";
import { writeFile } from "node:fs/promises";
import { LeadBatch } from "../src/lib/markets/offer";
import { identify } from "../src/lib/markets/links";
import { saveLeads } from "../src/lib/markets/leads";
import { Search, search } from "../src/lib/markets/catalog";
import { db } from "../src/firebase";

async function main() {
    assert.equal(process.env.GCLOUD_PROJECT, "demo-reflex-markets");
    assert.match(process.env.FIRESTORE_EMULATOR_HOST ?? "", /^127\.0\.0\.1:\d+$/);
    process.env.DIRECT_CATALOG_ENABLED = "true";
    process.env.MARKET_PUBLIC_SEARCH = "true";
    process.env.MARKET_API_SOURCES = "";
    process.env.TAOBAO_GLOBAL_ENABLED = "false";
    const markets = ["taobao", "tmall", "alibaba", "aliexpress"];
    process.env.MARKET_PUBLIC_SOURCES = markets.join(",");
    const { publicSearch } = await search(Search.parse({ q: "hoodie", live: true }));
    assert.deepEqual(publicSearch.map(row => row.market), markets);
    const batch = LeadBatch.parse({ leads: publicSearch.flatMap(source => {
        console.log(source.market, source.status, source.leads.length);
        return source.leads.map(({ title, link, image }) => {
            assert.equal(identify(link)?.market, source.market);
            assert.doesNotMatch(title, /<\/?strong>/i);
            return { title, link, image };
        });
    }) });
    const saved = await saveLeads(batch, "local-test");
    const replay = await saveLeads(batch, "local-test");
    assert.equal(saved.updated, batch.leads.length);
    assert.deepEqual(replay, { updated: 0, skipped: batch.leads.length });
    process.env.MARKET_PUBLIC_SEARCH = "false";
    for (const source of publicSearch) {
        assert(source.leads.length, source.market + " returned " + source.status);
        const offline = await search(Search.parse({ q: "малгайтай цамц", markets: [source.market] }));
        assert(offline.savedLeads.length > 0, "No local hoodie matches for " + source.market);
        assert(offline.savedLeads.every(row => row.market === source.market));
        assert.equal(offline.publicSearch.length, 0);
        assert.equal(offline.results.length, 0);
        const direct = await search(Search.parse({ q: source.leads[0].link }));
        assert.equal(direct.savedLeads[0]?.link, source.leads[0].link);
        console.log(source.market, "local matches", offline.savedLeads.length);
    }
    for (const name of ["marketOffers", "products", "supplierPurchases"]) {
        assert((await db.collection(name).limit(1).get()).empty);
    }
    if (process.argv[2]) {
        await writeFile(process.argv[2], JSON.stringify(batch, null, 2) + "\n", { flag: "wx", mode: 0o600 });
    }
    console.log({ liveLinks: batch.leads.length, saved, replay, published: 0 });
}

main().catch(error => { console.error(error); process.exitCode = 1; }).finally(() => db.terminate());
