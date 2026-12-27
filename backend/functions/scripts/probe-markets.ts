import { markets, identify } from "../src/lib/markets/links";
import { publicCollector } from "../src/lib/markets/collector";

const q = process.argv.slice(2).join(" ") || "hoodie";
const detail = identify(q);
async function main() {
    const first = publicCollector(q);
    const retry = publicCollector(q);
    for (const market of detail ? [detail.market] : markets) {
        let result = await first(market);
        if (["timeout", "http_error", "unavailable", "no_public_results"].includes(result.status)) result = await retry(market);
        console.log(market, result.status, result.http, result.leads.length, result.leads[0]?.link ?? "");
    }
}
void main();
