// A small live sample. High-volume and concurrency tests run only on fixtures.
import { writeFile } from "node:fs/promises";
import { setTimeout as pause } from "node:timers/promises";
import sharp from "sharp";
import { boundedRead, publicCollector } from "../src/lib/markets/collector";
import { identify, type Market } from "../src/lib/markets/links";
import { LeadBatch } from "../src/lib/markets/offer";
import { queryWords, terms } from "../src/lib/markets/language";

const sources = ["taobao", "tmall", "alibaba", "aliexpress"] as const;
const queries = ["hoodie", "спорт гутал", "牛仔裤", "хар малгайтай цамц", "backpack", "даашинз",
    "T-shirt", "羽绒服", "white socks", "reflexnomatchzxq791238"];
const blocked = new Set<Market>();
const results: object[] = [];
const unique = new Set<string>();

async function main() {
    const successful = new Set<Market>();
    for (const [index, query] of queries.entries()) {
        const run = publicCollector(query);
        const words = queryWords(query);
        for (const market of sources) {
            if (blocked.has(market)) continue;
            const start = performance.now();
            const { leads, status, http } = await run(market);
            const ms = Math.round(performance.now() - start);
            if (["rate_limited", "verification_required", "access_denied", "login_required", "browser_required"].includes(status)) {
                blocked.add(market);
                if (market === "taobao" || market === "tmall") {
                    blocked.add("taobao");
                    blocked.add("tmall");
                }
            }
            const rows = leads.map(({ link, title, image }) => ({ link, title, image }));
            const keys = rows.map(row => identify(row.link)?.key);
            const valid = (!rows.length || LeadBatch.safeParse({ leads: rows }).success)
                && new Set(keys).size === rows.length && rows.every(row => {
                    const item = identify(row.link);
                    return item?.market === market && item.link === row.link && !/<\/?\w+[^>]*>/.test(row.title);
                });
            for (const key of keys) if (key) unique.add(key);
            const matches = rows.filter(row => words.every(word => terms(row.title).includes(word))).length;
            let photo = "untested";
            const image = rows.find(row => row.image)?.image;
            if (valid && image && index < 3) {
                try {
                    const bytes = await boundedRead(image, 6_000_000, 6000);
                    const pixel = await sharp(bytes, { limitInputPixels: 20_000_000 }).resize(1, 1).raw().toBuffer();
                    photo = pixel.length ? "decoded" : "empty";
                } catch { photo = "unavailable"; }
            }
            const control = query === queries.at(-1);
            if (!control && matches && valid) successful.add(market);
            if (photo === "unavailable" || photo === "empty") process.exitCode = 1;
            if (!valid || (control && rows.length) || (status === "ok") !== !!rows.length) process.exitCode = 1;
            const metrics = { query, market, status, http, ms, count: rows.length, matches, valid, photo };
            console.log(JSON.stringify(metrics));
            results.push({ ...metrics, rows });
        }
        await pause(1000);
    }
    console.log("Unique listings:", unique.size, "markets with matches:", [...successful], "paused:", [...blocked]);
    if (successful.size !== sources.length || blocked.size) process.exitCode = 1;
    if (process.argv[2]) await writeFile(process.argv[2], JSON.stringify(results, null, 2), { flag: "wx", mode: 0o600 });
}
main().catch(error => { console.error(error); process.exitCode = 1; });
