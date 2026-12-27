import { searchTaobao, taobaoDetail, TaobaoFailure } from "../src/lib/markets/taobao-global";

async function main() {
    const rows = await searchTaobao(process.argv.slice(2).join(" ") || "hoodie");
    console.log("Taobao search succeeded. Unique listings:", rows.length);
    const match = rows.find(row => row.miId);
    if (!match?.miId) throw new TaobaoFailure("no_detail_candidate");
    const detail = await taobaoDetail(match.miId);
    if (detail.link !== match.lead.link) throw new TaobaoFailure("detail_mismatch");
    console.log("Taobao detail matched the search result.");
}

void main().catch(error => {
    console.error("Taobao probe failed:", error instanceof TaobaoFailure ? error.message : "unavailable");
    process.exitCode = 1;
});
