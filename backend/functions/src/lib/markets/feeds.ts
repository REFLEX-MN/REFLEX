import { z } from "zod";
import { boundedRead } from "./collector";
import { Feed, ingest } from "./catalog";
import { listingIdentity, Market } from "./links";

// Only deployment operators can set the URLs. A supplier is restricted to its
// own market and seller ID. Keep signed feed URLs out of logs and API responses.
const feeds = z.array(z.object({
    market: Market, seller: z.string().min(1).max(120),
    url: z.string().url().refine(value => {
        const url = URL.parse(value);
        return url?.protocol === "https:" && !url.username && !url.password && !url.port;
    }),
})).max(16);

export async function pullFeeds(config: string) {
    const sources = feeds.parse(JSON.parse(config));
    const results = [];
    for (let i = 0; i < sources.length; i += 4) {
        const batch = await Promise.all(sources.slice(i, i + 4).map(async source => {
            const { market, seller, url } = source;
            for (let attempt = 1; attempt <= 2; attempt++) {
                try {
                    const bytes = await boundedRead(url, 900_000, 8000);
                    const { offers } = Feed.parse(JSON.parse(bytes.toString("utf8")));
                    if (offers.some(row => row.seller !== seller || listingIdentity(row.link).market !== market)) break;
                    return { market, seller, ok: true, ...await ingest(offers, "scheduler") };
                } catch { /* Never surface signed URLs or payloads. */ }
            }
            return { market, seller, ok: false };
        }));
        results.push(...batch);
    }
    return results;
}
