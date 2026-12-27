import { z } from "zod";
import { badRequest } from "../errors";

export const markets = ["taobao", "tmall", "1688", "pinduoduo", "alibaba", "jd", "douyin", "aliexpress"] as const;
export const Market = z.enum(markets);
export type Market = z.infer<typeof Market>;

export function marketLink(market: Market, id: string) {
    if (!/^[1-9]\d{0,19}$/.test(id)) badRequest("invalid_market_id", "Invalid listing ID");
    return {
        taobao: "https://item.taobao.com/item.htm?id=" + id,
        tmall: "https://detail.tmall.com/item.htm?id=" + id,
        "1688": "https://detail.1688.com/offer/" + id + ".html",
        pinduoduo: "https://mobile.yangkeduo.com/goods.html?goods_id=" + id,
        alibaba: "https://www.alibaba.com/product-detail/" + id + ".html",
        jd: "https://item.jd.com/" + id + ".html",
        douyin: "https://haohuo.jinritemai.com/views/product/item2?id=" + id,
        aliexpress: "https://www.aliexpress.com/item/" + id + ".html",
    }[market];
}

// Reconstruct requests from a known origin and an opaque decimal string. Never
// forward a submitted host, tracking query, credentials or share redirect.
export function identify(link: string) {
    const url = URL.parse(link);
    if (!url || url.protocol !== "https:" || url.port || url.username || url.password) return;
    const query = (name: string) => {
        const values = url.searchParams.getAll(name);
        return values.length === 1 ? values[0] : undefined;
    };
    let market: Market;
    let id: string | undefined;
    switch (url.hostname) {
        case "item.taobao.com":
        case "detail.tmall.com":
            market = url.hostname === "item.taobao.com" ? "taobao" : "tmall";
            if (url.pathname === "/item.htm") id = query("id");
            break;
        case "detail.1688.com":
            market = "1688";
            id = /^\/offer\/(\d{1,15})\.html$/.exec(url.pathname)?.[1];
            break;
        case "mobile.yangkeduo.com":
        case "mobile.pinduoduo.com":
        case "www.pinduoduo.com":
            market = "pinduoduo";
            id = query("goods_id");
            break;
        case "www.alibaba.com":
            market = "alibaba";
            id = /^\/product-detail\/(?:[^/]+_)?(\d+)\.html$/.exec(url.pathname)?.[1];
            break;
        case "item.jd.com":
            market = "jd";
            id = /^\/(\d+)\.html$/.exec(url.pathname)?.[1];
            break;
        case "haohuo.jinritemai.com":
            market = "douyin";
            if (url.pathname === "/views/product/item2") id = query("id");
            break;
        case "www.aliexpress.com":
        case "aliexpress.com":
            market = "aliexpress";
            id = /^\/item\/(\d+)\.html$/.exec(url.pathname)?.[1];
            break;
        default: return;
    }
    if (!id || !/^[1-9]\d{0,19}$/.test(id)) return;
    const canonical = market === "alibaba" ? url.origin + url.pathname : marketLink(market, id);
    return { market, id, link: canonical, key: market + "_" + id };
}

export function listingIdentity(link: string) {
    return identify(link) ?? badRequest("unsupported_market_link", "Use a full HTTPS marketplace product link");
}

// Alibaba can include literal search highlighting in a card's title or alt text.
export function listingTitle(value: string) {
    return value.replace(/<\/?(?:strong|em|b)>/gi, "").replace(/&amp;/gi, "&").replace(/\s+/g, " ").trim().slice(0, 300);
}

export function approvedImage(value: string) {
    const url = URL.parse(value.startsWith("//") ? "https:" + value : value);
    if (url && url.protocol === "https:" && !url.port && !url.username && !url.password
        && /(^|\.)(alicdn\.com|aliexpress-media\.com|pddpic\.com|pddimg\.com|360buyimg\.com|jdimg\.com|byteimg\.com|douyinpic\.com|jinritemai\.com)$/.test(url.hostname)) {
        return url.href;
    }
    return undefined;
}

// Both the extension and HTTP collector accept only known search surfaces.
// Login, verification, account and checkout pages never enter capture mode.
export function searchMarket(value: string): Market | undefined {
    const url = URL.parse(value);
    if (!url || url.protocol !== "https:" || url.username || url.password || url.port) return;
    const path = url.pathname;
    switch (url.hostname) {
        case "s.taobao.com": if (path === "/search") return "taobao"; break;
        case "list.tmall.com": if (path === "/search_product.htm") return "tmall"; break;
        case "s.1688.com": if (path === "/selloffer/offer_search.htm") return "1688"; break;
        case "mobile.yangkeduo.com": if (path === "/search_result.html") return "pinduoduo"; break;
        case "www.alibaba.com":
            if (/^\/trade\/search\/?$/.test(path) || /^\/wholesale\/[a-z0-9-]+\.html$/.test(path)) return "alibaba";
            break;
        case "search.jd.com": if (path === "/Search") return "jd"; break;
        case "www.douyin.com": if (path.startsWith("/search/")) return "douyin"; break;
        case "www.aliexpress.com":
            if (path === "/wholesale" || /^\/w\/wholesale-[^/]+\.html$/.test(path)) return "aliexpress";
    }
}

export function searchMatches(source: Market, result: Market) {
    return source === result || (source === "taobao" && result === "tmall");
}
