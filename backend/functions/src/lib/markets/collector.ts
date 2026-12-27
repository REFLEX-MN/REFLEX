import { parse, type DefaultTreeAdapterMap } from "parse5";
import { approvedImage, identify, listingTitle, searchMarket, type Market } from "./links";
import { localize, queryWords, terms } from "./language";
import { cardContent } from "./card";
import { worldListings } from "./world";

type Node = DefaultTreeAdapterMap["node"];
export type Lead = { market: Market; link: string; title: string; image?: string; price?: string; currency?: string };
export const searchPage = (market: Market, q: string) => {
    const overseas = market === "alibaba" || market === "aliexpress";
    const keyword = localize(q, overseas ? "en" : "zh");
    const word = encodeURIComponent(keyword);
    if (market === "alibaba" && /^[a-z0-9]+(?:[ -]+[a-z0-9]+)*$/i.test(keyword)) {
        return "https://www.alibaba.com/wholesale/" + keyword.toLowerCase().replace(/[ -]+/g, "-") + ".html";
    }
    if ((market === "taobao" || market === "tmall") && /^[\p{L}\p{N}][\p{L}\p{N} -]*$/u.test(keyword)) {
        return "https://world.taobao.com/product/" + word + ".htm";
    }
    return {
        taobao: "https://s.taobao.com/search?q=" + word,
        tmall: "https://list.tmall.com/search_product.htm?q=" + word,
        "1688": "https://s.1688.com/selloffer/offer_search.htm?keywords=" + word,
        pinduoduo: "https://mobile.yangkeduo.com/search_result.html?search_key=" + word,
        alibaba: "https://www.alibaba.com/trade/search?SearchText=" + word,
        jd: "https://search.jd.com/Search?keyword=" + word,
        douyin: "https://www.douyin.com/search/" + word + "?type=goods",
        aliexpress: "https://www.aliexpress.com/wholesale?SearchText=" + word,
    }[market];
};

export async function boundedRead(url: string, max: number, timeout: number) {
    const response = await fetch(url, { redirect: "error", signal: AbortSignal.timeout(timeout),
        headers: { "user-agent": "REFLEX-Catalog/1.0" } });
    return readBody(response, max);
}

export async function readBody(response: Response, max: number) {
    if (!response.ok || !response.body || Number(response.headers.get("content-length")) > max) throw Error("unavailable");
    const chunks: Uint8Array[] = [];
    let bytes = 0;
    for await (const chunk of response.body) {
        bytes += chunk.length;
        if (bytes > max) throw Error("too_large");
        chunks.push(chunk);
    }
    return Buffer.concat(chunks);
}

// Public, server-rendered metadata is a discovery hint only. It never sets
// inventory. No browser sessions, script execution, sign-in or challenge retries.
export function extract(html: string, page: string, market: Market) {
    const leads = new Map<string, Lead>();
    const detail = identify(page);
    const add = (link: unknown, title: unknown, image: unknown, price?: unknown, currency?: unknown) => {
        if (typeof link !== "string" || typeof title !== "string") return;
        const url = URL.parse(link, page);
        if (!url) return;
        const item = identify(url.href);
        if (!item || item.market !== market || (detail && detail.key !== item.key)) return;
        const name = listingTitle(title);
        if (item.link.length > 2048) return;
        if (/^(拼多多商城|拼多多|淘宝网|京东商城|AliExpress|登录|sign in)$/i.test(name) || name.length < 2 || leads.has(item.key) || leads.size >= 20) return;
        leads.set(item.key, { market, link: item.link, title: name,
            image: typeof image === "string" && image.length <= 2048 ? approvedImage(image) : undefined,
            price: /^\d{1,9}(\.\d{1,2})?$/.test(String(price)) ? String(price) : undefined,
            currency: typeof currency === "string" && /^[A-Z]{3}$/.test(currency) ? currency : undefined });
    };
    function structured(value: unknown, depth = 0) {
        if (!value || typeof value !== "object" || depth > 8) return;
        if (Array.isArray(value)) {
            for (const entry of value.slice(0, 100)) structured(entry, depth + 1);
            return;
        }
        const data = value as Record<string, unknown>;
        if (data["@type"] === "Product") {
            const offer = data.offers as Record<string, unknown> | undefined;
            const image = Array.isArray(data.image) ? data.image[0] : data.image;
            const href = detail && String(data["@id"]) === detail.id ? detail.link : data.url ?? offer?.url ?? detail?.link;
            add(href, data.name, image?.url ?? image, offer?.price ?? offer?.lowPrice, offer?.priceCurrency);
        }
        for (const key of ["@graph", "itemListElement", "item", "mainEntity"]) structured(data[key], depth + 1);
    }
    const meta = new Map<string, string>();
    const nodes: Node[] = [parse(html)];
    while (nodes.length) {
        const node = nodes.pop()!;
        if ("childNodes" in node) for (let i = node.childNodes.length - 1; i >= 0; i--) nodes.push(node.childNodes[i]);
        if (!("tagName" in node)) continue;
        const attr = (name: string) => node.attrs.find(a => a.name === name)?.value;
        if (node.tagName === "meta") meta.set(attr("property") ?? "", attr("content") ?? "");
        if (node.tagName === "script" && attr("type") === "application/ld+json") {
            const first = node.childNodes[0];
            if (first && "value" in first) {
                try { structured(JSON.parse(first.value)); } catch { /* Skip malformed markup. */ }
            }
        }
        if (!detail && node.tagName === "a" && attr("href")) {
            const href = URL.parse(attr("href")!, page);
            if (!href || identify(href.href)?.market !== market) continue;
            const card = cardContent(node);
            add(href.href, attr("title")?.trim() || card.title || attr("aria-label"), card.image);
        }
    }
    if (detail && meta.get("og:image")) add(meta.get("og:url") || page, meta.get("og:title"), meta.get("og:image"),
        meta.get("product:price:amount"), meta.get("product:price:currency"));
    return [...leads.values()];
}

function gate(value: string) {
    if (/captcha|risk_handler|punish|security[-_]verify|验证中心|安全验证|访问验证|verify you are human/i.test(value)) return "verification_required";
    if (/\blogin\b|sign[ -]?in|请登录|登录页面/i.test(value)) return "login_required";
}

async function readPublic(page: string, market: Market, signal: AbortSignal, allowRedirect: boolean) {
    const failure = (status: string, http?: number) => ({ status, http, html: undefined });
    try {
        for (let hop = 0; hop <= 2; hop++) {
            const response = await fetch(page, { redirect: allowRedirect ? "manual" : "error", signal,
                headers: { "user-agent": "REFLEX-Catalog/1.0" } });
            const http = response.status;
            if (http >= 300 && http < 400) {
                await response.body?.cancel();
                const location = response.headers.get("location");
                if (!allowRedirect || !location) return failure("unavailable", http);
                const next = URL.parse(location, page);
                if (!next) return failure("redirect_rejected", http);
                const blocked = gate(next.hostname + next.pathname);
                if (blocked) return failure(blocked, http);
                const target = searchMarket(next.href);
                if (target !== market && !(market === "tmall" && target === "taobao")) return failure("redirect_rejected", http);
                if (next.href === page || hop === 2) return failure("redirect_loop", http);
                page = next.href;
                continue;
            }
            if (!response.ok) {
                await response.body?.cancel();
                return failure(http === 429 ? "rate_limited" : http === 401 ? "login_required" :
                    http === 403 ? "access_denied" : "http_error", http);
            }
            const data = await readBody(response, 2_000_000);
            const charset = response.headers.get("content-type") + " " + data.subarray(0, 2048).toString();
            const html = new TextDecoder(/charset=["']?gb(2312|k|18030)/i.test(charset) ? "gb18030" : "utf-8").decode(data);
            const title = html.match(/<title[^>]*>([^<]*)/i)?.[1] ?? "";
            const blocked = gate(title);
            if (blocked) return failure(blocked, http);
            if (page.startsWith("https://world.taobao.com/item/") && !html.includes('"appData"') && /<script\b/i.test(html)) {
                return failure(gate(html.slice(0, 4096)) ?? "browser_required", http);
            }
            return { status: "ok", http, html, page };
        }
    } catch (error) {
        return failure(signal.aborted ? "timeout" : error instanceof Error && error.message === "too_large" ? "too_large" : "unavailable");
    }
    return failure("redirect_loop");
}

// One request-scoped lookup, even when staff select Taobao and Tmall together.
// No public requests start until the caller has checked the opt-in and API route.
export function publicCollector(query: string, lookupWorld = worldListings) {
    const detail = identify(query);
    let world: ReturnType<typeof worldListings> | undefined;
    return async (market: Market) => {
        const page = detail?.market === market ? detail.link : searchPage(market, query);
        const signal = AbortSignal.timeout(10_000);
        if (page.startsWith("https://world.taobao.com/product/")) {
            world ??= lookupWorld(page, url => readPublic(url, market, signal, false));
            const result = await world;
            const leads = result.leads.filter(row => row.market === market);
            return { market, status: leads.length ? "ok" : result.status, http: leads.length ? 200 : result.http, leads };
        }
        const result = await readPublic(page, market, signal, !detail);
        const { http, html } = result;
        if (html === undefined) return { market, status: result.status, http, leads: [] as Lead[] };
        let leads = extract(html, result.page, market);
        // Wholesale directories can return unrelated promotions even for a
        // nonexistent query. Apply the same title matching as saved search.
        if (!detail && (market === "alibaba" || market === "aliexpress") && leads.length) {
            const words = queryWords(query);
            leads = leads.filter(lead => {
                const tokens = terms(lead.title);
                return words.length && words.every(word => tokens.includes(word));
            });
            if (!leads.length) return { market, status: "no_public_results", http, leads };
        }
        if (leads.length) return { market, status: "ok", http, leads };
        const visible = html.replace(/<script\b[^>]*>[\s\S]*?<\/script>|<style\b[^>]*>[\s\S]*?<\/style>|<[^>]+>/gi, " ")
            .replace(/[\s\u200b-\u200d]+/g, " ").trim();
        const status = gate(visible.slice(0, 160)) ?? (/<script\b/i.test(html) && visible.length < 250
            ? "browser_required" : "no_public_results");
        return { market, status, http, leads };
    };
}

export function collect(market: Market, query: string) {
    return publicCollector(query)(market);
}
