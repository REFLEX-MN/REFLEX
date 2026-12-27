import { randomUUID } from "node:crypto";
import { expect, it, vi } from "vitest";
import sharp from "sharp";
import { marketLink, markets } from "../src/lib/markets/links";

const local = process.env.GCLOUD_PROJECT === "demo-reflex-markets"
    && /^127\.0\.0\.1:\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST ?? "");
vi.mock("../src/lib/auth", async original => ({
    ...await original<typeof import("../src/lib/auth")>(),
    authenticateOptional: (req: { headers: { authorization: string } }) => {
        const role = req.headers.authorization;
        return { uid: role, role, phone: "+97699112233", claims: {} };
    },
}));
vi.mock("../src/lib/search", () => ({ upsertAlgoliaProduct: vi.fn() }));

it.runIf(local)("imports all eight markets without OneBound, searches, publishes and reconciles against seller snapshots", async () => {
    vi.stubEnv("DIRECT_CATALOG_ENABLED", "true");
    vi.stubEnv("APP_CHECK_ENFORCED", "false");
    vi.stubEnv("MARKET_PUBLIC_SEARCH", "false");
    vi.stubEnv("MARKET_API_SOURCES", "");
    vi.stubEnv("TAOBAO_GLOBAL_ENABLED", "false");
    const { db, storage } = await import("../src/firebase");
    const { buildApp } = await import("../src/app");
    const { syncMarketCatalog } = await import("../src/routes");
    const { pullFeeds } = await import("../src/lib/markets/feeds");
    const app = await buildApp({ skipBootstrapping: true });
    const save = vi.fn();
    vi.spyOn(storage, "bucket").mockReturnValue(Object.assign(storage.bucket(), { file: () => ({ save }) }));
    const photo = await sharp({ create: { width: 32, height: 32, channels: 3, background: "green" } }).jpeg().toBuffer();
    const id = String(Date.now());
    const now = Date.now() - 5000;
    const offers = markets.map(market => ({
        link: marketLink(market, id), images: ["https://img.alicdn.com/market.jpg"],
        title: "黑色连帽卫衣", seller: "seller-" + market, minimum: 1,
        observedAt: now, sold: 10, rating: 4.8, currency: market === "alibaba" ? "USD" : "CNY",
        variants: [{ skuId: "stock-id", label: "黑色 / M", priceMinor: 1200, stock: 7 }],
    }));
    const first = offers[0];
    const feed = { ...first, observedAt: now + 1, sold: 14, variants: [{ ...first.variants[0], priceMinor: 1300, stock: 3 }] };
    let cny = 500;
    const request = vi.fn(async (url: string) => {
        const target = new URL(url);
        if (target.hostname === "api.jd.com") {
            return Response.json({ jd_union_open_goods_query_responce: { queryResult: JSON.stringify({
                code: 200, data: [{ skuId: id, skuName: "Hoodie", priceInfo: { price: 1 } }],
            }) } });
        }
        if (url === "https://api.taobao.global/rest/traffic/item/search") {
            return Response.json({ code: "0", data: { data: [
                { item_id: id, mi_id: "private-id", title: "hoodie", inventory: "500", price: "2.00" },
            ] } });
        }
        if (target.hostname === "img.alicdn.com") return new Response(new Uint8Array(photo));
        if (target.hostname === "seller.example.org") return Response.json({ offers: [feed] });
        if (target.pathname.endsWith("/rates")) return Response.json([{ currency: "CNY", midRate: 498, sellRate: cny }, { currency: "USD", midRate: 3495, sellRate: 3500 }]);
        throw Error("Unexpected outbound call");
    });
    vi.stubGlobal("fetch", request);
    const post = (path: string, payload: object, role = "staff", key = randomUUID()) =>
        app.inject({ method: "POST", url: "/v1/admin/markets/" + path, headers: { authorization: role, "idempotency-key": key }, payload });
    const ok = async (promise: ReturnType<typeof post>) => {
        const response = await promise;
        expect(response.statusCode, response.body).toBe(200);
        return response.json();
    };
    try {
        const key = randomUUID();
        vi.stubEnv("TAOBAO_GLOBAL_ENABLED", "true");
        vi.stubEnv("TAOBAO_GLOBAL_JSON", JSON.stringify({ appKey: "unit", appSecret: "secret", accessToken: "token" }));
        const query = { q: "hoodie", live: true, markets: ["taobao", "jd"] };
        expect((await post("search", query, "customer")).statusCode).toBe(403);
        expect((await ok(post("search", { ...query, live: false }))).publicSearch).toEqual([]);
        expect(request).not.toHaveBeenCalled();
        const live = await ok(post("search", query));
        expect(live.results).toEqual([]);
        expect(live.publicSearch).toEqual([{ market: "taobao", status: "ok",
            leads: [{ market: "taobao", link: first.link, title: "hoodie" }] }]);
        expect(request).toHaveBeenCalledTimes(1);
        vi.stubEnv("MARKET_PUBLIC_SEARCH", "true");
        vi.stubEnv("MARKET_PUBLIC_SOURCES", "alibaba, aliexpress");
        vi.stubEnv("MARKET_API_SOURCES", "jd,taobao");
        vi.stubEnv("TAOBAO_AFFILIATE_JSON", "{}");
        vi.stubEnv("JD_UNION_JSON", JSON.stringify({ appKey: "unit", appSecret: "secret" }));
        const mixed = await ok(post("search", query, "admin"));
        expect(mixed.publicSearch).toEqual([
            { market: "taobao", status: "configuration_required", leads: [] },
            { market: "jd", status: "ok", leads: [{ market: "jd", link: marketLink("jd", id), title: "Hoodie" }] },
        ]);
        expect(mixed.results).toEqual([]);
        expect((await ok(post("search", { ...query, q: first.link }, "admin"))).publicSearch).toEqual([]);
        expect(request).toHaveBeenCalledTimes(2);
        vi.stubEnv("MARKET_API_SOURCES", "");
        vi.stubEnv("TAOBAO_GLOBAL_ENABLED", "false");
        expect((await ok(post("search", query))).publicSearch).toEqual([]);
        expect(request).toHaveBeenCalledTimes(2);
        vi.stubEnv("MARKET_PUBLIC_SEARCH", "false");
        expect((await post("feed", { offers }, "staff")).statusCode).toBe(403);
        expect((await post("search", {}, "customer")).statusCode).toBe(403);
        expect((await post("detail", { link: first.link }, "customer")).statusCode).toBe(403);
        const links = offers.map(({ link, title }) => ({ link, title }));
        const captures = { leads: [...links, links[0]] };
        expect((await post("leads", captures, "customer")).statusCode).toBe(403);
        expect((await post("leads", { leads: [{ ...links[0], stock: 20 }] })).statusCode).toBe(400);
        expect(await ok(post("leads", captures))).toEqual({ updated: 8, skipped: 1 });
        expect(await ok(post("leads", captures))).toEqual({ updated: 0, skipped: 9 });
        vi.stubEnv("MARKET_PUBLIC_SEARCH", "true");
        vi.stubEnv("MARKET_PUBLIC_SOURCES", "taobao,tmall,alibaba,aliexpress");
        const world = vi.fn(async (url: string) => {
            if (url.startsWith("https://world.taobao.com/")) return new Response("<title>安全验证</title>");
            if (url.startsWith("https://www.alibaba.com/")) return new Response("", { status: 503 });
            if (url.startsWith("https://www.aliexpress.com/")) {
                return new Response('<a href="https://www.aliexpress.com/item/123.html">Black hoodie</a>');
            }
            throw Error("Unexpected source");
        });
        vi.stubGlobal("fetch", world);
        const degraded = await ok(post("search", { q: "hoodie", live: true }, "admin"));
        expect(degraded.publicSearch.map((s: { status: string }) => s.status)).toEqual([
            "verification_required", "verification_required", "http_error", "ok",
        ]);
        expect(degraded.savedLeads).toHaveLength(8);
        expect(degraded.results).toHaveLength(0);
        const paused = await ok(post("search", { q: "hoodie", markets: ["tmall"], live: true }, "admin"));
        expect(paused.savedLeads).toHaveLength(1);
        expect(paused.publicSearch[0].status).toBe("verification_required");
        expect(world).toHaveBeenCalledTimes(3);
        vi.stubGlobal("fetch", request);
        vi.stubEnv("MARKET_PUBLIC_SEARCH", "false");
        const offline = await ok(post("search", { q: "black hoodie" }));
        expect(offline.savedLeads).toHaveLength(8);
        expect(offline.results).toHaveLength(0);
        expect(offline.savedLeads[0]).not.toHaveProperty("actorUid");
        expect((await ok(post("search", { q: "хар малгайтай цамц", markets: ["jd"] }))).savedLeads).toHaveLength(1);
        expect((await post("import", { link: first.link, cargoMnt: 0, markupMnt: 0, preorder: { etaMinDays: 1, etaMaxDays: 2 } })).statusCode).toBe(404);
        expect(await ok(post("feed", { offers }, "admin", key))).toEqual({ updated: 8, skipped: 0 });
        expect(await ok(post("feed", { offers }, "admin", key))).toEqual({ updated: 8, skipped: 0 });
        expect(await ok(post("feed", { offers }, "admin"))).toEqual({ updated: 0, skipped: 8 });
        expect(await ok(post("leads", captures))).toEqual({ updated: 0, skipped: 9 });
        expect((await db.collection("marketLeads").get()).empty).toBe(true);
        expect(await ok(post("index-images", {}, "admin"))).toEqual({ attempted: 8, indexed: 8 });
        const matches = await ok(post("search", { image: photo.toString("base64") }));
        expect(matches.results).toHaveLength(8);
        expect(matches.results[0].similarity).toBe(100);
        expect(matches.results[0].category).toBe("tops");
        const subset = await ok(post("search", { image: photo.toString("base64"), markets: markets.slice(1) }, "admin"));
        expect(subset.results.map((r: { market: string }) => r.market).sort()).toEqual(markets.slice(1).sort());
        expect(subset.savedLeads).toEqual([]);
        for (const q of ["black hoodie", "хар малгайтай цамц", "黑色连帽卫衣"]) {
            const result = await ok(post("search", { q, live: true }));
            expect(result.results).toHaveLength(8);
            expect(result.publicSearch).toEqual([]);
        }
        expect((await post("search", { sort: "price" })).statusCode).toBe(400);
        expect((await ok(post("search", { currency: "USD", sort: "price" }))).results).toHaveLength(1);
        const draftFor = (link: string) => post("import", { link, cargoMnt: 1000, markupMnt: 3000, preorder: { etaMinDays: 5, etaMaxDays: 9 } });
        const drafts: { id: string }[] = [];
        for (const row of offers) {
            const draft = await ok(draftFor(row.link));
            expect(draft).toMatchObject({ status: "draft", name: "хар малгайтай цамц · хар", stock: { M: 7 },
                price: row.currency === "USD" ? 46000 : 10000 });
            drafts.push(draft);
        }
        expect((await draftFor(first.link)).statusCode).toBe(409);
        const draft = drafts[0];
        const localProduct = db.collection("products").doc("local-product");
        await localProduct.set({ status: "draft" });
        const deletion = await app.inject({ method: "POST", url: "/v1/admin/maintenance/delete-duplicate-products",
            headers: { authorization: "admin", "idempotency-key": randomUUID() },
            payload: { productIds: [localProduct.id, draft.id], deleteStorageObjects: true } });
        expect(deletion.statusCode).toBe(409);
        expect((await localProduct.get()).exists).toBe(true);
        const publicProduct = () => app.inject({ method: "GET", url: "/v1/catalog/products/" + draft.id });
        expect((await publicProduct()).statusCode).toBe(404);
        const publish = await app.inject({ method: "PUT", url: "/v1/admin/products/" + draft.id,
            headers: { authorization: "staff", "idempotency-key": randomUUID() }, payload: { ...draft, status: "active" } });
        expect(publish.statusCode, publish.body).toBe(200);
        const visible = await publicProduct();
        expect(visible.statusCode).toBe(200);
        expect(visible.body).not.toMatch(/seller-|stock-id|alicdn|taobao|goodsId|currency|markupMnt/);
        const config = JSON.stringify([{ market: "taobao", seller: first.seller, url: "https://seller.example.org/feed" }]);
        expect(await pullFeeds(config)).toMatchObject([{ ok: true, updated: 1 }]);
        await syncMarketCatalog("taobao_" + id);
        expect((await publicProduct()).json()).toMatchObject({ price: 10500, stock: { M: 3 } });
        expect((await ok(post("search", { q: "hoodie", sort: "trend" }))).results[0]).toMatchObject({
            market: "taobao", changeMinor: 100, salesChange: 4,
        });
        // The thirteenth staff search must stop before contacting any provider.
        const calls = request.mock.calls.length;
        expect((await post("search", query)).statusCode).toBe(429);
        expect(request).toHaveBeenCalledTimes(calls);
        const detail = await ok(post("detail", { link: first.link }));
        expect(detail.history).toHaveLength(2);
        expect(detail.actorUid).toBeUndefined();
        const product = db.collection("products").doc(draft.id);
        expect((await product.get()).get("preorderInventory.syncedAt")).toBe(feed.observedAt);
        const { resetExchangeRatesCache } = await import("../src/lib/market-insights");
        const pickup = () => app.inject({ method: "POST", url: "/v1/orders/pickup",
            headers: { authorization: "customer", "idempotency-key": randomUUID() },
            payload: { items: [{ productId: draft.id, size: "M", quantity: 1 }] } });
        const transition = (orderId: string, status: string) => app.inject({ method: "PATCH",
            url: "/v1/admin/orders/" + orderId + "/status",
            headers: { authorization: "admin", "idempotency-key": randomUUID() }, payload: { status } });
        const order = await ok(pickup());
        expect((await product.get()).get("stock.M")).toBe(2);
        await ok(transition(order.id, "cancelled"));
        expect((await product.get()).get("stock.M")).toBe(3);
        const unit = { ...feed, variants: [{ ...feed.variants[0], stock: 1 }], observedAt: now + 2 };
        await ok(post("feed", { offers: [unit] }, "admin"));
        await syncMarketCatalog();
        const held = await ok(pickup());
        expect((await product.get()).get("preorderInventory.reserved.M")).toBe(1);
        await ok(transition(held.id, "processing"));
        expect((await product.get()).get("preorderInventory.reserved.M")).toBe(0);
        cny = 510;
        resetExchangeRatesCache();
        await syncMarketCatalog();
        expect((await product.get()).get("price")).toBe(10630);
        expect((await product.get()).get("stock.M")).toBe(0);
        const alert = db.collection("stockAlerts").doc("restock");
        await alert.set({ productId: draft.id, size: "M", userId: "customer", status: "active" });
        await ok(post("feed", { offers: [{ ...feed, observedAt: now + 3 }] }, "admin"));
        await syncMarketCatalog();
        expect((await product.get()).get("stock.M")).toBe(3);
        expect((await alert.get()).get("status")).toBe("triggered");
        await ok(post("feed", { offers: [{ ...feed, observedAt: now + 4, minimum: 5 }] }, "admin"));
        expect((await pickup()).statusCode).toBe(409);
        cny = 0;
        resetExchangeRatesCache();
        await syncMarketCatalog();
        expect((await product.get()).get("stock.M")).toBe(0);
        cny = 510;
        resetExchangeRatesCache();
        await syncMarketCatalog();
        expect((await product.get()).get("preorderInventory.syncedAt")).toBe(now + 4);
        expect((await product.get()).get("stock.M")).toBe(0);
        // A withdrawal can land between checkout and cancellation, before
        // the async refresh. Releasing the final hold must not advertise stock.
        await ok(post("feed", { offers: [{ ...unit, observedAt: now + 5 }] }, "admin"));
        await syncMarketCatalog();
        const last = await ok(pickup());
        await alert.update({ status: "active" });
        await ok(post("feed", { offers: [{ ...unit, observedAt: now + 6,
            variants: [{ ...unit.variants[0], stock: 0 }] }] }, "admin"));
        await ok(transition(last.id, "cancelled"));
        expect((await product.get()).get("preorderInventory.reserved.M")).toBe(0);
        expect((await product.get()).get("stock.M")).toBe(0);
        expect((await alert.get()).get("status")).toBe("active");
        const stale = { ...first, link: marketLink("jd", "88888"), observedAt: now - 3600_000 };
        await ok(post("feed", { offers: [stale] }, "admin"));
        expect((await draftFor(stale.link)).statusCode).toBe(409);
        expect((await db.collection("supplierPurchases").get()).empty).toBe(true);
        expect(request.mock.calls.some(([url]) => String(url).includes("onebound"))).toBe(false);
    } finally {
        await app.close();
        vi.restoreAllMocks();
        vi.unstubAllGlobals();
        vi.unstubAllEnvs();
    }
}, 60_000);
