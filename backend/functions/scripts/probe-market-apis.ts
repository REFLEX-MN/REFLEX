import { markets } from "../src/lib/markets/links";
import { apiMarkets, marketApiSearch } from "../src/lib/markets/market-apis";
import { LeadBatch } from "../src/lib/markets/offer";

async function main() {
    const query = process.argv.slice(2).join(" ") || "hoodie";
    const selected = apiMarkets();
    if (!selected.length) {
        console.error("Set MARKET_API_SOURCES to the markets to test:", markets.join(","));
        process.exitCode = 1;
        return;
    }
    for (const market of selected) {
        let result = await marketApiSearch(market, query);
        if (result.status === "unavailable" || result.status === "http_error") result = await marketApiSearch(market, query);
        const leads = result.leads.map(({ link, title, image }) => ({ link, title, image }));
        const valid = LeadBatch.safeParse({ leads }).success;
        const status = result.status === "ok" && !valid ? "invalid_leads" : result.status;
        console.log(market, status, leads.length);
        if (status !== "ok") process.exitCode = 1;
    }
}

void main().catch(() => { console.error("API check failed"); process.exitCode = 1; });
