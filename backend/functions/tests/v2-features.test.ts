import { afterAll, beforeAll, beforeEach, describe, expect, it, vi } from "vitest";
import type { FastifyInstance } from "fastify";

type StoredDoc = Record<string, unknown>;
type QueryFilter = { field: string; value: unknown };
type QuerySort = { field: string; direction: "asc" | "desc" };

const docs = new Map<string, StoredDoc>();
const verifiedTokens = new Map<string, { uid: string; role?: string }>();
let messagingShouldFail = false;

const SERVER_TIMESTAMP = "__server_timestamp__";
const DELETE_FIELD = "__delete_field__";
let timestampCounter = 0;

function nextTimestamp() {
    const base = Date.parse("2026-02-01T00:00:00.000Z");
    return new Date(base + (timestampCounter++ * 1000)).toISOString();
}

function clone<T>(value: T): T {
    return JSON.parse(JSON.stringify(value)) as T;
}

function normalizeValue(value: unknown): unknown {
    if (value === SERVER_TIMESTAMP) {
        return nextTimestamp();
    }
    if (Array.isArray(value)) {
        return value.map((entry) => normalizeValue(entry));
    }
    if (value && typeof value === "object") {
        return Object.entries(value as StoredDoc).reduce<StoredDoc>((acc, [key, entry]) => {
            acc[key] = normalizeValue(entry);
            return acc;
        }, {});
    }
    return value;
}

function docKey(collection: string, id: string) {
    return `${collection}/${id}`;
}

function isPlainObject(value: unknown): value is StoredDoc {
    return value != null && typeof value === "object" && !Array.isArray(value);
}

// Firestore `set(..., { merge: true })`: nested maps merge key by key and
// FieldValue.delete() removes the key.
function mergeDocs(existing: StoredDoc, incoming: StoredDoc): StoredDoc {
    const merged: StoredDoc = { ...existing };
    for (const [key, value] of Object.entries(incoming)) {
        if (value === DELETE_FIELD) {
            delete merged[key];
        } else if (isPlainObject(value) && isPlainObject(merged[key])) {
            merged[key] = mergeDocs(merged[key] as StoredDoc, value);
        } else {
            merged[key] = value;
        }
    }
    return merged;
}

function makeRef(collection: string, id: string) {
    return {
        id,
        path: docKey(collection, id),
        async get() {
            return makeSnapshot(collection, id);
        },
        async set(payload: StoredDoc, options?: { merge?: boolean }) {
            const key = docKey(collection, id);
            const normalized = normalizeValue(payload) as StoredDoc;
            const existing = docs.get(key);
            docs.set(key, options?.merge ? mergeDocs(existing || {}, normalized) : normalized);
        },
        async create(payload: StoredDoc) {
            const key = docKey(collection, id);
            if (docs.has(key)) {
                throw { code: "already-exists" };
            }
            docs.set(key, normalizeValue(payload) as StoredDoc);
        },
        async delete() {
            docs.delete(docKey(collection, id));
        },
    };
}

function makeSnapshot(collection: string, id: string) {
    const data = docs.get(docKey(collection, id));
    return {
        id,
        exists: Boolean(data),
        data: () => data ? clone(data) : undefined,
        get: (field: string) => data ? clone(data)[field] : undefined,
        ref: makeRef(collection, id),
    };
}

function makeQuery(
    collection: string,
    filters: QueryFilter[] = [],
    sort: QuerySort | null = null,
    maxResults: number | null = null,
) {
    return {
        doc(id: string) {
            return makeRef(collection, id);
        },
        async add(payload: StoredDoc) {
            const id = `${collection}_${docs.size + 1}`;
            docs.set(docKey(collection, id), normalizeValue(payload) as StoredDoc);
            return makeRef(collection, id);
        },
        where(field: string, op: string, value: unknown) {
            if (op !== "==") {
                throw new Error(`Unsupported operator: ${op}`);
            }
            return makeQuery(collection, [...filters, { field, value }], sort, maxResults);
        },
        orderBy(field: string, direction: "asc" | "desc" = "asc") {
            return makeQuery(collection, filters, { field, direction }, maxResults);
        },
        limit(limitValue: number) {
            return makeQuery(collection, filters, sort, limitValue);
        },
        async get() {
            let snapshots = [...docs.keys()]
                .filter((key) => key.startsWith(`${collection}/`) && !key.slice(collection.length + 1).includes("/"))
                .map((key) => makeSnapshot(collection, key.slice(collection.length + 1)))
                .filter((snapshot) => filters.every((filter) => (snapshot.data() || {})[filter.field] === filter.value));

            if (sort) {
                snapshots = snapshots
                    .filter((snapshot) => snapshot.get(sort.field) != null)
                    .sort((left, right) => {
                        const leftValue = left.get(sort.field) as string | number;
                        const rightValue = right.get(sort.field) as string | number;
                        const order = leftValue < rightValue ? -1 : leftValue > rightValue ? 1 : 0;
                        return sort.direction === "desc" ? -order : order;
                    });
            }

            if (maxResults != null) {
                snapshots = snapshots.slice(0, maxResults);
            }

            return {
                docs: snapshots,
                empty: snapshots.length === 0,
                size: snapshots.length,
            };
        },
    };
}

vi.mock("firebase-admin/firestore", () => ({
    FieldValue: {
        serverTimestamp: () => SERVER_TIMESTAMP,
        delete: () => DELETE_FIELD,
    },
    Timestamp: class Timestamp {
        toDate() {
            return new Date("2026-02-01T00:00:00.000Z");
        }
    },
}));

vi.mock("../src/firebase", () => ({
    auth: {
        verifyIdToken: vi.fn(async (token: string) => {
            const decoded = verifiedTokens.get(token);
            if (!decoded) {
                const error = new Error("invalid token") as Error & { code: string };
                error.code = "auth/invalid-id-token";
                throw error;
            }
            return decoded;
        }),
    },
    appCheck: {
        verifyToken: vi.fn(),
    },
    storage: {
        bucket: vi.fn(() => ({ name: "test-bucket" })),
    },
    messaging: {
        sendEachForMulticast: vi.fn(async () => {
            if (messagingShouldFail) {
                throw new Error("fcm-unavailable");
            }
            return {
                successCount: 1,
                failureCount: 0,
                responses: [{ success: true }],
            };
        }),
    },
    db: {
        settings: vi.fn(),
        async getAll(...refs: Array<ReturnType<typeof makeRef>>) {
            return Promise.all(refs.map((ref) => ref.get()));
        },
        batch() {
            const operations: Array<() => Promise<void>> = [];
            return {
                set(ref: ReturnType<typeof makeRef>, payload: StoredDoc, options?: { merge?: boolean }) {
                    operations.push(() => ref.set(payload, options));
                },
                async commit() {
                    await Promise.all(operations.map((operation) => operation()));
                },
            };
        },
        collection(name: string) {
            return makeQuery(name);
        },
        async runTransaction<T>(handler: (transaction: {
            get: (ref: ReturnType<typeof makeRef>) => Promise<ReturnType<typeof makeSnapshot>>;
            set: (ref: ReturnType<typeof makeRef>, payload: StoredDoc, options?: { merge?: boolean }) => void;
            update: (ref: ReturnType<typeof makeRef>, payload: StoredDoc) => void;
        }) => Promise<T>) {
            return handler({
                get: (ref) => ref.get(),
                // update() replaces each top-level field it names (a map
                // field is not merged key by key like set(..., { merge })).
                update: (ref, payload) => {
                    const key = ref.path;
                    docs.set(key, { ...(docs.get(key) || {}), ...(normalizeValue(payload) as StoredDoc) });
                },
                set: (ref, payload, options) => {
                    void ref.set(payload, options);
                },
            });
        },
    },
}));

function seedProduct(id: string, overrides: StoredDoc = {}) {
    docs.set(docKey("products", id), {
        name: `Product ${id}`,
        description: "",
        price: 100000,
        salePrice: null,
        images: [],
        colors: [],
        sizes: ["36", "37"],
        stock: { "36": 1 },
        categoryId: "shoes",
        featured: false,
        isNewArrival: false,
        status: "active",
        sortOrder: 0,
        createdAt: "2026-01-01T00:00:00.000Z",
        updatedAt: "2026-01-01T00:00:00.000Z",
        ...overrides,
    });
}

function seedReview(id: string, overrides: StoredDoc = {}) {
    docs.set(docKey("reviews", id), {
        productId: "p1",
        userId: "customer_user",
        userName: "Customer",
        rating: 5,
        title: null,
        comment: null,
        status: "pending",
        isVerifiedPurchase: false,
        createdAt: "2026-01-02T00:00:00.000Z",
        updatedAt: "2026-01-02T00:00:00.000Z",
        ...overrides,
    });
}

function seedOrder(id: string, overrides: StoredDoc = {}) {
    docs.set(docKey("orders", id), {
        userId: "customer_user",
        phone: "99112233",
        items: [],
        deliveryOption: "delivery",
        deliveryAddress: null,
        subtotal: 100000,
        deliveryFee: 0,
        total: 100000,
        status: "pending",
        paymentStatus: "pending",
        paymentMethod: "qpay",
        createdAt: "2026-01-01T00:00:00.000Z",
        updatedAt: "2026-01-01T00:00:00.000Z",
        ...overrides,
    });
}

function seedOrderEvent(id: string, orderId: string, type: string, createdAt: string, payload: StoredDoc = {}) {
    docs.set(docKey("orderEvents", id), { orderId, type, payload, createdAt });
}

const adminProductBody = (overrides: Record<string, unknown> = {}) => ({
    name: "Product p1",
    description: "",
    price: 100000,
    sizes: ["36", "37"],
    stock: { "36": 0, "37": 2 },
    categoryId: "shoes",
    status: "active",
    sortOrder: 0,
    ...overrides,
});

describe("v2 backend features", () => {
    let app: FastifyInstance;

    beforeAll(async () => {
        const { buildApp } = await import("../src/app");
        app = await buildApp({ skipBootstrapping: true });
        await app.ready();
    });

    beforeEach(async () => {
        docs.clear();
        verifiedTokens.clear();
        timestampCounter = 0;
        messagingShouldFail = false;
        const { messaging } = await import("../src/firebase");
        vi.mocked(messaging.sendEachForMulticast).mockClear();

        // The Fastify instance is shared across tests; drop the in-memory
        // catalog caches so each test sees its own fixture data.
        const { invalidateCatalogCache } = await import("../src/routes");
        invalidateCatalogCache();

        verifiedTokens.set("admin-token", { uid: "admin_user", role: "admin" });
        verifiedTokens.set("customer-token", { uid: "customer_user", role: "customer" });
        verifiedTokens.set("other-token", { uid: "other_user", role: "customer" });
    });

    afterAll(async () => {
        await app.close();
    });

    describe("rating aggregates", () => {
        it("recomputes the aggregate on approval and refreshes the catalog DTO", async () => {
            seedProduct("p1");
            seedReview("r1", { userId: "u1", status: "approved", rating: 5 });
            seedReview("r2", { userId: "u2", status: "pending", rating: 4 });

            // Warm the product detail cache with the pre-aggregate values.
            const before = await app.inject({ method: "GET", url: "/v1/catalog/products/p1" });
            expect(before.statusCode).toBe(200);
            expect(before.json()).toMatchObject({ ratingAvg: null, ratingCount: 0 });

            const response = await app.inject({
                method: "PATCH",
                url: "/v1/admin/reviews/r2",
                headers: {
                    authorization: "Bearer admin-token",
                    "content-type": "application/json",
                    "idempotency-key": "approve-r2",
                },
                payload: { status: "approved" },
            });

            expect(response.statusCode).toBe(200);
            expect(docs.get("products/p1")).toMatchObject({
                ratingAvg: 4.5,
                ratingCount: 2,
            });

            // The warmed cache must have been invalidated by the recompute.
            const after = await app.inject({ method: "GET", url: "/v1/catalog/products/p1" });
            expect(after.statusCode).toBe(200);
            expect(after.json()).toMatchObject({ ratingAvg: 4.5, ratingCount: 2 });
        });

        it("resets the aggregate to null/0 when the last approved review is rejected", async () => {
            seedProduct("p1", { ratingAvg: 5, ratingCount: 1 });
            seedReview("r1", { status: "approved", rating: 5 });

            const response = await app.inject({
                method: "PATCH",
                url: "/v1/admin/reviews/r1",
                headers: {
                    authorization: "Bearer admin-token",
                    "content-type": "application/json",
                    "idempotency-key": "reject-r1",
                },
                payload: { status: "rejected" },
            });

            expect(response.statusCode).toBe(200);
            expect(docs.get("products/p1")).toMatchObject({
                ratingAvg: null,
                ratingCount: 0,
            });
        });

        it("drops the persisted home snapshot when the aggregate changes", async () => {
            seedProduct("p1");
            seedReview("r1", { status: "pending", rating: 4 });
            // A stale snapshot would keep serving the old rating aggregates on
            // the home payload for its stale window; the recompute must delete
            // it, not just clear the in-memory caches.
            docs.set("appSettings/catalogHomeSnapshot", {
                payload: { products: [] },
                updatedAt: "2026-01-01T00:00:00.000Z",
            });

            const response = await app.inject({
                method: "PATCH",
                url: "/v1/admin/reviews/r1",
                headers: {
                    authorization: "Bearer admin-token",
                    "content-type": "application/json",
                    "idempotency-key": "approve-r1-snapshot",
                },
                payload: { status: "approved" },
            });

            expect(response.statusCode).toBe(200);
            expect(docs.get("products/p1")).toMatchObject({ ratingAvg: 4, ratingCount: 1 });
            expect(docs.has("appSettings/catalogHomeSnapshot")).toBe(false);
        });

        it("does not resurrect a deleted product when moderating its review", async () => {
            seedReview("r1", { productId: "gone", status: "pending" });

            const response = await app.inject({
                method: "PATCH",
                url: "/v1/admin/reviews/r1",
                headers: {
                    authorization: "Bearer admin-token",
                    "content-type": "application/json",
                    "idempotency-key": "approve-orphan-r1",
                },
                payload: { status: "approved" },
            });

            expect(response.statusCode).toBe(200);
            // The recompute must not merge-create a ghost product doc.
            expect(docs.has("products/gone")).toBe(false);
        });
    });

    describe("similar products", () => {
        beforeEach(() => {
            seedProduct("t", { categoryId: "shoes", price: 100000, sizes: ["36", "37"], stock: { "36": 1 }, createdAt: "2026-01-01T00:00:00.000Z" });
            // same category + price band + shared size = 3.5
            seedProduct("a", { categoryId: "shoes", price: 110000, sizes: ["36"], stock: { "36": 2 }, createdAt: "2026-01-02T00:00:00.000Z" });
            // same category only = 2 (older of the two score-2 candidates)
            seedProduct("b", { categoryId: "shoes", price: 200000, sizes: ["40"], stock: { "40": 1 }, createdAt: "2026-01-03T00:00:00.000Z" });
            // same category only = 2, newer -> wins the tiebreak against b
            seedProduct("b2", { categoryId: "shoes", price: 250000, sizes: ["41"], stock: { "41": 1 }, createdAt: "2026-01-04T00:00:00.000Z" });
            // other category, sale price in band + shared size + on sale = 1.75
            seedProduct("c", { categoryId: "bags", price: 120000, salePrice: 100000, sizes: ["36"], stock: { "36": 1 }, createdAt: "2026-01-02T00:00:00.000Z" });
            // zero stock across all sizes -> excluded
            seedProduct("d", { categoryId: "shoes", price: 100000, sizes: ["36"], stock: { "36": 0 }, createdAt: "2026-01-05T00:00:00.000Z" });
        });

        it("scores over the cached catalog and excludes self and out-of-stock products", async () => {
            const response = await app.inject({ method: "GET", url: "/v1/catalog/products/t/similar" });

            expect(response.statusCode).toBe(200);
            const ids = (response.json() as Array<{ id: string }>).map((product) => product.id);
            expect(ids).toEqual(["a", "b2", "b", "c"]);
        });

        it("returns 404 for an unknown product id", async () => {
            const response = await app.inject({ method: "GET", url: "/v1/catalog/products/nope/similar" });
            expect(response.statusCode).toBe(404);
        });

        it("drops its cache when the catalog is invalidated by an admin product update", async () => {
            const first = await app.inject({ method: "GET", url: "/v1/catalog/products/t/similar" });
            expect((first.json() as Array<{ id: string }>).map((product) => product.id)).toContain("b");

            // Zero out b's stock through the admin route, which invalidates
            // the catalog caches (and the similar-products memo with them).
            const update = await app.inject({
                method: "PUT",
                url: "/v1/admin/products/b",
                headers: {
                    authorization: "Bearer admin-token",
                    "content-type": "application/json",
                    "idempotency-key": "zero-stock-b",
                },
                payload: adminProductBody({ name: "Product b", price: 200000, sizes: ["40"], stock: { "40": 0 }, expectedStock: docs.get("products/b")?.stock }),
            });
            expect(update.statusCode).toBe(200);

            const second = await app.inject({ method: "GET", url: "/v1/catalog/products/t/similar" });
            expect((second.json() as Array<{ id: string }>).map((product) => product.id)).toEqual(["a", "b2", "c"]);
        });
    });

    describe("order timeline", () => {
        it("builds the progression for a paid and shipped order", async () => {
            seedOrder("o1", { status: "shipped", paymentStatus: "paid" });
            seedOrderEvent("e1", "o1", "checkout_created", "2026-01-01T00:00:00.000Z");
            seedOrderEvent("e2", "o1", "payment_paid", "2026-01-01T01:00:00.000Z", { paidAmount: 100000 });
            seedOrderEvent("e3", "o1", "order_status_updated", "2026-01-01T02:00:00.000Z", { status: "confirmed", paymentStatus: "paid" });
            seedOrderEvent("e4", "o1", "order_status_auto_updated", "2026-01-01T03:00:00.000Z", { toStatus: "shipped" });

            const response = await app.inject({
                method: "GET",
                url: "/v1/orders/o1/timeline",
                headers: { authorization: "Bearer customer-token" },
            });

            expect(response.statusCode).toBe(200);
            expect(response.json()).toEqual({
                orderId: "o1",
                status: "shipped",
                steps: [
                    { type: "created", at: "2026-01-01T00:00:00.000Z", done: true },
                    { type: "paid", at: "2026-01-01T01:00:00.000Z", done: true },
                    { type: "confirmed", at: "2026-01-01T02:00:00.000Z", done: true },
                    { type: "shipped", at: "2026-01-01T03:00:00.000Z", done: true },
                    { type: "delivered", at: null, done: false },
                ],
            });
        });

        it("omits unreached progression steps for a cancelled order", async () => {
            seedOrder("o2", { status: "cancelled", paymentStatus: "expired" });
            seedOrderEvent("e1", "o2", "checkout_created", "2026-01-01T00:00:00.000Z");
            seedOrderEvent("e2", "o2", "checkout_cancelled", "2026-01-01T01:00:00.000Z", { actorUid: "customer_user" });

            const response = await app.inject({
                method: "GET",
                url: "/v1/orders/o2/timeline",
                headers: { authorization: "Bearer customer-token" },
            });

            expect(response.statusCode).toBe(200);
            expect(response.json()).toEqual({
                orderId: "o2",
                status: "cancelled",
                steps: [
                    { type: "created", at: "2026-01-01T00:00:00.000Z", done: true },
                    { type: "cancelled", at: "2026-01-01T01:00:00.000Z", done: true },
                ],
            });
        });

        it("is readable by the owner and admins only", async () => {
            seedOrder("o1", { status: "confirmed", paymentStatus: "paid" });

            const stranger = await app.inject({
                method: "GET",
                url: "/v1/orders/o1/timeline",
                headers: { authorization: "Bearer other-token" },
            });
            expect(stranger.statusCode).toBe(403);

            const anonymous = await app.inject({ method: "GET", url: "/v1/orders/o1/timeline" });
            expect(anonymous.statusCode).toBe(401);

            const admin = await app.inject({
                method: "GET",
                url: "/v1/orders/o1/timeline",
                headers: { authorization: "Bearer admin-token" },
            });
            expect(admin.statusCode).toBe(200);
        });
    });

    describe("stock alerts", () => {
        it("creates an alert, lists it, and deactivates it", async () => {
            seedProduct("p1", { stock: { "36": 0, "37": 2 } });

            const created = await app.inject({
                method: "POST",
                url: "/v1/stock-alerts",
                headers: { authorization: "Bearer customer-token", "content-type": "application/json" },
                payload: { productId: "p1", size: "36" },
            });
            expect(created.statusCode).toBe(200);
            expect(created.json()).toMatchObject({
                id: "customer_user_p1_36",
                userId: "customer_user",
                productId: "p1",
                size: "36",
                status: "active",
            });

            const listed = await app.inject({
                method: "GET",
                url: "/v1/stock-alerts",
                headers: { authorization: "Bearer customer-token" },
            });
            expect(listed.statusCode).toBe(200);
            expect(listed.json()).toHaveLength(1);

            const deleted = await app.inject({
                method: "DELETE",
                url: "/v1/stock-alerts",
                headers: { authorization: "Bearer customer-token", "content-type": "application/json" },
                payload: { productId: "p1", size: "36" },
            });
            expect(deleted.statusCode).toBe(200);
            expect(docs.get("stockAlerts/customer_user_p1_36")).toMatchObject({ status: "inactive" });

            const listedAfterDelete = await app.inject({
                method: "GET",
                url: "/v1/stock-alerts",
                headers: { authorization: "Bearer customer-token" },
            });
            expect(listedAfterDelete.json()).toEqual([]);
        });

        it("lists active alerts plus ones triggered in the last 14 days", async () => {
            const dayMs = 24 * 60 * 60 * 1000;
            docs.set("stockAlerts/customer_user_p1_36", {
                userId: "customer_user",
                productId: "p1",
                size: "36",
                status: "active",
                triggeredAt: null,
                createdAt: "2026-01-02T00:00:00.000Z",
                updatedAt: "2026-01-02T00:00:00.000Z",
            });
            // Triggered two days ago: the user may have missed the restock
            // push, so the alert must still show up in the list.
            docs.set("stockAlerts/customer_user_p1_37", {
                userId: "customer_user",
                productId: "p1",
                size: "37",
                status: "triggered",
                triggeredAt: new Date(Date.now() - 2 * dayMs).toISOString(),
                createdAt: "2026-01-02T00:00:00.000Z",
                updatedAt: "2026-01-02T00:00:00.000Z",
            });
            // Triggered three weeks ago: outside the 14-day window.
            docs.set("stockAlerts/customer_user_p2_36", {
                userId: "customer_user",
                productId: "p2",
                size: "36",
                status: "triggered",
                triggeredAt: new Date(Date.now() - 21 * dayMs).toISOString(),
                createdAt: "2026-01-02T00:00:00.000Z",
                updatedAt: "2026-01-02T00:00:00.000Z",
            });
            docs.set("stockAlerts/customer_user_p1_38", {
                userId: "customer_user",
                productId: "p1",
                size: "38",
                status: "inactive",
                triggeredAt: null,
                createdAt: "2026-01-02T00:00:00.000Z",
                updatedAt: "2026-01-02T00:00:00.000Z",
            });
            docs.set("stockAlerts/other_user_p1_36", {
                userId: "other_user",
                productId: "p1",
                size: "36",
                status: "active",
                triggeredAt: null,
                createdAt: "2026-01-02T00:00:00.000Z",
                updatedAt: "2026-01-02T00:00:00.000Z",
            });

            const response = await app.inject({
                method: "GET",
                url: "/v1/stock-alerts",
                headers: { authorization: "Bearer customer-token" },
            });

            expect(response.statusCode).toBe(200);
            const alerts = response.json() as Array<{ id: string; status: string; triggeredAt: string | null }>;
            expect(alerts.map((alert) => alert.id).sort()).toEqual([
                "customer_user_p1_36",
                "customer_user_p1_37",
            ]);
            expect(alerts.find((alert) => alert.id === "customer_user_p1_36")).toMatchObject({
                status: "active",
                triggeredAt: null,
            });
            expect(alerts.find((alert) => alert.id === "customer_user_p1_37")).toMatchObject({
                status: "triggered",
                triggeredAt: expect.any(String),
            });
        });

        it("rejects unknown products and undefined sizes", async () => {
            seedProduct("p1", { sizes: ["36"] });

            const missing = await app.inject({
                method: "POST",
                url: "/v1/stock-alerts",
                headers: { authorization: "Bearer customer-token", "content-type": "application/json" },
                payload: { productId: "nope", size: "36" },
            });
            expect(missing.statusCode).toBe(404);

            const badSize = await app.inject({
                method: "POST",
                url: "/v1/stock-alerts",
                headers: { authorization: "Bearer customer-token", "content-type": "application/json" },
                payload: { productId: "p1", size: "44" },
            });
            expect(badSize.statusCode).toBe(400);
            expect(badSize.json()).toMatchObject({ code: "product_size_invalid" });
        });

        it("re-activates an existing alert on duplicate subscribe, keeping createdAt", async () => {
            seedProduct("p1", { stock: { "36": 0 } });
            docs.set("stockAlerts/customer_user_p1_36", {
                userId: "customer_user",
                productId: "p1",
                size: "36",
                status: "triggered",
                triggeredAt: "2026-01-03T00:00:00.000Z",
                createdAt: "2026-01-02T00:00:00.000Z",
                updatedAt: "2026-01-03T00:00:00.000Z",
            });

            const response = await app.inject({
                method: "POST",
                url: "/v1/stock-alerts",
                headers: { authorization: "Bearer customer-token", "content-type": "application/json" },
                payload: { productId: "p1", size: "36" },
            });

            expect(response.statusCode).toBe(200);
            expect(docs.get("stockAlerts/customer_user_p1_36")).toMatchObject({
                status: "active",
                triggeredAt: null,
                createdAt: "2026-01-02T00:00:00.000Z",
            });
        });

        it("triggers matching alerts and pushes when a size is restocked", async () => {
            seedProduct("p1", { stock: { "36": 0, "37": 2 } });
            docs.set("stockAlerts/customer_user_p1_36", {
                userId: "customer_user",
                productId: "p1",
                size: "36",
                status: "active",
                triggeredAt: null,
                createdAt: "2026-01-02T00:00:00.000Z",
                updatedAt: "2026-01-02T00:00:00.000Z",
            });
            // Size 37 stays in stock across the update -> must not trigger.
            docs.set("stockAlerts/other_user_p1_37", {
                userId: "other_user",
                productId: "p1",
                size: "37",
                status: "active",
                triggeredAt: null,
                createdAt: "2026-01-02T00:00:00.000Z",
                updatedAt: "2026-01-02T00:00:00.000Z",
            });
            docs.set("deviceInstallations/inst1", {
                id: "inst1",
                userId: "customer_user",
                token: "fcm-token-1",
                platform: "android",
                appId: "mn.reflex",
                isActive: true,
                updatedAt: "2026-01-02T00:00:00.000Z",
            });

            const response = await app.inject({
                method: "PUT",
                url: "/v1/admin/products/p1",
                headers: {
                    authorization: "Bearer admin-token",
                    "content-type": "application/json",
                    "idempotency-key": "restock-p1",
                },
                payload: adminProductBody({ stock: { "36": 3, "37": 2 }, expectedStock: { "36": 0, "37": 2 } }),
            });

            expect(response.statusCode).toBe(200);
            expect(docs.get("stockAlerts/customer_user_p1_36")).toMatchObject({ status: "triggered" });
            expect(docs.get("stockAlerts/customer_user_p1_36")?.triggeredAt).toEqual(expect.any(String));
            expect(docs.get("stockAlerts/other_user_p1_37")).toMatchObject({ status: "active" });

            // Notification ids carry a per-trigger suffix so a later restock
            // can't merge into an already-read notification; match by prefix.
            const stockAlertNotification = [...docs.entries()]
                .find(([key]) => key.startsWith("notifications/stock_alert_customer_user_p1_36"))?.[1];
            expect(stockAlertNotification).toMatchObject({
                userId: "customer_user",
                body: "Таны хүссэн бараа ирлээ",
                payload: expect.objectContaining({ deepLink: "reflex://product/p1", size: "36" }),
            });

            const { messaging } = await import("../src/firebase");
            const sendEachForMulticast = vi.mocked(messaging.sendEachForMulticast);
            expect(sendEachForMulticast).toHaveBeenCalledTimes(1);
            expect(sendEachForMulticast.mock.calls[0][0]).toMatchObject({
                tokens: ["fcm-token-1"],
                data: expect.objectContaining({ deepLink: "reflex://product/p1" }),
            });
        });

        it("still marks alerts triggered when messaging fails", async () => {
            messagingShouldFail = true;
            seedProduct("p1", { stock: { "36": 0 } });
            docs.set("stockAlerts/customer_user_p1_36", {
                userId: "customer_user",
                productId: "p1",
                size: "36",
                status: "active",
                triggeredAt: null,
                createdAt: "2026-01-02T00:00:00.000Z",
                updatedAt: "2026-01-02T00:00:00.000Z",
            });
            docs.set("deviceInstallations/inst1", {
                id: "inst1",
                userId: "customer_user",
                token: "fcm-token-1",
                platform: "android",
                appId: "mn.reflex",
                isActive: true,
                updatedAt: "2026-01-02T00:00:00.000Z",
            });

            const response = await app.inject({
                method: "PUT",
                url: "/v1/admin/products/p1",
                headers: {
                    authorization: "Bearer admin-token",
                    "content-type": "application/json",
                    "idempotency-key": "restock-p1-push-fails",
                },
                payload: adminProductBody({ stock: { "36": 3 }, sizes: ["36"], expectedStock: { "36": 0 } }),
            });

            expect(response.statusCode).toBe(200);
            expect(docs.get("stockAlerts/customer_user_p1_36")).toMatchObject({ status: "triggered" });
        });
    });

    describe("product stock edits", () => {
        function putProduct(payload: Record<string, unknown>, key: string) {
            return app.inject({
                method: "PUT",
                url: "/v1/admin/products/p1",
                headers: {
                    authorization: "Bearer admin-token",
                    "content-type": "application/json",
                    "idempotency-key": key,
                },
                payload,
            });
        }

        it("keeps sales made while the form was open and applies only the admin's change", async () => {
            // The form loaded M=5, then a sale took the server to M=4.
            const loaded = { M: 5, L: 1, XL: 3 };
            seedProduct("p1", { sizes: ["M", "L", "XL"], stock: { M: 4, L: 1, XL: 3 } });

            // A metadata-only save (stock untouched in the form) keeps the sale.
            const untouched = await putProduct(adminProductBody({
                sizes: ["M", "L", "XL"],
                stock: loaded,
                expectedStock: loaded,
            }), "stock-untouched");
            expect(untouched.statusCode).toBe(200);
            expect(docs.get("products/p1")?.stock).toEqual({ M: 4, L: 1, XL: 3 });
            expect(docs.get("products/p1")).not.toHaveProperty("expectedStock");

            // The admin adds one M and removes XL in the same stale form: the
            // change lands on top of the sale and the XL stock key is gone.
            const edited = await putProduct(adminProductBody({
                sizes: ["M", "L"],
                stock: { M: 6, L: 1 },
                expectedStock: loaded,
            }), "stock-plus-one");
            expect(edited.statusCode).toBe(200);
            expect(edited.json()).toMatchObject({ stock: { M: 5, L: 1 } });
            expect(docs.get("products/p1")?.stock).toEqual({ M: 5, L: 1 });
        });

        it("does not recreate a deleted product from a stale form", async () => {
            const response = await putProduct(adminProductBody({ expectedStock: { "36": 0, "37": 2 } }), "stock-deleted");
            expect(response.statusCode).toBe(404);
            expect(docs.has("products/p1")).toBe(false);
        });
    });

    describe("clearable admin fields", () => {
        function adminPut(url: string, payload: Record<string, unknown>, key: string) {
            return app.inject({
                method: "PUT",
                url,
                headers: {
                    authorization: "Bearer admin-token",
                    "content-type": "application/json",
                    "idempotency-key": key,
                },
                payload,
            });
        }

        it("ends a sale on explicit null and keeps it when the key is missing", async () => {
            seedProduct("p1", { salePrice: 80000, externalUrl: "https://shop.test/p1", stock: { "36": 0, "37": 2 } });

            const kept = await adminPut("/v1/admin/products/p1", adminProductBody(), "sale-keep");
            expect(kept.statusCode).toBe(200);
            expect(kept.json()).toMatchObject({ salePrice: 80000, categoryId: "shoes", externalUrl: "https://shop.test/p1" });

            const cleared = await adminPut("/v1/admin/products/p1", adminProductBody({
                salePrice: null,
                categoryId: null,
                externalUrl: null,
            }), "sale-clear");
            expect(cleared.statusCode).toBe(200);

            const detail = await app.inject({ method: "GET", url: "/v1/catalog/products/p1" });
            expect(detail.json()).toMatchObject({ salePrice: null, categoryId: null, externalUrl: null });
        });

        it("rejects a createOnly category save when the id is taken", async () => {
            docs.set("categories/shoes", {
                name: "Shoes",
                icon: "shoe",
                sortOrder: 0,
                createdAt: "2026-01-01T00:00:00.000Z",
                updatedAt: "2026-01-01T00:00:00.000Z",
            });

            const taken = await adminPut("/v1/admin/categories/shoes", { name: "Boots", sortOrder: 3, createOnly: true }, "category-taken");
            expect(taken.statusCode).toBe(409);
            expect(taken.json()).toMatchObject({ code: "category_exists" });
            expect(docs.get("categories/shoes")).toMatchObject({ name: "Shoes", sortOrder: 0 });

            const created = await adminPut("/v1/admin/categories/boots", { name: "Boots", sortOrder: 3, createOnly: true }, "category-new");
            expect(created.statusCode).toBe(200);
            expect(created.json()).toMatchObject({ id: "boots", name: "Boots" });
            expect(docs.get("categories/boots")).not.toHaveProperty("createOnly");
        });

        it("clears a category icon on explicit null", async () => {
            docs.set("categories/shoes", {
                name: "Shoes",
                icon: "shoe",
                sortOrder: 0,
                createdAt: "2026-01-01T00:00:00.000Z",
                updatedAt: "2026-01-01T00:00:00.000Z",
            });

            const kept = await adminPut("/v1/admin/categories/shoes", { name: "Shoes", sortOrder: 0 }, "icon-keep");
            expect(kept.json()).toMatchObject({ icon: "shoe" });

            const cleared = await adminPut("/v1/admin/categories/shoes", { name: "Shoes", icon: null, sortOrder: 0 }, "icon-clear");
            expect(cleared.statusCode).toBe(200);
            expect(cleared.json()).toMatchObject({ icon: null });
        });
    });

    describe("home config (campaign + takeover)", () => {
        const campaignBody = {
            title: "Autumn drop",
            kicker: "New in",
            imageUrl: "https://cdn.test/campaign.jpg",
            videoUrl: "https://cdn.test/campaign.mp4",
            deepLink: "reflex://campaign/autumn",
        };
        const takeoverBody = {
            active: true,
            title: "Black Friday",
            subtitle: "Up to 50% off",
            imageUrl: "https://cdn.test/takeover.jpg",
            videoUrl: "https://cdn.test/takeover.mp4",
            deepLink: null,
            endsAt: "2030-01-01T00:00:00.000Z",
        };

        function putHomeConfig(payload: Record<string, unknown>, token = "admin-token", key = "home-config-1") {
            return app.inject({
                method: "PUT",
                url: "/v1/admin/home-config",
                headers: {
                    authorization: `Bearer ${token}`,
                    "content-type": "application/json",
                    "idempotency-key": key,
                },
                payload,
            });
        }

        it("serves the stored campaign and takeover on the customer home payload", async () => {
            const saved = await putHomeConfig({ campaign: campaignBody, takeover: takeoverBody });
            expect(saved.statusCode).toBe(200);
            expect(saved.json()).toEqual({ campaign: campaignBody, takeover: takeoverBody, live: null });

            const home = await app.inject({ method: "GET", url: "/v1/catalog/home" });
            expect(home.statusCode).toBe(200);
            const payload = home.json() as { campaign: unknown; takeover: unknown };
            expect(payload.campaign).toEqual(campaignBody);
            expect(payload.takeover).toEqual(takeoverBody);
        });

        it("hands out CDN photo links for bucket photos and leaves videos and foreign hosts alone", async () => {
            const storageUrl = (path: string) =>
                `https://firebasestorage.googleapis.com/v0/b/test-bucket/o/${encodeURIComponent(path)}?alt=media&token=t`;
            seedProduct("cdn1", {
                featured: true,
                images: [
                    { url: storageUrl("products/p.jpg"), thumbnailUrl: storageUrl("products/thumbs/p.jpg"), isVideo: false, sortOrder: 0 },
                    { url: storageUrl("products/p.mp4"), isVideo: true, sortOrder: 1 },
                    { url: "https://other.test/x.jpg", isVideo: false, sortOrder: 2 },
                ],
            });
            docs.set("appSettings/home", {
                homeCampaign: { ...campaignBody, imageUrl: storageUrl("campaigns/c.jpg") },
            });

            process.env.IMAGE_CDN_BASE_URL = "https://shop.web.app";
            try {
                const home = await app.inject({ method: "GET", url: "/v1/catalog/home" });
                expect(home.statusCode).toBe(200);
                const payload = home.json() as {
                    campaign: { imageUrl: string };
                    featuredProducts: Array<{ id: string; images: Array<{ url: string; thumbnailUrl: string | null }> }>;
                };
                expect(payload.campaign.imageUrl).toBe("https://shop.web.app/img/1200/campaigns/c.jpg");
                const images = payload.featuredProducts.find((product) => product.id === "cdn1")!.images;
                expect(images[0]).toMatchObject({
                    url: "https://shop.web.app/img/1200/products/p.jpg",
                    thumbnailUrl: "https://shop.web.app/img/600/products/p.jpg",
                });
                expect(images[1].url).toBe(storageUrl("products/p.mp4"));
                expect(images[2].url).toBe("https://other.test/x.jpg");
            } finally {
                delete process.env.IMAGE_CDN_BASE_URL;
            }
        });

        it("serves inactive or expired takeovers as null while admins see the raw value", async () => {
            docs.set("appSettings/home", {
                homeCampaign: null,
                homeTakeover: { ...takeoverBody, active: false },
            });

            const inactiveHome = await app.inject({ method: "GET", url: "/v1/catalog/home" });
            expect(inactiveHome.statusCode).toBe(200);
            expect((inactiveHome.json() as { takeover: unknown }).takeover).toBeNull();

            const adminView = await app.inject({
                method: "GET",
                url: "/v1/admin/home-config",
                headers: { authorization: "Bearer admin-token" },
            });
            expect(adminView.statusCode).toBe(200);
            expect(adminView.json()).toEqual({
                campaign: null,
                takeover: { ...takeoverBody, active: false },
                live: null,
            });

            docs.set("appSettings/home", {
                homeTakeover: { ...takeoverBody, endsAt: "2020-01-01T00:00:00.000Z" },
            });
            const { invalidateCatalogCache } = await import("../src/routes");
            invalidateCatalogCache();
            docs.delete("appSettings/catalogHomeSnapshot");

            const expiredHome = await app.inject({ method: "GET", url: "/v1/catalog/home" });
            expect(expiredHome.statusCode).toBe(200);
            expect((expiredHome.json() as { takeover: unknown }).takeover).toBeNull();
        });

        it("lets workers edit the home config and keeps customers out", async () => {
            verifiedTokens.set("staff-token", { uid: "staff_user", role: "staff" });

            const forbidden = await putHomeConfig({ campaign: null, takeover: null }, "customer-token", "forbidden-customer");
            expect(forbidden.statusCode).toBe(403);
            const forbiddenRead = await app.inject({
                method: "GET",
                url: "/v1/admin/home-config",
                headers: { authorization: "Bearer customer-token" },
            });
            expect(forbiddenRead.statusCode).toBe(403);

            const staffWrite = await putHomeConfig({ campaign: null, takeover: null }, "staff-token", "staff-home-config");
            expect(staffWrite.statusCode).toBe(200);

            const anonymous = await putHomeConfig({ campaign: null, takeover: null }, "missing-token");
            expect(anonymous.statusCode).toBe(401);
        });

        it("rejects malformed config bodies", async () => {
            const response = await putHomeConfig({
                campaign: { title: "", kicker: null, imageUrl: "not-a-url", deepLink: null },
                takeover: null,
            });
            expect(response.statusCode).toBe(400);

            const badVideo = await putHomeConfig({
                campaign: { ...campaignBody, videoUrl: "not-a-url" },
                takeover: null,
            }, "admin-token", "home-config-bad-video");
            expect(badVideo.statusCode).toBe(400);
        });

        it("treats videoUrl as key-optional on write but always serializes it", async () => {
            const { videoUrl: _campaignVideo, ...campaignWithoutVideo } = campaignBody;
            const { videoUrl: _takeoverVideo, ...takeoverWithoutVideo } = takeoverBody;

            const saved = await putHomeConfig(
                { campaign: campaignWithoutVideo, takeover: takeoverWithoutVideo },
                "admin-token",
                "home-config-no-video",
            );
            expect(saved.statusCode).toBe(200);
            expect(saved.json()).toEqual({
                campaign: { ...campaignWithoutVideo, videoUrl: null },
                takeover: { ...takeoverWithoutVideo, videoUrl: null },
                live: null,
            });

            const home = await app.inject({ method: "GET", url: "/v1/catalog/home" });
            expect(home.statusCode).toBe(200);
            const payload = home.json() as { campaign: { videoUrl: unknown }; takeover: { videoUrl: unknown } };
            expect(payload.campaign.videoUrl).toBeNull();
            expect(payload.takeover.videoUrl).toBeNull();
        });

        it("invalidates the cached home payload and persisted snapshot on write", async () => {
            const before = await app.inject({ method: "GET", url: "/v1/catalog/home" });
            expect(before.statusCode).toBe(200);
            expect((before.json() as { takeover: unknown }).takeover).toBeNull();
            // The first request persisted a fresh snapshot doc.
            expect(docs.has("appSettings/catalogHomeSnapshot")).toBe(true);

            const saved = await putHomeConfig({ campaign: null, takeover: takeoverBody }, "admin-token", "invalidate-1");
            expect(saved.statusCode).toBe(200);

            // The write must drop both the in-memory cache and the snapshot,
            // so the very next request already serves the new takeover.
            const after = await app.inject({ method: "GET", url: "/v1/catalog/home" });
            expect(after.statusCode).toBe(200);
            expect((after.json() as { takeover: unknown }).takeover).toEqual(takeoverBody);
        });

        it("still parses home snapshots persisted before the config fields existed", async () => {
            const now = Date.now();
            docs.set("appSettings/catalogHomeSnapshot", {
                payload: {
                    campaigns: [],
                    featuredProducts: [],
                    newArrivals: [],
                    saleProducts: [],
                    homeSections: [],
                    categories: [],
                    homeSettings: {},
                },
                savedAt: new Date(now).toISOString(),
                expiresAt: new Date(now + 60_000).toISOString(),
                staleUntil: new Date(now + 60 * 60_000).toISOString(),
            });
            // A product that only exists outside the snapshot proves the
            // response really came from the persisted snapshot.
            seedProduct("outside-snapshot");

            const response = await app.inject({ method: "GET", url: "/v1/catalog/home" });
            expect(response.statusCode).toBe(200);
            const payload = response.json() as {
                campaign: unknown;
                takeover: unknown;
                featuredProducts: unknown[];
            };
            expect(payload.campaign).toBeNull();
            expect(payload.takeover).toBeNull();
            expect(payload.featuredProducts).toEqual([]);
        });

        it("still parses home snapshots persisted before videoUrl existed", async () => {
            const now = Date.now();
            const legacyCampaign = {
                title: "Old drop",
                kicker: null,
                imageUrl: "https://cdn.test/old.jpg",
                deepLink: null,
            };
            const legacyProduct = {
                id: "snap-p1",
                name: "Snapshot product",
                description: "",
                price: 100000,
                salePrice: null,
                images: [],
                colors: [],
                sizes: [],
                stock: {},
                categoryId: null,
                featured: true,
                isNewArrival: false,
                status: "active",
                externalUrl: null,
                sortOrder: 0,
                createdAt: "2026-01-01T00:00:00.000Z",
                updatedAt: "2026-01-01T00:00:00.000Z",
            };
            docs.set("appSettings/catalogHomeSnapshot", {
                payload: {
                    campaigns: [],
                    featuredProducts: [legacyProduct],
                    newArrivals: [],
                    saleProducts: [],
                    homeSections: [],
                    categories: [],
                    homeSettings: {},
                    campaign: legacyCampaign,
                    takeover: null,
                },
                savedAt: new Date(now).toISOString(),
                expiresAt: new Date(now + 60_000).toISOString(),
                staleUntil: new Date(now + 60 * 60_000).toISOString(),
            });

            const response = await app.inject({ method: "GET", url: "/v1/catalog/home" });
            expect(response.statusCode).toBe(200);
            const payload = response.json() as {
                campaign: Record<string, unknown> | null;
                featuredProducts: Array<Record<string, unknown>>;
            };
            expect(payload.campaign).toEqual({ ...legacyCampaign, videoUrl: null });
            expect(payload.featuredProducts).toHaveLength(1);
            expect(payload.featuredProducts[0]).toMatchObject({
                id: "snap-p1",
                videoUrl: null,
                ratingAvg: null,
                ratingCount: 0,
            });
        });
    });

    describe("product videoUrl", () => {
        function putProduct(id: string, payload: Record<string, unknown>, key: string) {
            return app.inject({
                method: "PUT",
                url: `/v1/admin/products/${id}`,
                headers: {
                    authorization: "Bearer admin-token",
                    "content-type": "application/json",
                    "idempotency-key": key,
                },
                payload,
            });
        }

        it("round-trips videoUrl: set, serve on catalog and home embed, keep on absent, clear on null", async () => {
            const videoUrl = "https://cdn.test/pv1.mp4";
            seedProduct("pv1", adminProductBody());

            const created = await putProduct("pv1", adminProductBody({ featured: true, videoUrl }), "video-set");
            expect(created.statusCode).toBe(200);
            expect(created.json()).toMatchObject({ videoUrl });

            const detail = await app.inject({ method: "GET", url: "/v1/catalog/products/pv1" });
            expect(detail.statusCode).toBe(200);
            expect(detail.json()).toMatchObject({ videoUrl });

            const home = await app.inject({ method: "GET", url: "/v1/catalog/home" });
            expect(home.statusCode).toBe(200);
            const embedded = (home.json() as { featuredProducts: Array<{ id: string; videoUrl: unknown }> })
                .featuredProducts.find((product) => product.id === "pv1");
            expect(embedded).toMatchObject({ videoUrl });

            // Absent key on update leaves the stored video unchanged.
            const kept = await putProduct("pv1", adminProductBody({ featured: true }), "video-keep");
            expect(kept.statusCode).toBe(200);
            expect(kept.json()).toMatchObject({ videoUrl });

            // Explicit null clears it, on the doc and on the catalog DTO.
            const cleared = await putProduct("pv1", adminProductBody({ featured: true, videoUrl: null }), "video-clear");
            expect(cleared.statusCode).toBe(200);
            expect(cleared.json()).toMatchObject({ videoUrl: null });

            const detailAfterClear = await app.inject({ method: "GET", url: "/v1/catalog/products/pv1" });
            expect(detailAfterClear.statusCode).toBe(200);
            expect(detailAfterClear.json()).toMatchObject({ videoUrl: null });
        });

        it("rejects a non-URL videoUrl like the imageUrl fields", async () => {
            const response = await putProduct("pv1", adminProductBody({ videoUrl: "not-a-url" }), "video-invalid");
            expect(response.statusCode).toBe(400);
        });
    });

    describe("home config live (v2.3)", () => {
        const liveBody = {
            active: true,
            url: "https://www.facebook.com/reflex.example/live",
            title: "Шууд дамжуулалт",
        };

        function putHomeConfig(payload: Record<string, unknown>, key: string) {
            return app.inject({
                method: "PUT",
                url: "/v1/admin/home-config",
                headers: {
                    authorization: "Bearer admin-token",
                    "content-type": "application/json",
                    "idempotency-key": key,
                },
                payload,
            });
        }

        it("round-trips an active live config and serves it on the customer home payload", async () => {
            const saved = await putHomeConfig({ campaign: null, takeover: null, live: liveBody }, "live-set");
            expect(saved.statusCode).toBe(200);
            expect(saved.json()).toEqual({ campaign: null, takeover: null, live: liveBody });

            const home = await app.inject({ method: "GET", url: "/v1/catalog/home" });
            expect(home.statusCode).toBe(200);
            expect((home.json() as { live: unknown }).live).toEqual(liveBody);
        });

        it("serves an inactive live config as null while admins see the raw value", async () => {
            docs.set("appSettings/home", {
                homeLive: { ...liveBody, active: false },
            });

            const home = await app.inject({ method: "GET", url: "/v1/catalog/home" });
            expect(home.statusCode).toBe(200);
            expect((home.json() as { live: unknown }).live).toBeNull();

            const adminView = await app.inject({
                method: "GET",
                url: "/v1/admin/home-config",
                headers: { authorization: "Bearer admin-token" },
            });
            expect(adminView.statusCode).toBe(200);
            expect(adminView.json()).toEqual({
                campaign: null,
                takeover: null,
                live: { ...liveBody, active: false },
            });
        });

        it("requires an https URL only while live is active", async () => {
            const httpUrl = await putHomeConfig({
                campaign: null,
                takeover: null,
                live: { ...liveBody, url: "http://facebook.com/reflex" },
            }, "live-http");
            expect(httpUrl.statusCode).toBe(400);

            const notAUrl = await putHomeConfig({
                campaign: null,
                takeover: null,
                live: { ...liveBody, url: "reflex live" },
            }, "live-not-url");
            expect(notAUrl.statusCode).toBe(400);

            // Switched off, the URL may be anything (including empty) so the
            // admin can stage the config before going live.
            const inactive = await putHomeConfig({
                campaign: null,
                takeover: null,
                live: { active: false, url: "", title: null },
            }, "live-inactive-empty");
            expect(inactive.statusCode).toBe(200);
            expect((inactive.json() as { live: unknown }).live).toEqual({ active: false, url: "", title: null });
        });

        it("keeps the stored live config when an older admin app omits the key", async () => {
            docs.set("appSettings/home", { homeLive: liveBody });

            const saved = await putHomeConfig({ campaign: null, takeover: null }, "live-legacy-put");
            expect(saved.statusCode).toBe(200);
            expect((saved.json() as { live: unknown }).live).toEqual(liveBody);
            expect(docs.get("appSettings/home")?.homeLive).toEqual(liveBody);
        });
    });

    describe("product preorder (v2.3)", () => {
        const preorder = { etaMinDays: 14, etaMaxDays: 21 };

        function putProduct(id: string, payload: Record<string, unknown>, key: string) {
            return app.inject({
                method: "PUT",
                url: `/v1/admin/products/${id}`,
                headers: {
                    authorization: "Bearer admin-token",
                    "content-type": "application/json",
                    "idempotency-key": key,
                },
                payload,
            });
        }

        it("round-trips preorder: set, serve on catalog and home embed, keep on absent, clear on null", async () => {
            seedProduct("pp1", adminProductBody());
            const created = await putProduct("pp1", adminProductBody({ featured: true, preorder }), "preorder-set");
            expect(created.statusCode).toBe(200);
            expect(created.json()).toMatchObject({ preorder });

            const detail = await app.inject({ method: "GET", url: "/v1/catalog/products/pp1" });
            expect(detail.statusCode).toBe(200);
            expect(detail.json()).toMatchObject({ preorder });

            const list = await app.inject({ method: "GET", url: "/v1/catalog/products" });
            expect(list.statusCode).toBe(200);
            const listed = (list.json() as Array<{ id: string; preorder: unknown }>).find((entry) => entry.id === "pp1");
            expect(listed).toMatchObject({ preorder });

            const home = await app.inject({ method: "GET", url: "/v1/catalog/home" });
            expect(home.statusCode).toBe(200);
            const embedded = (home.json() as { featuredProducts: Array<{ id: string; preorder: unknown }> })
                .featuredProducts.find((product) => product.id === "pp1");
            expect(embedded).toMatchObject({ preorder });

            // Absent key on update leaves the stored preorder unchanged.
            const kept = await putProduct("pp1", adminProductBody({ featured: true }), "preorder-keep");
            expect(kept.statusCode).toBe(200);
            expect(kept.json()).toMatchObject({ preorder });

            // Explicit null clears it back to a normal product.
            const cleared = await putProduct("pp1", adminProductBody({ featured: true, preorder: null }), "preorder-clear");
            expect(cleared.statusCode).toBe(200);
            expect(cleared.json()).toMatchObject({ preorder: null });
        });

        it("rejects invalid ETA windows", async () => {
            const inverted = await putProduct("pp1", adminProductBody({
                preorder: { etaMinDays: 21, etaMaxDays: 14 },
            }), "preorder-inverted");
            expect(inverted.statusCode).toBe(400);

            const zero = await putProduct("pp1", adminProductBody({
                preorder: { etaMinDays: 0, etaMaxDays: 21 },
            }), "preorder-zero");
            expect(zero.statusCode).toBe(400);
        });

        it("snapshots the preorder flag onto order items at checkout", async () => {
            seedProduct("pp1", { preorder, stock: { "36": 2 } });
            seedProduct("pn1", { stock: { "36": 2 } });
            docs.set("users/customer_user", { phone: "99112233" });

            const response = await app.inject({
                method: "POST",
                url: "/v1/orders/pickup",
                headers: {
                    authorization: "Bearer customer-token",
                    "content-type": "application/json",
                    "idempotency-key": "pickup-preorder-1",
                },
                payload: {
                    items: [
                        { productId: "pp1", size: "36", quantity: 1 },
                        { productId: "pn1", size: "36", quantity: 1 },
                    ],
                },
            });

            expect(response.statusCode).toBe(200);
            const order = response.json() as { id: string; items: Array<{ productId: string; preorder: boolean }> };
            expect(order.items.find((item) => item.productId === "pp1")).toMatchObject({ preorder: true });
            expect(order.items.find((item) => item.productId === "pn1")).toMatchObject({ preorder: false });

            const storedItems = docs.get(`orders/${order.id}`)?.items as Array<{ productId: string; preorder: boolean }>;
            expect(storedItems.find((item) => item.productId === "pp1")?.preorder).toBe(true);
            expect(storedItems.find((item) => item.productId === "pn1")?.preorder).toBe(false);
        });
    });

    describe("preorder order timeline (v2.3)", () => {
        const preorderItem = {
            productId: "pp1",
            productName: "Урт платье",
            productImageUrl: null,
            size: "M",
            unitPrice: 95000,
            quantity: 1,
            preorder: true,
        };

        function fetchTimeline(orderId: string) {
            return app.inject({
                method: "GET",
                url: `/v1/orders/${orderId}/timeline`,
                headers: { authorization: "Bearer customer-token" },
            });
        }

        it("inserts a pending awaiting_stock stage after payment for preorder orders", async () => {
            seedOrder("o1", { status: "confirmed", paymentStatus: "paid", items: [preorderItem] });
            seedOrderEvent("e1", "o1", "checkout_created", "2026-01-01T00:00:00.000Z");
            seedOrderEvent("e2", "o1", "payment_paid", "2026-01-01T01:00:00.000Z", { paidAmount: 95000 });

            const response = await fetchTimeline("o1");
            expect(response.statusCode).toBe(200);
            expect(response.json()).toEqual({
                orderId: "o1",
                status: "confirmed",
                steps: [
                    { type: "created", at: "2026-01-01T00:00:00.000Z", done: true },
                    { type: "paid", at: "2026-01-01T01:00:00.000Z", done: true },
                    { type: "confirmed", at: null, done: true },
                    { type: "awaiting_stock", at: null, done: false },
                    { type: "shipped", at: null, done: false },
                    { type: "delivered", at: null, done: false },
                ],
            });
        });

        it("completes awaiting_stock when the admin moves the order to processing", async () => {
            seedOrder("o1", { status: "processing", paymentStatus: "paid", items: [preorderItem] });
            seedOrderEvent("e1", "o1", "checkout_created", "2026-01-01T00:00:00.000Z");
            seedOrderEvent("e2", "o1", "payment_paid", "2026-01-01T01:00:00.000Z", { paidAmount: 95000 });
            seedOrderEvent("e3", "o1", "order_status_updated", "2026-01-15T00:00:00.000Z", { status: "processing" });

            const response = await fetchTimeline("o1");
            expect(response.statusCode).toBe(200);
            const steps = (response.json() as { steps: Array<{ type: string; at: string | null; done: boolean }> }).steps;
            expect(steps.find((step) => step.type === "awaiting_stock")).toEqual({
                type: "awaiting_stock",
                at: "2026-01-15T00:00:00.000Z",
                done: true,
            });
            expect(steps.find((step) => step.type === "shipped")).toMatchObject({ done: false });
        });

        it("marks awaiting_stock done through the implied-progress rule once shipped", async () => {
            seedOrder("o1", { status: "shipped", paymentStatus: "paid", items: [preorderItem] });
            seedOrderEvent("e1", "o1", "checkout_created", "2026-01-01T00:00:00.000Z");

            const response = await fetchTimeline("o1");
            expect(response.statusCode).toBe(200);
            const steps = (response.json() as { steps: Array<{ type: string; done: boolean }> }).steps;
            expect(steps.map((step) => [step.type, step.done])).toEqual([
                ["created", true],
                ["paid", true],
                ["confirmed", true],
                ["awaiting_stock", true],
                ["shipped", true],
                ["delivered", false],
            ]);
        });

        it("keeps the awaiting_stock stage out of normal order timelines", async () => {
            seedOrder("o1", {
                status: "processing",
                paymentStatus: "paid",
                items: [{ ...preorderItem, preorder: false }],
            });
            seedOrderEvent("e1", "o1", "order_status_updated", "2026-01-02T00:00:00.000Z", { status: "processing" });

            const response = await fetchTimeline("o1");
            expect(response.statusCode).toBe(200);
            const steps = (response.json() as { steps: Array<{ type: string }> }).steps;
            expect(steps.map((step) => step.type)).toEqual([
                "created", "paid", "confirmed", "shipped", "delivered",
            ]);
        });
    });
});
