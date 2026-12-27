import { parse, type DefaultTreeAdapterMap } from "parse5";
import { z } from "zod";
import { approvedImage, listingTitle, marketLink } from "./links";
import { cardContent } from "./card";
import type { Lead } from "./collector";

type Card = { page: string; title: string };
const origin = "https://world.taobao.com";
const limit = 8;

// World combines both markets. Only follow public product anchors. Never
// derive an item ID or marketplace from an opaque URL or the shop name.
function cards(html: string) {
    const found = new Map<string, Card>();
    const nodes: DefaultTreeAdapterMap["node"][] = [parse(html)];
    while (nodes.length && found.size < limit) {
        const node = nodes.pop()!;
        if ("childNodes" in node) {
            for (let i = node.childNodes.length - 1; i >= 0; i--) nodes.push(node.childNodes[i]);
        }
        if (!("tagName" in node) || node.tagName !== "a") continue;
        const href = node.attrs.find(attr => attr.name === "href")?.value;
        const url = href && URL.parse(href, origin);
        if (!url || url.origin !== origin || url.username || url.password
            || !/^\/item\/[a-zA-Z0-9_-]{1,128}\.htm$/.test(url.pathname)) continue;
        const title = listingTitle(cardContent(node).title);
        const page = origin + url.pathname;
        if (title.length >= 2 && !found.has(page)) found.set(page, { page, title });
    }
    return [...found.values()];
}

const id = z.union([z.number().int().positive().safe(), z.string().regex(/^[1-9]\d{0,19}$/)]).transform(String);
const product = z.object({
    pageData: z.object({ currentUrl: z.string(), itemId: id }),
    httpData: z.object({
        normalItemResponse: z.object({
            success: z.literal(true), itemExist: z.literal(true), areaLimit: z.literal(false),
            item: z.object({ itemId: id, seoItemType: z.enum(["taobao", "tmall"]),
                images: z.array(z.string()).optional() }),
        }),
    }),
});

// Read the public product's server-rendered JSON as data only. Require the
// canonical page and both published IDs to match before using the card title.
function detail(html: string, card: Card): Lead | undefined {
    const start = "var b = ";
    const first = html.indexOf(start + '{"appData"');
    const last = html.indexOf(";for (var k in a)", first);
    if (first < 0 || last < 0) return;
    try {
        const data = JSON.parse(html.slice(first + start.length, last));
        const result = product.safeParse(data?.loaderData?.["pdp-pc"]?.data);
        if (!result.success) return;
        const { pageData, httpData } = result.data;
        const item = httpData.normalItemResponse.item;
        if (pageData.currentUrl !== card.page || pageData.itemId !== item.itemId) return;
        const market = item.seoItemType;
        const image = approvedImage(item.images?.[0] ?? "");
        return { market, title: card.title, link: marketLink(market, item.itemId),
            ...(image && image.length <= 2048 ? { image } : {}) };
    } catch { return; }
}

type Page = { status: string; http?: number; html?: string };

export async function worldListings(page: string, read: (url: string) => Promise<Page>) {
    const listing = await read(page);
    const leads = new Map<string, Lead>();
    if (listing.html === undefined) return { status: listing.status, http: listing.http, leads: [] };
    const items = cards(listing.html);
    let status = items.length || !listing.html.trim() ? "no_public_results" : "browser_required";
    let http = listing.http;
    // Share this bounded sample across both sources. Stop at access gates.
    for (let i = 0; i < items.length; i += 2) {
        const batch = items.slice(i, i + 2);
        const pages = await Promise.all(batch.map(card => read(card.page)));
        for (const [j, response] of pages.entries()) {
            if (!response.html) continue;
            const row = detail(response.html, batch[j]);
            if (row) leads.set(row.link, row);
        }
        const failure = pages.find(result => result.status !== "ok" && result.http !== 404 && result.http !== 410);
        if (failure) {
            status = failure.status;
            http = failure.http;
            break;
        }
    }
    return { status, http, leads: [...leads.values()] };
}

// One coordinator per backend process. Share only in-flight public requests,
// never credentials, completed results or a persistent log of search terms.
export function createWorldLookup(): typeof worldListings {
    const active = new Map<string, ReturnType<typeof worldListings>>();
    let paused: { until: number; status: string; http?: number } | undefined;
    return async (page, read) => {
        if (paused && Date.now() < paused.until) {
            return { status: paused.status, http: paused.http, leads: [] };
        }
        const existing = active.get(page);
        if (existing) return existing;
        const pending = worldListings(page, async url => {
            if (paused && Date.now() < paused.until) return { status: paused.status, http: paused.http };
            const response = await read(url);
            if (["verification_required", "login_required", "access_denied", "rate_limited"].includes(response.status)) {
                paused = { until: Date.now() + 5 * 60_000, status: response.status, http: response.http };
            }
            return response;
        });
        active.set(page, pending);
        try { return await pending; }
        finally { active.delete(page); }
    };
}
