import { randomUUID } from "node:crypto";
import { afterEach, expect, it, vi } from "vitest";
import sharp from "sharp";

// Never point the integration test at a real project. Only Firestore is real
// here. Replace every external service, including object storage, locally.
const local = process.env.GCLOUD_PROJECT === "demo-reflex-pdd"
    && /^127\.0\.0\.1:\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST ?? "");
vi.mock("../src/lib/auth", async (original) => ({
    ...await original<typeof import("../src/lib/auth")>(),
    authenticateOptional: (request: { headers: { authorization: string } }) => {
        const [role, uid = role] = (request.headers.authorization ?? "").split(":");
        return { uid, role, phone: "+97699112233", claims: {} };
    },
}));
vi.mock("../src/lib/search", () => ({ upsertAlgoliaProduct: vi.fn() }));
vi.mock("google-auth-library", async (original) => {
    const library = await original<typeof import("google-auth-library")>();
    return { ...library, GoogleAuth: class extends library.GoogleAuth {
        request = vi.fn().mockResolvedValue({
            data: { data: { translations: ["Цамц", "Хар", "Цагаан"].map((translatedText) => ({ translatedText })) } },
        });
    } };
});
afterEach(() => {
    vi.restoreAllMocks();
    vi.unstubAllEnvs();
    vi.unstubAllGlobals();
});

const specId = "594b40c111b019af610a0078e4316373";
const warehouse = { fullName: "Test", address: "Warehouse 1", mobile: "13000000000", provinceText: "P",
    cityText: "C", areaText: "A", postCode: "000000", districtCode: "310107" };
const supplierOrderId = "2257164624870311973";

it.runIf(local).each(["1688", "pinduoduo", "taobao", "alibaba"])("%s imports, syncs, verifies QPay and waits for UB before dispatch", async (supplier) => {
    const wholesale = supplier === "1688";
    const directCatalog = supplier === "taobao" || supplier === "alibaba";
    vi.stubEnv("DIRECT_SELLERS_ENABLED", "true");
    vi.stubEnv("DIRECT_PREPAY_ENABLED", "true");
    vi.stubEnv("PINDUODUO_CHECKS_ENABLED", "true");
    vi.stubEnv("PINDUODUO_ENABLED", "true");
    vi.stubEnv("ALIBABA_1688_ENABLED", "true");
    vi.stubEnv("DAJI_ORDERS_ENABLED", "true");
    vi.stubEnv("DAJI_AUTOPAY_ENABLED", "true");
    vi.stubEnv("DAJI_APP_KEY", "test");
    vi.stubEnv("DAJI_APP_SECRET", "secret");
    vi.stubEnv("SUPPLIER_WAREHOUSE_JSON", JSON.stringify(warehouse));
    vi.stubEnv("SUPPLIER_LINE_LIMIT_FEN", "4000");
    vi.stubEnv("SUPPLIER_DAILY_LIMIT_FEN", wholesale ? "8000" : "50000");
    for (const name of ["ONEBOUND_KEY", "ONEBOUND_SECRET", "QPAY_USERNAME", "QPAY_PASSWORD", "QPAY_INVOICE_CODE",
        "QPAY_WEBHOOK_SECRET", "BOXFOX_USERNAME", "BOXFOX_PASSWORD", "BOXFOX_WEBHOOK_SECRET"]) vi.stubEnv(name, "test");
    vi.stubEnv("BOXFOX_ENABLED", "true");
    vi.stubEnv("APP_CHECK_ENFORCED", "false");
    const { db, storage } = await import("../src/firebase");
    const save = vi.fn();
    vi.spyOn(storage, "bucket").mockReturnValue(Object.assign(storage.bucket(), {
        file: () => ({ save }),
    }));
    const { buildApp } = await import("../src/app");
    const { retryFailedBoxfoxDeliveries, syncSupplierCatalog } = await import("../src/routes");
    const app = await buildApp({ skipBootstrapping: true });
    const goodsId = String(Date.now());
    const jpeg = await sharp({ create: { width: 32, height: 32, channels: 3, background: "red" } }).jpeg().toBuffer();
    let quantity = 2;
    let price = "35.00";
    const sellerUid = "seller_" + supplier;
    const seller = db.collection("supplierAccounts").doc(sellerUid);
    const terms = db.collection("supplierContracts").doc(supplier + "_" + goodsId);
    const variants = () => [
        { skuId: "111", label: "黑色 / M", priceFen: Math.round(Number(price) * 100), stock: quantity },
        { skuId: "222", label: "白色 / M", priceFen: 3500, stock: 7 },
    ];
    if (!wholesale) {
        await seller.create({ active: true, prepaidFen: 5000 });
        await terms.create({ sellerUid, revision: "v1", active: true, expiresAtMs: Date.now() + 3600000,
            title: "衬衫", images: ["https://img.alicdn.com/shirt.jpg"], variants: variants() });
    }
    const deliveries: unknown[] = [];
    const purchases: string[] = [];
    let quoteFen = 3500;
    let totalAmount = 35;
    let supplierStatus = "waitbuyerpay";
    let timeout = false;
    vi.stubGlobal("fetch", async (url: URL | string, init: RequestInit) => {
        const path = new URL(url).pathname;
        if (new URL(url).hostname === "openapi.dajisaas.com") {
            purchases.push(path);
            const cargo = { offerId: Number(goodsId), skuId: 111, specId };
            const body = JSON.parse(String(init.body));
            expect(body).toMatchObject({ appKey: "test", sign: expect.stringMatching(/^[A-F0-9]{32}$/) });
            expect(String(init.body)).not.toMatch(/secret|99112233|Сүхбаатар/);
            if (path.endsWith("/preview")) {
                expect(body).toMatchObject({ addressParam: warehouse,
                    cargoParamList: [{ offerId: Number(goodsId), specId, quantity: 1 }] });
                return Response.json({ code: 200, data: { success: true,
                    orderPreviewResuslt: [{ status: true, sumPayment: quoteFen, cargoList: [cargo] }] } });
            }
            if (path.endsWith("/createCrossOrder")) {
                expect(body.thirdOrderId).toMatch(/^[a-f0-9]{32}$/);
                return Response.json({ code: 200, data: { success: true, orderId: supplierOrderId } });
            }
            if (path.endsWith("/buyerView")) return Response.json({ code: 200, data: {
                baseInfo: { status: supplierStatus, idOfStr: supplierOrderId, totalAmount, payTime: null },
                nativeLogistics: warehouse, productItems: [{ productID: Number(goodsId), skuID: 111, specId, quantity: 1 }],
            } });
            if (path.endsWith("/preparePay")) {
                expect(body).toMatchObject({ orderId: supplierOrderId, payChannel: "alipay" });
                if (timeout) throw new Error("lost response");
                return Response.json({ code: 200, data: { success: true, result: { payChannel: "alipay", paySuccess: true } } });
            }
        }
        if (path.includes("/" + supplier + "/item_get")) return Response.json({
            error_code: "0000", item: { num_iid: goodsId, title: "衬衫", pic_url: wholesale ? "//cbu01.alicdn.com/shirt.jpg" : "//img.pddpic.com/shirt.jpg",
                priceRange: [[1, price]],
                skus: { sku: [
                    { sku_id: "111", ...(wholesale ? { spec_id: specId } : {}), properties_name: "0:0:颜色:黑色;1:1:尺码:M", price, quantity },
                    { sku_id: "222", ...(wholesale ? { spec_id: "f".repeat(32) } : {}), properties_name: "0:1:颜色:白色;1:1:尺码:M", price, quantity: 7 },
                ] } },
        });
        if (path.endsWith("/shirt.jpg")) return new Response(new Uint8Array(jpeg));
        if (path.endsWith("/rates")) return Response.json([{ currency: "CNY", midRate: 498, sellRate: 500 }]);
        if (path.endsWith("/token")) return Response.json({ token: "test", access_token: "test", expires_in: 3600 });
        if (path.endsWith("/invoice")) return Response.json({ invoice_id: goodsId, qr_text: "test",
            urls: [{ name: "Khan bank", link: "khanbank://test" }] });
        if (path.endsWith("/payment/check")) return Response.json({ count: 1, paid_amount: 45900, rows: [{ payment_status: "PAID" }] });
        if (path.endsWith("/order_create")) {
            deliveries.push(JSON.parse(String(init.body)));
            return Response.json({ sid: "courier" });
        }
        throw new Error("Unexpected provider request");
    });
    const admin = () => ({ authorization: "staff", "idempotency-key": randomUUID() });
    const customer = () => ({ authorization: "customer:" + supplier, "idempotency-key": randomUUID() });
    const payload = { link: wholesale ? `https://detail.1688.com/offer/${goodsId}.html` : supplier === "taobao"
        ? "https://item.taobao.com/item.htm?id=" + goodsId : supplier === "alibaba"
        ? "https://www.alibaba.com/product-detail/shirt_" + goodsId + ".html" : goodsId, cargoMnt: 5000, markupMnt: 17400, preorder: { etaMinDays: 7, etaMaxDays: 14 } };
    const url = "/v1/admin/pinduoduo/import";
    try {
        expect((await app.inject({ method: "POST", url, headers: customer(), payload })).statusCode).toBe(403);
        const headers = admin();
        const imported = await app.inject({ method: "POST", url, headers, payload });
        expect(imported.statusCode, imported.body).toBe(200);
        const draft = imported.json();
        expect(draft).toMatchObject({ name: "Цамц · Хар", status: "draft", price: 39900, stock: { M: 2 }, isSupplierManaged: true });
        expect((await app.inject({ method: "POST", url, headers, payload })).json().id).toBe(draft.id);
        expect(save).toHaveBeenCalledTimes(2);
        const adminList = await app.inject({ method: "GET", url: "/v1/admin/products", headers: admin() });
        const siblingId = (await db.collection("pinduoduoSources").where("goodsId", "==", goodsId).get())
            .docs.find((source) => source.id !== draft.id)?.id;
        const sibling = adminList.json().find((entry: { id: string }) => entry.id === siblingId);
        expect(sibling).toMatchObject({ stock: { M: 7 }, colors: ["Цагаан"], isSupplierManaged: true });
        expect(sibling.images[0].url).not.toBe(draft.images[0].url);
        const catalog = () => app.inject({ method: "GET", url: "/v1/catalog/products/" + draft.id });
        expect((await catalog()).statusCode).toBe(404);
        const publish = await app.inject({ method: "PUT", url: "/v1/admin/products/" + draft.id,
            headers: admin(), payload: { ...draft, status: "active" } });
        expect(publish.statusCode, publish.body).toBe(200);
        const visible = await catalog();
        expect(visible.json()).toMatchObject({ preorder: payload.preorder, price: 39900 });
        expect(visible.body).not.toMatch(/yangkeduo|pddpic|pinduoduo|goodsId|markupMnt|isSupplierManaged|alicdn|detail\.1688|specId|supplierOrderId/i);
        await db.collection("deliveryMetadata").doc("boxfox").set({
            duuregList: [{ id: 1, name: "Сүхбаатар" }], horooList: [{ id: 2, duuregId: 1, name: "2" }],
        });
        const cart = { deliveryOption: "delivery", items: [{ productId: draft.id, size: "M", quantity: 1 }],
            deliveryAddress: { id: "a", district: "Сүхбаатар", districtId: 1, khoroo: "2", horooId: 2, building: "15", apartment: "3" } };
        const payLater = await app.inject({ method: "POST", url: "/v1/orders/pickup", headers: customer(),
            payload: { items: cart.items } });
        expect(payLater.json()).toMatchObject({ code: "prepayment_required" });
        const checkout = await app.inject({ method: "POST", url: "/v1/orders/checkout/qpay", headers: customer(), payload: cart });
        expect(checkout.statusCode, checkout.body).toBe(200);
        const order = checkout.json();
        expect(order).toMatchObject({ total: 45900, paymentSession: { deepLinks: [{ link: "khanbank://test" }] } });
        price = "36.00";
        quantity = 3;
        if (directCatalog) await terms.update({ variants: variants() });
        const synced = await app.inject({ method: "POST", url: "/v1/admin/pinduoduo/" + draft.id + "/sync", headers: admin() });
        expect(synced.json()).toMatchObject({ stock: { M: 2 }, price: 40400 });
        const lines = () => app.inject({ method: "GET", url: "/v1/admin/orders/" + order.id + "/pinduoduo", headers: admin() });
        expect((await lines()).statusCode).toBe(409);
        const { purchaseRef, processPurchase, syncPurchases } = await import("../src/lib/purchasing");
        const job = purchaseRef(order.id, 0);
        expect((await job.get()).exists).toBe(false);
        const webhook = () => app.inject({ method: "POST", url: "/v1/webhooks/qpay", headers: { "x-webhook-secret": "test" },
            payload: { orderId: order.id, invoice_id: goodsId } });
        const paid = await webhook();
        expect(paid.statusCode, paid.body).toBe(200);
        expect((await job.get()).exists).toBe(true);
        if (wholesale) {
            expect((await job.get()).get("budgetFen")).toBe(3500);
            await Promise.all([processPurchase(job.id), processPurchase(job.id)]);
            expect((await job.get()).data()).toMatchObject({ state: "paid", supplierOrderId });
            expect((await webhook()).statusCode).toBe(200);
            await processPurchase(job.id);
            expect(purchases).toEqual(["/alibaba/createOrder/preview", "/alibaba/trade/createCrossOrder",
                "/alibaba/trade/get/buyerView", "/alibaba/trade/pay/protocolPay/preparePay"]);
            expect((await lines()).json()).toMatchObject([{ link: payload.link, purchaseStatus: "paid", supplierOrderId }]);
            const replay = async (expectedState = "review", status = "confirmed") => {
                const orderId = randomUUID();
                const ref = purchaseRef(orderId, 0);
                const { goodsId, specId, skuId, quantity, budgetFen, supplier, label } = (await job.get()).data()!;
                const orders = db.collection("orders");
                await orders.doc(orderId).create({ ...(await orders.doc(order.id).get()).data(), status, id: orderId });
                await ref.create({ orderId, goodsId, specId, skuId, quantity, budgetFen, supplier, label, createdAt: new Date(),
                    autoPay: true, state: "queued" });
                purchases.length = 0;
                await processPurchase(ref.id);
                await processPurchase(ref.id);
                expect((await ref.get()).get("state")).toBe(expectedState);
                return purchases.length;
            };
            expect(await replay("review", "cancelled")).toBe(0);
            quoteFen = 3600;
            expect(await replay()).toBe(1);
            quoteFen = 3500;
            totalAmount = 36;
            expect(await replay()).toBe(3);
            expect(await replay()).toBe(1); // Daily cap also counts an order awaiting review.
            vi.stubEnv("SUPPLIER_DAILY_LIMIT_FEN", "15000");
            totalAmount = 35;
            timeout = true;
            expect(await replay()).toBe(4);
            vi.stubEnv("DAJI_AUTOPAY_ENABLED", "false");
            expect(await replay("awaiting_payment")).toBe(2);
            supplierStatus = "waitbuyerreceive";
            purchases.length = 0;
            await job.update({ checkAfter: 0 });
            await syncPurchases();
            await syncPurchases();
            expect(purchases).toEqual(["/alibaba/trade/get/buyerView"]);
            expect((await lines()).json()).toMatchObject([{ purchaseStatus: "shipped" }]);
            expect((await db.collection("orders").doc(order.id).get()).get("status")).toBe("confirmed");
        } else {
            expect((await job.get()).data()).toMatchObject({ supplier, autoPay: true, budgetFen: 3500 });
            const replay = async (patch: Record<string, unknown>, state: string) => {
                const ref = db.collection("supplierPurchases").doc();
                await ref.create({ ...(await job.get()).data(), ...patch });
                await processPurchase(ref.id);
                expect((await ref.get()).get("state")).toBe(state);
                expect((await seller.get()).get("prepaidFen")).toBe(5000);
            };
            await replay({}, "review"); // Live price exceeds the original invoice.
            price = "35.00";
            await terms.update({ variants: variants() });
            await replay({ revision: "expired" }, "review");
            await replay({ autoPay: false }, "manual");
            await seller.update({ prepaidFen: 100 });
            const unfunded = db.collection("supplierPurchases").doc();
            await unfunded.create((await job.get()).data()!);
            await processPurchase(unfunded.id);
            expect((await unfunded.get()).get("state")).toBe("review");
            expect((await seller.get()).get("prepaidFen")).toBe(100);
            await seller.update({ prepaidFen: 5000 });
            await Promise.all([processPurchase(job.id), processPurchase(job.id)]);
            expect((await webhook()).statusCode).toBe(200);
            await processPurchase(job.id);
            expect((await job.get()).get("state")).toBe("paid");
            expect((await seller.get()).get("prepaidFen")).toBe(1500);
            expect((await terms.get()).get("variants")[0].stock).toBe(2);
            const inbox = (uid: string) => app.inject({ method: "GET", url: "/v1/seller/orders",
                headers: { authorization: "customer:" + uid } });
            expect((await inbox(supplier)).statusCode).toBe(403);
            const orders = await inbox(sellerUid);
            expect(orders.json()).toMatchObject([{ id: job.id, quoteFen: 3500, warehouse, skuId: "111" }]);
            expect(orders.body).not.toMatch(/99112233|Сүхбаатар|orderId|userId/);
            const other = "another_" + supplier;
            await db.collection("supplierAccounts").doc(other).create({ active: true });
            const ship = (uid: string, tracking = "SF123") => app.inject({ method: "POST",
                url: "/v1/seller/orders/" + job.id + "/ship", headers: { authorization: "customer:" + uid },
                payload: { tracking, carrier: "SF" } });
            expect((await ship(other)).statusCode).toBe(404);
            const original = db.collection("orders").doc(order.id);
            await original.update({ refundRequest: { status: "pending" } });
            expect((await inbox(sellerUid)).json()).toEqual([]);
            expect((await ship(sellerUid)).statusCode).toBe(409);
            await original.update({ refundRequest: null });
            expect((await ship(sellerUid)).statusCode).toBe(200);
            expect((await ship(sellerUid)).statusCode).toBe(200);
            expect((await ship(sellerUid, "wrong")).statusCode).toBe(409);
            expect((await inbox(sellerUid)).json()).toEqual([]);
            expect((await lines()).json()).toMatchObject([{ purchaseStatus: "shipped", supplierOrderId: job.id }]);
        }
        expect((await lines()).json()).toMatchObject([{ skuId: "111", size: "M", label: "黑色 / M" }]);
        const change = (status: string) => app.inject({ method: "PATCH", url: "/v1/admin/orders/" + order.id + "/status",
            headers: admin(), payload: { status } });
        expect((await change("shipped")).statusCode).toBe(409);
        await retryFailedBoxfoxDeliveries();
        expect(deliveries).toHaveLength(0);
        expect((await change("processing")).statusCode).toBe(200);
        await retryFailedBoxfoxDeliveries();
        await retryFailedBoxfoxDeliveries();
        expect(deliveries).toMatchObject([{ remoteId: order.id }]);
        expect((await db.collection("products").doc(draft.id).get()).get("preorderInventory.reserved.M")).toBe(0);
        const delivered = await app.inject({ method: "POST", url: "/v1/webhooks/boxfox", headers: { "x-webhook-secret": "test" },
            payload: { remoteId: order.id, status: "delivered", sid: "courier" } });
        expect(delivered.statusCode, delivered.body).toBe(200);
        expect((await db.collection("orders").doc(order.id).get()).data()).toMatchObject({ status: "delivered", total: 45900 });
        await db.collection("products").doc(draft.id).update({ "preorderInventory.syncedAt": 0 });
        const stale = await app.inject({ method: "POST", url: "/v1/orders/checkout/qpay", headers: customer(), payload: cart });
        expect(stale.json()).toMatchObject({ code: "supplier_stock_unverified" });
        quantity = 0;
        price = "36.00";
        if (directCatalog) await terms.update({ variants: variants() });
        await syncSupplierCatalog();
        const refreshed = await db.collection("products").doc(draft.id).get();
        expect(refreshed.get("stock.M")).toBe(0);
        expect(refreshed.get("preorderInventory.syncedAt")).toBeGreaterThan(0);
        const archive = await app.inject({ method: "PUT", url: "/v1/admin/products/" + draft.id,
            headers: admin(), payload: { ...draft, status: "archived", price: 40400, stock: { M: 0 } } });
        expect(archive.statusCode, archive.body).toBe(200);
        const { scheduledSourceIds } = await import("../src/lib/supplier-catalog");
        expect(await scheduledSourceIds()).not.toContain(draft.id);
        expect(await scheduledSourceIds()).not.toContain(sibling.id);
        expect((await db.collection("pinduoduoSources").doc(draft.id).get()).get("goodsId")).toBe(goodsId);
    } finally {
        await app.close();
    }
}, 90_000);
