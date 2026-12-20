import { afterAll, beforeAll, beforeEach, describe, expect, it, vi } from "vitest";
import type { FastifyInstance } from "fastify";
import { FieldValue } from "firebase-admin/firestore";

// Coupons, product stats and saleEndsAt, end to end through the routes.
// Firestore is an in-memory fake with optimistic transactions (a transaction
// whose reads changed before commit re-runs), like order-guards.test.ts.

type StoredDoc = Record<string, unknown>;
type StoredEntry = { data: StoredDoc; version: number };

const docs = new Map<string, StoredEntry>();
const verifiedTokens = new Map<string, { uid: string; role?: string; phone_number?: string }>();
let timestampCounter = 0;
let invoiceCounter = 0;
const invoiceAmounts: number[] = [];
let paidAmount: number | null = null;
// Runs once, inside a transaction read of `path` after `skip` earlier such
// reads (to change a doc between two steps of a flow).
let onTransactionRead: { path: string; skip?: number; run: () => void } | null = null;
let algoliaFailures = 0;
const algoliaUpserts: Array<{ id: string; price?: number; salePrice?: number | null; saleEndsAt?: string | null }> = [];
const algoliaDeletes: string[] = [];

function clone<T>(value: T): T {
    return JSON.parse(JSON.stringify(value)) as T;
}

function normalizeValue(value: unknown): unknown {
    if (value instanceof Date) return value.toISOString();
    if (value instanceof FieldValue || value?.constructor?.name === "ServerTimestampTransform") {
        return new Date(Date.parse("2026-01-01T00:00:00.000Z") + timestampCounter++ * 1000).toISOString();
    }
    if (Array.isArray(value)) return value.map(normalizeValue);
    if (value && typeof value === "object") {
        return Object.fromEntries(Object.entries(value).map(([key, entry]) => [key, normalizeValue(entry)]));
    }
    return value;
}

function docKey(collection: string, id: string) {
    return `${collection}/${id}`;
}

function getDoc(collection: string, id: string) {
    return docs.get(docKey(collection, id))?.data;
}

function setDoc(collection: string, id: string, payload: StoredDoc, options?: { merge?: boolean }) {
    const key = docKey(collection, id);
    const existing = docs.get(key);
    const normalized = normalizeValue(payload) as StoredDoc;
    docs.set(key, {
        data: options?.merge ? { ...(existing?.data || {}), ...normalized } : normalized,
        version: (existing?.version || 0) + 1,
    });
}

function listDocs(collection: string) {
    return [...docs.entries()]
        .filter(([key]) => key.startsWith(`${collection}/`) && !key.slice(collection.length + 1).includes("/"))
        .map(([key, entry]) => ({ id: key.slice(collection.length + 1), data: clone(entry.data) }));
}

function makeSnapshot(collection: string, id: string) {
    const stored = getDoc(collection, id);
    return {
        id,
        exists: stored != null,
        data: () => (stored ? clone(stored) : undefined),
        get: (field: string) => (stored ? clone(stored)[field] : undefined),
        ref: makeDocRef(collection, id),
    };
}

function makeDocRef(collection: string, id: string) {
    return {
        collection,
        id,
        path: docKey(collection, id),
        async get() {
            return makeSnapshot(collection, id);
        },
        async set(payload: StoredDoc, options?: { merge?: boolean }) {
            setDoc(collection, id, payload, options);
        },
        async create(payload: StoredDoc) {
            if (docs.has(docKey(collection, id))) throw { code: "already-exists" };
            setDoc(collection, id, payload);
        },
        async delete() {
            docs.delete(docKey(collection, id));
        },
    };
}

type Filter = { field: string; op: string; value: unknown };

function matches(data: StoredDoc, filter: Filter) {
    const actual = data[filter.field];
    if (filter.op === "==") return actual === filter.value;
    if (filter.op === "<=") return typeof actual === "string" && typeof filter.value === "string" && actual <= filter.value;
    throw new Error(`Unsupported filter op: ${filter.op}`);
}

function makeQuery(collection: string, filters: Filter[] = [], max?: number) {
    return {
        where(field: string, op: string, value: unknown) {
            return makeQuery(collection, [...filters, { field, op, value }], max);
        },
        orderBy() {
            return makeQuery(collection, filters, max);
        },
        limit(limit: number) {
            return makeQuery(collection, filters, limit);
        },
        doc(id: string) {
            return makeDocRef(collection, id);
        },
        async add(payload: StoredDoc) {
            const id = `${collection}_${docs.size + 1}`;
            setDoc(collection, id, payload);
            return makeDocRef(collection, id);
        },
        async get() {
            const entries = listDocs(collection)
                .filter((entry) => filters.every((filter) => matches(entry.data, filter)))
                .slice(0, max)
                .map((entry) => makeSnapshot(collection, entry.id));
            return { docs: entries, empty: entries.length === 0, size: entries.length };
        },
    };
}

vi.stubGlobal("fetch", vi.fn(async (input: string | URL | Request, init?: RequestInit) => {
    const url = typeof input === "string" ? input : input instanceof URL ? input.toString() : input.url;
    const ok = (body: unknown) => ({ ok: true, status: 200, json: async () => clone(body) });
    if (url.endsWith("/auth/token")) return ok({ access_token: "token", expires_in: 3600 });
    if (url.endsWith("/invoice")) {
        invoiceAmounts.push((JSON.parse(String(init?.body)) as { amount: number }).amount);
        invoiceCounter += 1;
        return ok({ invoice_id: `invoice_${invoiceCounter}`, qr_text: "qr", qr_image: null, urls: [] });
    }
    if (url.endsWith("/payment/check")) {
        return ok(paidAmount == null
            ? { count: 0, rows: [], paid_amount: null }
            : { count: 1, rows: [{ payment_status: "PAID" }], paid_amount: paidAmount });
    }
    if (url.includes("/invoice/")) return ok({});
    throw new Error(`Unexpected fetch call: ${url}`);
}));

vi.mock("../src/firebase", () => ({
    auth: {
        verifyIdToken: vi.fn(async (token: string) => {
            const decoded = verifiedTokens.get(token);
            if (!decoded) throw Object.assign(new Error("invalid token"), { code: "auth/invalid-id-token" });
            return decoded;
        }),
    },
    appCheck: { verifyToken: vi.fn() },
    storage: { bucket: vi.fn(() => ({ name: "test-bucket" })) },
    messaging: { sendEachForMulticast: vi.fn(async () => ({ successCount: 0, failureCount: 0, responses: [] })) },
    db: {
        settings: vi.fn(),
        collection: (name: string) => makeQuery(name),
        async getAll(...refs: Array<ReturnType<typeof makeDocRef>>) {
            return Promise.all(refs.map((ref) => ref.get()));
        },
        batch() {
            const writes: Array<() => void> = [];
            return {
                set(ref: ReturnType<typeof makeDocRef>, payload: StoredDoc, options?: { merge?: boolean }) {
                    writes.push(() => setDoc(ref.collection, ref.id, payload, options));
                },
                delete(ref: ReturnType<typeof makeDocRef>) {
                    writes.push(() => docs.delete(ref.path));
                },
                async commit() {
                    writes.forEach((write) => write());
                },
            };
        },
        async runTransaction<T>(handler: (transaction: unknown) => Promise<T>) {
            for (let attempt = 0; attempt < 5; attempt += 1) {
                const readVersions = new Map<string, number>();
                const writes: Array<() => void> = [];
                const result = await handler({
                    async get(ref: ReturnType<typeof makeDocRef>) {
                        if (onTransactionRead?.path === ref.path && (onTransactionRead.skip ?? 0) > 0) {
                            onTransactionRead.skip = (onTransactionRead.skip ?? 0) - 1;
                        } else if (onTransactionRead?.path === ref.path) {
                            const hook = onTransactionRead;
                            onTransactionRead = null;
                            hook.run();
                        }
                        readVersions.set(ref.path, docs.get(ref.path)?.version || 0);
                        return ref.get();
                    },
                    set(ref: ReturnType<typeof makeDocRef>, payload: StoredDoc, options?: { merge?: boolean }) {
                        writes.push(() => setDoc(ref.collection, ref.id, payload, options));
                    },
                    update(ref: ReturnType<typeof makeDocRef>, payload: StoredDoc) {
                        writes.push(() => setDoc(ref.collection, ref.id, payload, { merge: true }));
                    },
                    delete(ref: ReturnType<typeof makeDocRef>) {
                        writes.push(() => docs.delete(ref.path));
                    },
                });
                // Let other in-flight transactions run before this one commits.
                await new Promise((resolve) => setTimeout(resolve, 0));
                if ([...readVersions].some(([path, version]) => (docs.get(path)?.version || 0) !== version)) {
                    continue;
                }
                writes.forEach((write) => write());
                return result;
            }
            throw new Error("transaction_conflict");
        },
    },
}));

vi.mock("../src/lib/search", () => ({
    upsertAlgoliaProduct: vi.fn(async (product: { id: string; price: number; salePrice?: number | null; saleEndsAt?: string | null }) => {
        if (algoliaFailures > 0) {
            algoliaFailures -= 1;
            throw new Error("algolia down");
        }
        algoliaUpserts.push({ id: product.id, price: product.price, salePrice: product.salePrice, saleEndsAt: product.saleEndsAt });
    }),
    deleteAlgoliaProduct: vi.fn(async (productId: string) => {
        algoliaDeletes.push(productId);
    }),
}));

vi.mock("firebase-functions/logger", async (importOriginal) => ({
    ...(await importOriginal<typeof import("firebase-functions/logger")>()),
    error: vi.fn(),
}));

const DAY = 24 * 60 * 60 * 1000;

function seedCoupon(id: string, overrides: StoredDoc = {}) {
    setDoc("coupons", id, {
        title: "5,000₮ хямдрал",
        type: "amount_off",
        amount: 5000,
        minSubtotal: 50000,
        startsAt: new Date(Date.now() - DAY).toISOString(),
        endsAt: new Date(Date.now() + DAY).toISOString(),
        totalLimit: null,
        perCustomerLimit: 1,
        active: true,
        claimedCount: 0,
        createdAt: "2026-01-01T00:00:00.000Z",
        updatedAt: "2026-01-01T00:00:00.000Z",
        ...overrides,
    });
}

function seedProduct(id: string, overrides: StoredDoc = {}) {
    setDoc("products", id, {
        name: `Product ${id}`,
        description: "",
        price: 30000,
        salePrice: null,
        images: [],
        colors: [],
        sizes: ["M"],
        stock: { M: 10 },
        status: "active",
        sortOrder: 0,
        createdAt: "2026-01-01T00:00:00.000Z",
        updatedAt: "2026-01-01T00:00:00.000Z",
        ...overrides,
    });
}

const deliveryAddress = {
    id: "address_1",
    district: "СБД",
    districtId: 1,
    khoroo: "1-р хороо",
    horooId: 11,
    building: "1",
    apartment: "1",
};

describe("coupons, product stats and sale end time", () => {
    let app: FastifyInstance;
    let keyCounter = 0;

    const as = (token: string) => ({ authorization: `Bearer ${token}`, "idempotency-key": `key_${++keyCounter}` });

    const claim = (couponId: string, token = "customer-token") => app.inject({
        method: "POST",
        url: `/v1/coupons/${couponId}/claim`,
        headers: as(token),
    });

    const checkout = (payload: StoredDoc, token = "customer-token") => app.inject({
        method: "POST",
        url: "/v1/orders/checkout/qpay",
        headers: as(token),
        payload: {
            deliveryOption: "pickup",
            items: [{ productId: "p1", size: "M", quantity: 2 }],
            ...payload,
        },
    });

    beforeAll(async () => {
        process.env.QPAY_BASE_URL = "https://qpay.test";
        process.env.QPAY_USERNAME = "qpay-user";
        process.env.QPAY_PASSWORD = "qpay-pass";
        process.env.QPAY_INVOICE_CODE = "invoice-code";
        const { buildApp } = await import("../src/app");
        app = await buildApp({ skipBootstrapping: true });
        await app.ready();
    });

    beforeEach(async () => {
        docs.clear();
        verifiedTokens.clear();
        invoiceAmounts.length = 0;
        invoiceCounter = 0;
        paidAmount = null;
        onTransactionRead = null;
        algoliaFailures = 0;
        algoliaUpserts.length = 0;
        algoliaDeletes.length = 0;
        verifiedTokens.set("admin-token", { uid: "admin_user", role: "admin" });
        const { invalidateCatalogCache } = await import("../src/routes");
        invalidateCatalogCache();
        const { resetRateLimits } = await import("../src/lib/rate-limit");
        resetRateLimits();
        verifiedTokens.set("customer-token", { uid: "customer_one", role: "customer", phone_number: "+97699112233" });
        verifiedTokens.set("other-token", { uid: "customer_two", role: "customer", phone_number: "+97699112234" });
        verifiedTokens.set("staff-token", { uid: "staff_user", role: "staff" });
        setDoc("deliveryMetadata", "boxfox", {
            duuregList: [{ id: 1, code: "SBD", name: "СБД" }],
            horooList: [{ id: 11, code: "1", name: "1-р хороо", duuregId: 1 }],
        });
        seedProduct("p1");
    });

    afterAll(async () => {
        delete process.env.QPAY_BASE_URL;
        delete process.env.QPAY_USERNAME;
        delete process.env.QPAY_PASSWORD;
        delete process.env.QPAY_INVOICE_CODE;
        vi.unstubAllGlobals();
        await app.close();
    });

    describe("admin routes", () => {
        it("lets staff create and edit coupons, and keeps customers out", async () => {
            const body = {
                title: "15,000₮ хямдрал",
                type: "amount_off",
                amount: 15000,
                minSubtotal: 150000,
                startsAt: "2026-11-01T00:00:00.000Z",
                endsAt: "2026-12-01T00:00:00.000Z",
            };
            expect((await app.inject({ method: "POST", url: "/v1/admin/coupons", headers: as("customer-token"), payload: body })).statusCode).toBe(403);

            const created = await app.inject({ method: "POST", url: "/v1/admin/coupons", headers: as("staff-token"), payload: body });
            expect(created.statusCode).toBe(200);
            const coupon = created.json();
            expect(coupon).toMatchObject({ ...body, totalLimit: null, perCustomerLimit: 1, active: true, claimedCount: 0 });

            const updated = await app.inject({
                method: "PUT",
                url: `/v1/admin/coupons/${coupon.id}`,
                headers: as("staff-token"),
                payload: { ...body, totalLimit: 100, active: false },
            });
            expect(updated.json()).toMatchObject({ id: coupon.id, totalLimit: 100, active: false });
        });

        it("rejects an amount_off that would bring an order to 0", async () => {
            const response = await app.inject({
                method: "POST",
                url: "/v1/admin/coupons",
                headers: as("staff-token"),
                payload: {
                    title: "Бүгд үнэгүй",
                    type: "amount_off",
                    amount: 50000,
                    minSubtotal: 50000,
                    startsAt: "2026-11-01T00:00:00.000Z",
                    endsAt: "2026-12-01T00:00:00.000Z",
                },
            });
            expect(response.statusCode).toBe(400);
            expect(listDocs("coupons")).toHaveLength(0);
        });
    });

    describe("claiming", () => {
        it("is idempotent and lists the coupon as claimed", async () => {
            seedCoupon("c5");
            expect((await claim("c5")).json()).toMatchObject({ id: "c5", claimStatus: "claimed" });
            expect((await claim("c5")).json()).toMatchObject({ id: "c5", claimStatus: "claimed" });
            expect(getDoc("coupons", "c5")?.claimedCount).toBe(1);
            expect(listDocs("couponClaims")).toHaveLength(1);

            const signedOut = await app.inject({ method: "GET", url: "/v1/coupons" });
            expect(signedOut.json()).toEqual([expect.objectContaining({ id: "c5", claimStatus: "none" })]);
            const signedIn = await app.inject({ method: "GET", url: "/v1/coupons", headers: as("customer-token") });
            expect(signedIn.json()).toEqual([expect.objectContaining({ id: "c5", claimStatus: "claimed" })]);
        });

        it("holds totalLimit when two customers claim the last one at once", async () => {
            seedCoupon("c5", { totalLimit: 1 });
            const [first, second] = await Promise.all([claim("c5"), claim("c5", "other-token")]);
            expect([first.statusCode, second.statusCode].sort()).toEqual([200, 409]);
            expect([first, second].find((response) => response.statusCode === 409)?.json()).toMatchObject({ code: "coupon_sold_out" });
            expect(getDoc("coupons", "c5")?.claimedCount).toBe(1);
            expect(listDocs("couponClaims")).toHaveLength(1);
        });

        it("hides and refuses coupons that are off or out of their time window", async () => {
            seedCoupon("off", { active: false });
            seedCoupon("ended", { endsAt: new Date(Date.now() - 1000).toISOString() });
            expect((await app.inject({ method: "GET", url: "/v1/coupons" })).json()).toEqual([]);
            expect((await claim("ended")).json()).toMatchObject({ code: "coupon_not_active" });
        });
    });

    describe("checkout", () => {
        it("takes amount_off off the subtotal, waives delivery and bills QPay the discounted total", async () => {
            seedCoupon("c5");
            seedCoupon("free", { title: "Үнэгүй хүргэлт", type: "free_delivery", amount: 0, minSubtotal: 0 });
            await claim("c5");
            await claim("free");

            const response = await checkout({ deliveryOption: "delivery", deliveryAddress, couponIds: ["c5", "free"] });
            expect(response.statusCode).toBe(200);
            const order = response.json();
            expect(order).toMatchObject({
                subtotal: 60000,
                discount: 5000,
                deliveryFee: 0,
                total: 55000,
                appliedCoupons: [
                    { couponId: "c5", type: "amount_off", amount: 5000 },
                    { couponId: "free", type: "free_delivery", amount: 6000 },
                ],
            });
            expect(invoiceAmounts).toEqual([55000]);
            expect(getDoc("couponClaims", "c5_customer_one")?.reservedOrderId).toBe(order.id);
            expect(getDoc("couponClaims", "free_customer_one")?.reservedOrderId).toBe(order.id);
        });

        it("rejects a cart below minSubtotal before making an order", async () => {
            seedCoupon("c5", { minSubtotal: 70000 });
            await claim("c5");
            const response = await checkout({ couponIds: ["c5"] });
            expect(response.statusCode).toBe(409);
            expect(response.json()).toMatchObject({ code: "coupon_min_subtotal", details: { couponId: "c5" } });
            expect(listDocs("orders")).toHaveLength(0);
            expect(invoiceAmounts).toEqual([]);
        });

        it("rejects unclaimed coupons and two coupons of one type", async () => {
            seedCoupon("c5");
            seedCoupon("c7", { amount: 7000 });
            expect((await checkout({ couponIds: ["c5"] })).json()).toMatchObject({ code: "coupon_not_claimed" });
            await claim("c5");
            await claim("c7");
            expect((await checkout({ couponIds: ["c5", "c7"] })).json()).toMatchObject({ code: "coupon_combo_invalid" });
        });

        it("refuses to bill an old discount when staff edit the coupon mid-checkout", async () => {
            seedCoupon("c5");
            await claim("c5");
            onTransactionRead = {
                path: "coupons/c5",
                run: () => setDoc("coupons", "c5", { amount: 1000 }, { merge: true }),
            };
            const response = await checkout({ couponIds: ["c5"] });
            expect(response.statusCode).toBe(409);
            expect(response.json()).toMatchObject({ code: "coupon_changed" });
            expect(listDocs("orders")).toHaveLength(0);
            expect(invoiceAmounts).toEqual([]);
            expect(getDoc("couponClaims", "c5_customer_one")?.reservedOrderId).toBeNull();

            // The retry prices from the new amount.
            expect((await checkout({ couponIds: ["c5"] })).json()).toMatchObject({ discount: 1000, total: 59000 });
        });

        it("keeps old requests without couponIds exactly as before", async () => {
            seedCoupon("c5");
            await claim("c5");
            const order = (await checkout({ deliveryOption: "delivery", deliveryAddress })).json();
            expect(order).toMatchObject({ subtotal: 60000, deliveryFee: 6000, total: 66000, discount: 0, appliedCoupons: [] });
            expect(invoiceAmounts).toEqual([66000]);
            const stored = getDoc("orders", order.id) || {};
            expect("discount" in stored || "appliedCoupons" in stored).toBe(false);
            expect(getDoc("couponClaims", "c5_customer_one")?.reservedOrderId).toBeNull();
        });

        it("never lets two open orders hold one coupon", async () => {
            seedCoupon("c5");
            await claim("c5");
            // An order the new checkout will not close (no QPay invoice yet)
            // still holds the coupon.
            setDoc("couponClaims", "c5_customer_one", { reservedOrderId: "stuck_order" }, { merge: true });
            expect((await checkout({ couponIds: ["c5"] })).json()).toMatchObject({ code: "coupon_in_use" });

            // An earlier open QPay order is closed by the new checkout, and
            // the coupon moves to the new order.
            setDoc("couponClaims", "c5_customer_one", { reservedOrderId: null }, { merge: true });
            const first = (await checkout({ couponIds: ["c5"] })).json();
            const second = (await checkout({ couponIds: ["c5"] })).json();
            expect(second.id).not.toBe(first.id);
            expect(getDoc("orders", first.id)?.status).toBe("cancelled");
            expect(getDoc("couponClaims", "c5_customer_one")?.reservedOrderId).toBe(second.id);
        });
    });

    describe("order lifecycle", () => {
        async function openCouponOrder() {
            seedCoupon("c5");
            await claim("c5");
            const order = (await checkout({ couponIds: ["c5"] })).json() as { id: string };
            expect(getDoc("couponClaims", "c5_customer_one")?.reservedOrderId).toBe(order.id);
            return order;
        }

        it("gives the coupon back when the customer cancels", async () => {
            const order = await openCouponOrder();
            const response = await app.inject({ method: "POST", url: `/v1/orders/${order.id}/cancel`, headers: as("customer-token") });
            expect(response.json()).toMatchObject({ status: "cancelled" });
            expect(getDoc("couponClaims", "c5_customer_one")).toMatchObject({ reservedOrderId: null, usedCount: 0 });
        });

        it("gives the coupon back when staff cancel the unpaid order", async () => {
            const order = await openCouponOrder();
            const response = await app.inject({
                method: "PATCH",
                url: `/v1/admin/orders/${order.id}/status`,
                headers: as("staff-token"),
                payload: { status: "cancelled" },
            });
            expect(response.json()).toMatchObject({ status: "cancelled" });
            expect(getDoc("couponClaims", "c5_customer_one")).toMatchObject({ reservedOrderId: null, usedCount: 0 });
        });

        it("gives the coupon back when the payment window expires", async () => {
            const order = await openCouponOrder();
            const session = getDoc("orders", order.id)?.paymentSession as StoredDoc;
            setDoc("orders", order.id, { paymentSession: { ...session, expiresAt: new Date(Date.now() - 1000).toISOString() } }, { merge: true });
            const response = await app.inject({ method: "GET", url: `/v1/orders/${order.id}/payment-status`, headers: as("customer-token") });
            expect(response.json()).toMatchObject({ paymentStatus: "expired" });
            expect(getDoc("couponClaims", "c5_customer_one")).toMatchObject({ reservedOrderId: null, usedCount: 0 });
        });

        it("marks the coupon used and counts sold units once the order is paid", async () => {
            const order = await openCouponOrder();
            paidAmount = 55000;
            const response = await app.inject({ method: "GET", url: `/v1/orders/${order.id}/payment-status`, headers: as("customer-token") });
            expect(response.json()).toMatchObject({ paymentStatus: "paid", total: 55000 });
            expect(getDoc("couponClaims", "c5_customer_one")).toMatchObject({
                reservedOrderId: null,
                usedCount: 1,
                usedOrderIds: [order.id],
            });
            expect(getDoc("products", "p1")?.soldCount).toBe(2);

            // A repeat status poll does not count again.
            await app.inject({ method: "GET", url: `/v1/orders/${order.id}/payment-status`, headers: as("customer-token") });
            expect(getDoc("products", "p1")?.soldCount).toBe(2);
            expect(getDoc("couponClaims", "c5_customer_one")?.usedCount).toBe(1);

            expect((await app.inject({ method: "GET", url: "/v1/me/coupons", headers: as("customer-token") })).json()).toEqual([]);
            expect((await app.inject({ method: "GET", url: "/v1/coupons", headers: as("customer-token") })).json())
                .toEqual([expect.objectContaining({ id: "c5", claimStatus: "used" })]);
            expect((await checkout({ couponIds: ["c5"] })).json()).toMatchObject({ code: "coupon_used" });
        });
    });

    describe("sold count", () => {
        async function paidOrder() {
            const order = (await checkout({})).json() as { id: string };
            paidAmount = 60000;
            await app.inject({ method: "GET", url: `/v1/orders/${order.id}/payment-status`, headers: as("customer-token") });
            expect(getDoc("products", "p1")?.soldCount).toBe(2);
            expect(getDoc("orders", order.id)?.soldCounted).toBe(true);
            return order;
        }

        it("takes the units back once when staff cancel a paid order", async () => {
            const order = await paidOrder();
            for (let attempt = 0; attempt < 2; attempt += 1) {
                const response = await app.inject({
                    method: "PATCH",
                    url: `/v1/admin/orders/${order.id}/status`,
                    headers: as("staff-token"),
                    payload: { status: "cancelled" },
                });
                expect(response.json()).toMatchObject({ status: "cancelled" });
                expect(getDoc("products", "p1")?.soldCount).toBe(0);
                expect(getDoc("orders", order.id)?.soldCounted).toBe(false);
            }
        });

        it("does not count an order cancelled before its count step ran", async () => {
            const order = (await checkout({})).json() as { id: string };
            paidAmount = 60000;
            // The payment transaction reads the order first; the count step
            // reads it next. Commit a staff cancel in between.
            onTransactionRead = {
                path: `orders/${order.id}`,
                skip: 1,
                run: () => setDoc("orders", order.id, { status: "cancelled" }, { merge: true }),
            };
            await app.inject({ method: "GET", url: `/v1/orders/${order.id}/payment-status`, headers: as("customer-token") });
            expect(onTransactionRead).toBeNull();
            expect(getDoc("orders", order.id)).toMatchObject({ paymentStatus: "paid", status: "cancelled" });
            expect(getDoc("products", "p1")?.soldCount ?? 0).toBe(0);
            expect(getDoc("orders", order.id)?.soldCounted ?? false).toBe(false);
        });

        it("takes the units back on a full refund", async () => {
            const order = await paidOrder();
            setDoc("orders", order.id, {
                refundRequest: {
                    orderId: order.id,
                    requestedBy: "admin_user",
                    reason: "Буцаалт",
                    amount: null,
                    externalReference: "bank-ref-1",
                    status: "requested",
                    createdAt: "2026-01-02T00:00:00.000Z",
                },
            }, { merge: true });
            const response = await app.inject({
                method: "PATCH",
                url: `/v1/admin/orders/${order.id}/status`,
                headers: as("admin-token"),
                payload: { status: "cancelled", paymentStatus: "refunded" },
            });
            expect(response.json()).toMatchObject({ status: "cancelled", paymentStatus: "refunded" });
            expect(getDoc("products", "p1")?.soldCount).toBe(0);
            expect(getDoc("orders", order.id)?.soldCounted).toBe(false);
        });
    });

    describe("quote", () => {
        it("picks the biggest amount_off the cart reaches plus free delivery", async () => {
            seedCoupon("c5");
            seedCoupon("c15", { amount: 15000, minSubtotal: 150000 });
            seedCoupon("free", { title: "Үнэгүй хүргэлт", type: "free_delivery", amount: 0, minSubtotal: 0 });
            await claim("c5");
            await claim("c15");
            await claim("free");

            const quote = (quantity: number, deliveryOption = "delivery") => app.inject({
                method: "POST",
                url: "/v1/orders/quote",
                headers: as("customer-token"),
                payload: { deliveryOption, items: [{ productId: "p1", size: "M", quantity }] },
            });

            expect((await quote(2)).json()).toMatchObject({
                subtotal: 60000,
                discount: 5000,
                deliveryFee: 0,
                total: 55000,
                appliedCoupons: [{ couponId: "c5" }, { couponId: "free" }],
            });
            expect((await quote(5)).json()).toMatchObject({ discount: 15000, total: 135000, appliedCoupons: [{ couponId: "c15" }, { couponId: "free" }] });
            expect((await quote(1, "pickup")).json()).toMatchObject({ subtotal: 30000, discount: 0, total: 30000, appliedCoupons: [] });
        });
    });

    describe("sale end time", () => {
        it("shows a running sale with its end time and charges the sale price", async () => {
            const saleEndsAt = new Date(Date.now() + DAY).toISOString();
            seedProduct("p1", { salePrice: 20000, saleEndsAt });
            const product = (await app.inject({ method: "GET", url: "/v1/catalog/products/p1" })).json();
            expect(product).toMatchObject({ salePrice: 20000, saleEndsAt, soldCount: 0, ratingAvg: null, ratingCount: 0 });
            expect((await checkout({})).json()).toMatchObject({ subtotal: 40000 });
        });

        it("treats a sale whose time passed as no sale", async () => {
            seedProduct("p1", { salePrice: 20000, saleEndsAt: new Date(Date.now() - 1000).toISOString() });
            const product = (await app.inject({ method: "GET", url: "/v1/catalog/products/p1" })).json();
            expect(product).toMatchObject({ price: 30000, salePrice: null, saleEndsAt: null });
            expect((await app.inject({ method: "GET", url: "/v1/catalog/products?categoryId=sale" })).json()).toEqual([]);
            expect((await checkout({})).json()).toMatchObject({ subtotal: 60000 });
        });

        const pastSale = () => ({ salePrice: 20000, saleEndsAt: new Date(Date.now() - 1000).toISOString() });

        it("clears an ended sale in Firestore and indexes the fresh product", async () => {
            seedProduct("ended", pastSale());
            seedProduct("running", { salePrice: 20000, saleEndsAt: new Date(Date.now() + DAY).toISOString() });
            seedProduct("plain");
            const { endExpiredSales } = await import("../src/routes");

            expect(await endExpiredSales()).toBe(1);
            expect(getDoc("products", "ended")).toMatchObject({ price: 30000, salePrice: null, saleEndsAt: null });
            expect(getDoc("products", "running")?.salePrice).toBe(20000);
            expect(algoliaUpserts).toEqual([{ id: "ended", price: 30000, salePrice: null, saleEndsAt: null }]);

            expect(await endExpiredSales()).toBe(0);
        });

        it("indexes a staff price edit made between the query and the transaction", async () => {
            seedProduct("ended", pastSale());
            onTransactionRead = {
                path: "products/ended",
                run: () => setDoc("products", "ended", { price: 35000 }, { merge: true }),
            };
            const { endExpiredSales } = await import("../src/routes");

            expect(await endExpiredSales()).toBe(1);
            expect(algoliaUpserts).toEqual([{ id: "ended", price: 35000, salePrice: null, saleEndsAt: null }]);
        });

        it("deletes the Algolia record of a product deleted before the transaction", async () => {
            seedProduct("ended", pastSale());
            onTransactionRead = { path: "products/ended", run: () => docs.delete("products/ended") };
            const { endExpiredSales } = await import("../src/routes");

            expect(await endExpiredSales()).toBe(0);
            expect(getDoc("products", "ended")).toBeUndefined();
            expect(algoliaDeletes).toEqual(["ended"]);
            expect(algoliaUpserts).toEqual([]);
        });

        it("logs an Algolia failure and still clears Firestore", async () => {
            seedProduct("ended", pastSale());
            algoliaFailures = 1;
            const logger = await import("firebase-functions/logger");
            const { endExpiredSales } = await import("../src/routes");

            expect(await endExpiredSales()).toBe(1);
            expect(getDoc("products", "ended")).toMatchObject({ salePrice: null, saleEndsAt: null });
            expect(algoliaUpserts).toEqual([]);
            expect(logger.error).toHaveBeenCalledWith("catalog.sale_end.algolia_failed", expect.objectContaining({ productId: "ended" }));
            expect(getDoc("products", "ended")?.searchSyncPending).toBe(true);

            // The next run retries the search update and clears the mark.
            expect(await endExpiredSales()).toBe(0);
            expect(algoliaUpserts).toEqual([{ id: "ended", price: 30000, salePrice: null, saleEndsAt: null }]);
            expect(getDoc("products", "ended")?.searchSyncPending).toBe(false);
        });

        it("keeps ending other sales when one product's transaction fails", async () => {
            seedProduct("stuck", pastSale());
            seedProduct("ended", pastSale());
            onTransactionRead = {
                path: "products/stuck",
                run: () => {
                    throw new Error("contention");
                },
            };
            const { endExpiredSales } = await import("../src/routes");

            expect(await endExpiredSales()).toBe(1);
            expect(getDoc("products", "ended")).toMatchObject({ salePrice: null, saleEndsAt: null });
            expect(getDoc("products", "stuck")?.salePrice).toBe(20000);
        });

        it("lets staff set saleEndsAt next to salePrice", async () => {
            const saleEndsAt = "2026-12-24T00:00:00.000Z";
            const response = await app.inject({
                method: "PUT",
                url: "/v1/admin/products/p1",
                headers: as("staff-token"),
                payload: { name: "Product p1", price: 30000, salePrice: 20000, saleEndsAt, sizes: ["M"], stock: { M: 10 }, status: "active" },
            });
            expect(response.json()).toMatchObject({ salePrice: 20000, saleEndsAt });
            expect(getDoc("products", "p1")?.saleEndsAt).toBe(saleEndsAt);
        });
    });
});
