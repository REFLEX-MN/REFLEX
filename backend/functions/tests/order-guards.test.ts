import { afterAll, beforeAll, beforeEach, describe, expect, it, vi } from "vitest";
import type { FastifyInstance } from "fastify";
import { FieldValue } from "firebase-admin/firestore";

type StoredDoc = Record<string, unknown>;
type StoredEntry = {
    data: StoredDoc;
    version: number;
};

const docs = new Map<string, StoredEntry>();
const customClaims = new Map<string, Record<string, unknown>>();
const verifiedTokens = new Map<string, {
    uid: string;
    role?: string;
    phone_number?: string;
    email?: string;
}>();

let generatedIdCounter = 0;
let timestampCounter = 0;
let commitGate: Promise<void> | null = null;
let releaseCommitGate: (() => void) | null = null;
let notifyCommitGateBlocked: (() => void) | null = null;
let duplicateReviewQueryGate: {
    count: number;
    promise: Promise<void>;
    release: () => void;
} | null = null;
let docReadGate: {
    collection: string;
    id: string;
    count: number;
    promise: Promise<void>;
    release: () => void;
} | null = null;
const unpaidQPayCheckResponse = {
    count: 0,
    rows: [] as Array<{ payment_status: string }>,
    paid_amount: null as number | null,
};
let qpayPaymentCheckResponse = unpaidQPayCheckResponse;
const failedQPayInvoiceIds = new Set<string>();
const checkedQPayInvoiceIds: string[] = [];
// Invoices QPay no longer knows (payment/check answers 404).
const missingQPayInvoiceIds = new Set<string>();
// Invoices that get paid while we delete them (the cancel race).
const paidDuringDeleteInvoiceIds = new Set<string>();
const deletedQPayInvoiceIds: string[] = [];
// When set, the next QPay call to this endpoint waits (to hold a checkout mid-way).
let qpayCallGate: { endpoint: "/invoice" | "/payment/check"; reached: () => void; release: Promise<void> } | null = null;
// Invoices whose next payment/check fails once.
const failOnceQPayInvoiceIds = new Set<string>();
// Invoices that QPay forgets on DELETE, with the next check failing once.
const forgetOnDeleteInvoiceIds = new Set<string>();

function holdQPayCall(endpoint: "/invoice" | "/payment/check") {
    let reached!: () => void;
    let release!: () => void;
    const reachedPromise = new Promise<void>((resolve) => { reached = resolve; });
    qpayCallGate = { endpoint, reached, release: new Promise<void>((resolve) => { release = resolve; }) };
    return { reached: reachedPromise, release };
}

async function passQPayCallGate(endpoint: string) {
    if (qpayCallGate?.endpoint !== endpoint) return;
    const gate = qpayCallGate;
    qpayCallGate = null;
    gate.reached();
    await gate.release;
}
// Invoices whose DELETE fails at QPay.
const failedDeleteInvoiceIds = new Set<string>();

function markQPayInvoicePaid(paidAmount: number) {
    qpayPaymentCheckResponse = {
        count: 1,
        rows: [{ payment_status: "PAID" }],
        paid_amount: paidAmount,
    };
}

function seedReleaseOrder(orderId: string, overrides: StoredDoc = {}, paidAmount = 25000) {
    const productId = `product_${orderId}`;
    const invoiceId = `invoice_${orderId}`;
    const paymentStatus = overrides.paymentStatus ?? "paid";
    setStoredDoc("products", productId, {
        id: productId,
        name: "Release test product",
        status: "active",
        price: 25000,
        colors: ["black", "red"],
        sizes: ["M"],
        stock: { M: 3 },
        images: [],
        createdAt: nextTimestamp(),
        updatedAt: nextTimestamp(),
    });
    setStoredDoc("orders", orderId, {
        id: orderId,
        userId: "customer_one",
        phone: "+97699112233",
        items: [{ productId, productName: "Release test product", size: "M", quantity: 1, unitPrice: 25000 }],
        deliveryOption: "pickup",
        deliveryAddress: null,
        notes: null,
        subtotal: 25000,
        deliveryFee: 0,
        total: 25000,
        status: "confirmed",
        paymentStatus,
        paymentMethod: "qpay",
        inventoryReserved: true,
        paymentSession: {
            provider: "qpay",
            status: paymentStatus,
            invoiceId,
            paidAmount: paymentStatus === "paid" ? paidAmount : null,
            deepLinks: [],
            expiresAt: new Date(Date.now() + 60000).toISOString(),
            updatedAt: nextTimestamp(),
        },
        createdAt: nextTimestamp(),
        updatedAt: nextTimestamp(),
        ...overrides,
    });
    setStoredDoc("payments", orderId, {
        orderId,
        provider: "qpay",
        status: paymentStatus,
        invoiceId,
        amount: 25000,
        paidAmount: paymentStatus === "paid" ? paidAmount : null,
        createdAt: nextTimestamp(),
        updatedAt: nextTimestamp(),
    });
    return { orderId, productId, invoiceId };
}

const fetchMock = vi.fn(async (input: string | URL | Request, init?: RequestInit) => {
    const url = typeof input === "string"
        ? input
        : input instanceof URL
            ? input.toString()
            : input.url;

    if (url.endsWith("/auth/token")) {
        return {
            ok: true,
            status: 200,
            json: async () => ({
                access_token: "qpay-test-access-token",
                expires_in: 3600,
            }),
        };
    }

    if (url.endsWith("/invoice")) {
        await passQPayCallGate("/invoice");
        return {
            ok: true,
            status: 200,
            json: async () => ({
                invoice_id: `invoice_${generatedIdCounter + 1}`,
                qr_text: "test-qr-text",
                qr_image: null,
                urls: [],
            }),
        };
    }

    if (url.endsWith("/payment/check")) {
        const body = JSON.parse(String(init?.body)) as { object_id: string };
        checkedQPayInvoiceIds.push(body.object_id);
        await passQPayCallGate("/payment/check");
        if (failOnceQPayInvoiceIds.delete(body.object_id)) {
            throw new Error("QPay invoice check failed once");
        }
        if (failedQPayInvoiceIds.has(body.object_id)) {
            throw new Error("QPay invoice check failed");
        }
        if (missingQPayInvoiceIds.has(body.object_id)) {
            return {
                ok: false,
                status: 404,
                text: async () => JSON.stringify({ error: "INVOICE_NOTFOUND" }),
                json: async () => ({ error: "INVOICE_NOTFOUND" }),
            };
        }
        return {
            ok: true,
            status: 200,
            json: async () => clone(qpayPaymentCheckResponse),
        };
    }

    if (url.includes("/invoice/")) {
        if (init?.method === "DELETE") {
            const invoiceId = decodeURIComponent(url.slice(url.lastIndexOf("/") + 1));
            if (failedDeleteInvoiceIds.has(invoiceId) && paidDuringDeleteInvoiceIds.has(invoiceId)) {
                markQPayInvoicePaid(25000);
                return { ok: false, status: 400, json: async () => ({ error: "INVOICE_PAID" }) };
            }
            if (failedDeleteInvoiceIds.has(invoiceId)) {
                return { ok: false, status: 500, text: async () => "boom", json: async () => ({}) };
            }
            deletedQPayInvoiceIds.push(invoiceId);
            if (forgetOnDeleteInvoiceIds.has(invoiceId)) {
                missingQPayInvoiceIds.add(invoiceId);
                failOnceQPayInvoiceIds.add(invoiceId);
            }
            if (paidDuringDeleteInvoiceIds.has(invoiceId)) {
                markQPayInvoicePaid(25000);
            }
        }
        return {
            ok: true,
            status: 200,
            json: async () => ({}),
        };
    }

    throw new Error(`Unexpected fetch call: ${url}`);
});

vi.stubGlobal("fetch", fetchMock);

function clone<T>(value: T): T {
    return JSON.parse(JSON.stringify(value)) as T;
}

function nextTimestamp() {
    const base = Date.parse("2025-01-01T00:00:00.000Z");
    return new Date(base + (timestampCounter++ * 1000)).toISOString();
}

function normalizeValue(value: unknown): unknown {
    if (value instanceof Date) {
        return value.toISOString();
    }
    if (value instanceof FieldValue || value?.constructor?.name === "ServerTimestampTransform") {
        return nextTimestamp();
    }
    if (Array.isArray(value)) {
        return value.map((entry) => normalizeValue(entry));
    }
    if (value && typeof value === "object") {
        return Object.entries(value as Record<string, unknown>).reduce<Record<string, unknown>>((acc, [key, entry]) => {
            acc[key] = normalizeValue(entry);
            return acc;
        }, {});
    }
    return value;
}

function mergeDocs(existing: StoredDoc | undefined, incoming: StoredDoc) {
    return {
        ...(existing || {}),
        ...incoming,
    };
}

function docKey(collection: string, id: string) {
    return `${collection}/${id}`;
}

function getStoredDoc(collection: string, id: string) {
    return docs.get(docKey(collection, id));
}

function setStoredDoc(collection: string, id: string, payload: StoredDoc, options?: { merge?: boolean }) {
    const key = docKey(collection, id);
    const normalizedPayload = normalizeValue(payload) as StoredDoc;
    const existing = docs.get(key);
    docs.set(key, {
        data: options?.merge ? mergeDocs(existing?.data, normalizedPayload) : normalizedPayload,
        version: (existing?.version || 0) + 1,
    });
}

function createStoredDoc(collection: string, id: string, payload: StoredDoc) {
    const existing = docs.get(docKey(collection, id));
    if (existing) {
        throw { code: "already-exists" };
    }
    setStoredDoc(collection, id, payload);
}

function makeDocRef(collection: string, id: string) {
    return {
        __kind: "docRef" as const,
        collection,
        id,
        path: docKey(collection, id),
        async get() {
            if (docReadGate && collection === docReadGate.collection && id === docReadGate.id) {
                docReadGate.count += 1;
                if (docReadGate.count >= 2) {
                    docReadGate.release();
                    docReadGate = null;
                } else {
                    await docReadGate.promise;
                }
            }
            return makeSnapshot(collection, id);
        },
        async set(payload: StoredDoc, options?: { merge?: boolean }) {
            setStoredDoc(collection, id, payload, options);
        },
        async create(payload: StoredDoc) {
            createStoredDoc(collection, id, payload);
        },
    };
}

function makeSnapshot(collection: string, id: string) {
    const stored = getStoredDoc(collection, id);
    return {
        id,
        exists: stored != null,
        data: () => (stored ? clone(stored.data) : undefined),
        get: (field: string) => stored?.data[field],
        ref: makeDocRef(collection, id),
    };
}

function matchesFilters(data: StoredDoc, filters: Array<{ field: string; op: string; value: unknown }>) {
    return filters.every((filter) => {
        const actual = data[filter.field];
        if (filter.op === "==") {
            return actual === filter.value;
        }
        if (filter.op === "<=") return String(actual) <= String(filter.value);
        if (filter.op === "in") {
            return Array.isArray(filter.value) && filter.value.includes(actual);
        }
        throw new Error(`Unsupported filter op: ${filter.op}`);
    });
}

function listCollectionDocs(collection: string) {
    return Array.from(docs.entries())
        .filter(([key]) => key.startsWith(`${collection}/`) && !key.slice(collection.length + 1).includes("/"))
        .map(([key, entry]) => ({
            id: key.slice(collection.length + 1),
            data: clone(entry.data),
            version: entry.version,
        }));
}

function makeQuery(collection: string, state?: {
    filters?: Array<{ field: string; op: string; value: unknown }>;
    limit?: number;
    afterId?: string;
    orderBy?: { field: string; direction: "asc" | "desc" };
}) {
    const nextState = {
        filters: state?.filters || [],
        limit: state?.limit,
        afterId: state?.afterId,
        orderBy: state?.orderBy,
    };

    return {
        __kind: "query" as const,
        collection,
        where(field: string, op: string, value: unknown) {
            return makeQuery(collection, {
                ...nextState,
                filters: [...nextState.filters, { field, op, value }],
            });
        },
        startAfter(doc: { id: string }) {
            return makeQuery(collection, { ...nextState, afterId: doc.id });
        },
        limit(limit: number) {
            return makeQuery(collection, {
                ...nextState,
                limit,
            });
        },
        orderBy(field: string, direction: "asc" | "desc" = "asc") {
            return makeQuery(collection, {
                ...nextState,
                orderBy: { field, direction },
            });
        },
        async get() {
            if (
                duplicateReviewQueryGate
                && collection === "reviews"
                && nextState.filters.some((filter) => filter.field === "productId")
                && nextState.filters.some((filter) => filter.field === "userId")
            ) {
                duplicateReviewQueryGate.count += 1;
                if (duplicateReviewQueryGate.count >= 2) {
                    duplicateReviewQueryGate.release();
                }
                await duplicateReviewQueryGate.promise;
            }
            let entries = listCollectionDocs(collection)
                .filter((entry) => matchesFilters(entry.data, nextState.filters))
                .map((entry) => makeSnapshot(collection, entry.id));

            if (nextState.orderBy) {
                const { field, direction } = nextState.orderBy;
                entries = entries.sort((left, right) => {
                    const leftValue = left.get(field);
                    const rightValue = right.get(field);
                    if (leftValue === rightValue) return 0;
                    if (leftValue == null) return direction === "asc" ? -1 : 1;
                    if (rightValue == null) return direction === "asc" ? 1 : -1;
                    return leftValue < rightValue
                        ? (direction === "asc" ? -1 : 1)
                        : (direction === "asc" ? 1 : -1);
                });
            }

            if (nextState.afterId) {
                entries = entries.slice(entries.findIndex((entry) => entry.id === nextState.afterId) + 1);
            }
            if (typeof nextState.limit === "number") {
                entries = entries.slice(0, nextState.limit);
            }

            return {
                docs: entries,
                empty: entries.length === 0,
                size: entries.length,
            };
        },
    };
}

let failNextDeliveryEvent = false;

function makeCollectionRef(collection: string) {
    return {
        doc(id: string) {
            return makeDocRef(collection, id);
        },
        where(field: string, op: string, value: unknown) {
            return makeQuery(collection).where(field, op, value);
        },
        orderBy(field: string, direction: "asc" | "desc" = "asc") {
            return makeQuery(collection).orderBy(field, direction);
        },
        limit(limit: number) {
            return makeQuery(collection).limit(limit);
        },
        async get() {
            return makeQuery(collection).get();
        },
        async add(payload: StoredDoc) {
            if (failNextDeliveryEvent && collection === "orderEvents" && payload.type === "delivery_status_reconciled") {
                failNextDeliveryEvent = false;
                throw new Error("Event store unavailable");
            }
            const id = `generated_${++generatedIdCounter}`;
            setStoredDoc(collection, id, payload);
            return makeDocRef(collection, id);
        },
    };
}

function currentVersion(path: string) {
    return docs.get(path)?.version || 0;
}

function holdTransactionCommits() {
    let resolveBlocked!: () => void;
    commitGate = new Promise<void>((resolve) => {
        releaseCommitGate = resolve;
    });
    const waitUntilBlocked = new Promise<void>((resolve) => {
        resolveBlocked = resolve;
    });
    notifyCommitGateBlocked = resolveBlocked;
    return { waitUntilBlocked };
}

async function releaseTransactionCommits() {
    releaseCommitGate?.();
    commitGate = null;
    releaseCommitGate = null;
    notifyCommitGateBlocked = null;
}

function holdDuplicateReviewQueries() {
    let release!: () => void;
    duplicateReviewQueryGate = {
        count: 0,
        promise: new Promise<void>((resolve) => {
            release = resolve;
        }),
        release,
    };
}

function holdDocReads(collection: string, id: string) {
    let release!: () => void;
    docReadGate = {
        collection,
        id,
        count: 0,
        promise: new Promise<void>((resolve) => {
            release = resolve;
        }),
        release,
    };
}

vi.mock("../src/firebase", () => ({
    auth: {
        verifyIdToken: vi.fn(async (token: string) => {
            const decoded = verifiedTokens.get(token);
            if (!decoded) {
                throw new Error("invalid token");
            }
            return decoded;
        }),
        getUser: vi.fn(async (uid: string) => ({
            uid,
            customClaims: clone(customClaims.get(uid) || {}),
        })),
        setCustomUserClaims: vi.fn(async (uid: string, claims: Record<string, unknown>) => {
            customClaims.set(uid, clone(claims));
        }),
        revokeRefreshTokens: vi.fn(async () => undefined),
        deleteUser: vi.fn(async () => undefined),
    },
    appCheck: {
        verifyToken: vi.fn(),
    },
    storage: {},
    messaging: {
        sendEachForMulticast: vi.fn(async () => ({
            successCount: 0,
            failureCount: 0,
            responses: [],
        })),
    },
    db: {
        settings: vi.fn(),
        collection(name: string) {
            return makeCollectionRef(name);
        },
        async getAll(...refs: Array<ReturnType<typeof makeDocRef>>) {
            return Promise.all(refs.map((ref) => ref.get()));
        },
        batch() {
            const writes: Array<() => void> = [];
            return {
                set(ref: ReturnType<typeof makeDocRef>, payload: StoredDoc, options?: { merge?: boolean }) {
                    writes.push(() => {
                        setStoredDoc(ref.collection, ref.id, payload, options);
                    });
                },
                delete(ref: ReturnType<typeof makeDocRef>) {
                    writes.push(() => {
                        docs.delete(docKey(ref.collection, ref.id));
                    });
                },
                async commit() {
                    writes.forEach((write) => write());
                },
            };
        },
        async runTransaction<T>(handler: (transaction: {
            get(target: ReturnType<typeof makeDocRef> | ReturnType<typeof makeQuery>): Promise<ReturnType<typeof makeSnapshot> | Awaited<ReturnType<ReturnType<typeof makeQuery>["get"]>>>;
            set(ref: ReturnType<typeof makeDocRef>, payload: StoredDoc, options?: { merge?: boolean }): void;
        }) => Promise<T>) {
            for (let attempt = 0; attempt < 5; attempt += 1) {
                const readVersions = new Map<string, number>();
                const writes: Array<{ ref: ReturnType<typeof makeDocRef>; payload: StoredDoc; options?: { merge?: boolean } }> = [];
                const transaction = {
                    async get(target: ReturnType<typeof makeDocRef> | ReturnType<typeof makeQuery>) {
                        if ((target as { __kind?: string }).__kind === "query") {
                            const snapshot = await (target as ReturnType<typeof makeQuery>).get();
                            snapshot.docs.forEach((doc) => {
                                readVersions.set(doc.ref.path, currentVersion(doc.ref.path));
                            });
                            return snapshot;
                        }

                        const ref = target as ReturnType<typeof makeDocRef>;
                        readVersions.set(ref.path, currentVersion(ref.path));
                        return ref.get();
                    },
                    set(ref: ReturnType<typeof makeDocRef>, payload: StoredDoc, options?: { merge?: boolean }) {
                        writes.push({ ref, payload, options });
                    },
                };

                const result = await handler(transaction);
                if (commitGate) {
                    notifyCommitGateBlocked?.();
                    await commitGate;
                }

                const hasConflict = Array.from(readVersions.entries()).some(([path, version]) => currentVersion(path) !== version);
                if (hasConflict) {
                    continue;
                }

                writes.forEach(({ ref, payload, options }) => {
                    setStoredDoc(ref.collection, ref.id, payload, options);
                });
                return result;
            }

            throw new Error("transaction_conflict");
        },
    },
}));

describe("order and bootstrap guards", () => {
    let app: FastifyInstance;

    it.each([
        { status: "processing" },
        { status: "cancelled" },
        { status: "processing", paymentStatus: "paid" },
        { status: "cancelled", paymentStatus: "paid" },
        { status: "cancelled", paymentStatus: "failed" },
        { status: "cancelled", paymentStatus: "pending" },
    ])("preserves a concurrent delivery during admin mutation %j", async (payload) => {
        const order = seedReleaseOrder("concurrent_delivery",
            payload.paymentStatus === "failed" || payload.paymentStatus === "pending"
                ? { paymentStatus: "awaiting_payment" } : {});
        const { waitUntilBlocked } = holdTransactionCommits();
        const pending = app.inject({
            method: "PATCH",
            url: `/v1/admin/orders/${order.orderId}/status`,
            headers: { authorization: "Bearer admin-token", "idempotency-key": "concurrent-delivery" },
            payload,
        });
        await waitUntilBlocked;
        setStoredDoc("orders", order.orderId, { status: "delivered", paymentStatus: "paid" }, { merge: true });
        await releaseTransactionCommits();
        const response = await pending;
        expect(response.statusCode).toBe(409);
        expect(response.json()).toMatchObject({ code: "order_status_terminal" });
        expect(getStoredDoc("orders", order.orderId)?.data).toMatchObject({ status: "delivered", paymentStatus: "paid" });
        expect(getStoredDoc("products", order.productId)?.data.stock).toEqual({ M: 3 });
    });

    it.each([
        { status: "shipped" },
        { status: "processing", deliveryJob: { handoff: { status: "in_transit" } } },
    ])("does not cancel or restock dispatched goods %j", async (overrides) => {
        const order = seedReleaseOrder("dispatched", overrides);
        const response = await app.inject({
            method: "PATCH",
            url: `/v1/admin/orders/${order.orderId}/status`,
            headers: { authorization: "Bearer admin-token", "idempotency-key": "dispatched" },
            payload: { status: "cancelled" },
        });
        expect(response.statusCode).toBe(409);
        expect(response.json()).toMatchObject({ code: "order_dispatched" });
        expect(getStoredDoc("products", order.productId)?.data.stock).toEqual({ M: 3 });
        expect(getStoredDoc("orders", order.orderId)?.data.status).toBe(overrides.status);
    });

    it("requires the web preorder receipt step before shipment", async () => {
        const order = seedReleaseOrder("preorder_web");
        const items = getStoredDoc("orders", order.orderId)!.data.items as StoredDoc[];
        setStoredDoc("orders", order.orderId, { items: [{ ...items[0], preorder: true }] }, { merge: true });
        const step = (from: string, status: string) => app.inject({
            method: "PATCH", url: `/v1/admin/orders/${order.orderId}/status`,
            headers: { authorization: "Bearer admin-token", "idempotency-key": from + "-" + status },
            payload: { status, expected: { status: from, paymentStatus: "paid" } },
        });
        expect((await step("confirmed", "shipped")).json().code).toBe("ub_arrival_required");
        expect((await step("confirmed", "processing")).statusCode).toBe(200);
        expect((await step("processing", "shipped")).statusCode).toBe(200);
    });

    it("rejects cancelling an order paid since the staff member viewed it", async () => {
        const order = seedReleaseOrder("already_paid");
        const response = await app.inject({
            method: "PATCH", url: `/v1/admin/orders/${order.orderId}/status`,
            headers: { authorization: "Bearer admin-token", "idempotency-key": "old-cancel" },
            payload: { status: "cancelled", expected: { status: "confirmed", paymentStatus: "pending" } },
        });
        expect(response.statusCode).toBe(409);
        expect(response.json().code).toBe("order_changed");
        expect(getStoredDoc("orders", order.orderId)?.data.status).toBe("confirmed");
        expect(getStoredDoc("products", order.productId)?.data.stock).toEqual({ M: 3 });
    });

    it("rechecks a web fulfillment step when a concurrent update is nonterminal", async () => {
        const order = seedReleaseOrder("staff_race");
        const { waitUntilBlocked } = holdTransactionCommits();
        const pending = app.inject({
            method: "PATCH", url: `/v1/admin/orders/${order.orderId}/status`,
            headers: { authorization: "Bearer admin-token", "idempotency-key": "stale-processing" },
            payload: { status: "processing", expected: { status: "confirmed", paymentStatus: "paid" } },
        });
        await waitUntilBlocked;
        setStoredDoc("orders", order.orderId, { status: "shipped" }, { merge: true });
        await releaseTransactionCommits();
        const response = await pending;
        expect(response.statusCode).toBe(409);
        expect(response.json().code).toBe("order_changed");
        expect(getStoredDoc("orders", order.orderId)?.data.status).toBe("shipped");
    });

    it("does not reopen a concurrent refund through an explicit paid admin mutation", async () => {
        const order = seedReleaseOrder("concurrent_refund");
        const { waitUntilBlocked } = holdTransactionCommits();
        const pending = app.inject({
            method: "PATCH",
            url: `/v1/admin/orders/${order.orderId}/status`,
            headers: { authorization: "Bearer admin-token", "idempotency-key": "concurrent-refund" },
            payload: { status: "confirmed", paymentStatus: "paid" },
        });
        await waitUntilBlocked;
        setStoredDoc("orders", order.orderId, { paymentStatus: "refunded" }, { merge: true });
        setStoredDoc("payments", order.orderId, { status: "refunded" }, { merge: true });
        await releaseTransactionCommits();
        expect((await pending).statusCode).toBe(409);
        expect(getStoredDoc("orders", order.orderId)?.data.paymentStatus).toBe("refunded");
        expect(getStoredDoc("payments", order.orderId)?.data.status).toBe("refunded");
    });

    it("does not cancel delivery completed during payment finalization", async () => {
        const order = seedReleaseOrder("finalize_delivery", { paymentStatus: "awaiting_payment", status: "pending" });
        markQPayInvoicePaid(25000);
        const { waitUntilBlocked } = holdTransactionCommits();
        const pending = app.inject({
            method: "PATCH",
            url: `/v1/admin/orders/${order.orderId}/status`,
            headers: { authorization: "Bearer admin-token", "idempotency-key": "finalize-delivery" },
            payload: { status: "cancelled", paymentStatus: "paid" },
        });
        await waitUntilBlocked;
        setStoredDoc("orders", order.orderId, { status: "delivered", paymentStatus: "paid" }, { merge: true });
        await releaseTransactionCommits();
        expect((await pending).statusCode).toBe(409);
        expect(getStoredDoc("orders", order.orderId)?.data.status).toBe("delivered");
        expect(getStoredDoc("products", order.productId)?.data.stock).toEqual({ M: 3 });
        expect(listCollectionDocs("orderEvents")).toHaveLength(0);
        expect(listCollectionDocs("notifications")).toHaveLength(0);
    });

    beforeAll(async () => {
        process.env.QPAY_WEBHOOK_SECRET = "qpay-test-secret";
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
        customClaims.clear();
        verifiedTokens.clear();
        generatedIdCounter = 0;
        timestampCounter = 0;
        qpayPaymentCheckResponse = unpaidQPayCheckResponse;
        failedQPayInvoiceIds.clear();
        checkedQPayInvoiceIds.length = 0;
        missingQPayInvoiceIds.clear();
        paidDuringDeleteInvoiceIds.clear();
        deletedQPayInvoiceIds.length = 0;
        failedDeleteInvoiceIds.clear();
        qpayCallGate = null;
        failOnceQPayInvoiceIds.clear();
        forgetOnDeleteInvoiceIds.clear();
        const { resetRateLimits } = await import("../src/lib/rate-limit");
        resetRateLimits();
        commitGate = null;
        releaseCommitGate = null;
        notifyCommitGateBlocked = null;
        duplicateReviewQueryGate = null;
        docReadGate = null;

        verifiedTokens.set("customer-one-token", {
            uid: "customer_one",
            role: "customer",
            phone_number: "+97699112233",
        });
        verifiedTokens.set("customer-two-token", {
            uid: "customer_two",
            role: "customer",
            phone_number: "+97699112234",
        });
        verifiedTokens.set("admin-token", {
            uid: "admin_user",
            role: "admin",
        });
        verifiedTokens.set("staff-token", {
            uid: "staff_user",
            role: "staff",
        });
        fetchMock.mockClear();
    });

    afterAll(async () => {
        delete process.env.QPAY_WEBHOOK_SECRET;
        delete process.env.QPAY_BASE_URL;
        delete process.env.QPAY_USERNAME;
        delete process.env.QPAY_PASSWORD;
        delete process.env.QPAY_INVOICE_CODE;
        vi.unstubAllGlobals();
        await app.close();
    });

    it("rejects qpay checkout when requested stock is unavailable", async () => {
        setStoredDoc("products", "product_1", {
            id: "product_1",
            name: "Mock Product",
            price: 25000,
            salePrice: null,
            status: "active",
            sizes: ["M"],
            stock: { M: 1 },
            images: [],
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });

        const response = await app.inject({
            method: "POST",
            url: "/v1/orders/checkout/qpay",
            headers: {
                authorization: "Bearer customer-one-token",
                "content-type": "application/json",
                "idempotency-key": "out-of-stock-checkout",
            },
            payload: {
                deliveryOption: "pickup",
                items: [
                    {
                        productId: "product_1",
                        size: "M",
                        quantity: 2,
                    },
                ],
            },
        });

        expect(response.statusCode).toBe(400);
        expect(response.json()).toMatchObject({
            code: "product_out_of_stock",
        });
        expect(listCollectionDocs("orders")).toHaveLength(0);
    });

    it("rate limits repeated checkout attempts from the same account", async () => {
        setStoredDoc("products", "product_1", {
            id: "product_1",
            name: "Mock Product",
            price: 25000,
            salePrice: null,
            status: "active",
            sizes: ["M"],
            stock: { M: 100 },
            images: [],
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });

        const checkout = () => app.inject({
            method: "POST",
            url: "/v1/orders/checkout/qpay",
            headers: {
                authorization: "Bearer customer-one-token",
                "content-type": "application/json",
                "idempotency-key": "rate-limit-checkout",
            },
            payload: {
                deliveryOption: "pickup",
                items: [
                    {
                        productId: "product_1",
                        size: "M",
                        quantity: 1,
                    },
                ],
            },
        });

        for (let attempt = 0; attempt < 5; attempt += 1) {
            const response = await checkout();
            expect(response.statusCode).toBe(200);
        }

        const limited = await checkout();
        expect(limited.statusCode).toBe(429);
        expect(limited.json()).toMatchObject({
            code: "rate_limited",
        });
    });

    it("reuses a pickup order after an interrupted idempotent request", async () => {
        setStoredDoc("products", "product_1", {
            id: "product_1",
            name: "Mock Product",
            price: 25000,
            salePrice: null,
            status: "active",
            sizes: ["M"],
            stock: { M: 2 },
            images: [],
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        const request = {
            method: "POST" as const,
            url: "/v1/orders/pickup",
            headers: {
                authorization: "Bearer customer-one-token",
                "content-type": "application/json",
                "idempotency-key": "pickup-recovery",
            },
            payload: {
                items: [{ productId: "product_1", size: "M", quantity: 1 }],
            },
        };

        const firstResponse = await app.inject(request);
        expect(firstResponse.statusCode).toBe(200);
        const firstOrder = firstResponse.json() as { id: string };

        const { hashValue } = await import("../src/lib/utils");
        const idempotencyId = `idempotency_${hashValue("checkout:pickup:customer_one:pickup-recovery")}`;
        const storedIdempotency = getStoredDoc("opsState", idempotencyId)?.data;
        expect(storedIdempotency?.operationId).toBe(firstOrder.id);
        setStoredDoc("opsState", idempotencyId, {
            ...storedIdempotency,
            status: "failed",
        });

        const retryResponse = await app.inject(request);
        expect(retryResponse.statusCode).toBe(200);
        expect(retryResponse.json()).toMatchObject({ id: firstOrder.id });
        expect(listCollectionDocs("orders")).toHaveLength(1);
        expect(getStoredDoc("products", "product_1")?.data.stock).toEqual({ M: 1 });
    });

    it("ignores a qpay webhook when the invoice is not verified paid", async () => {
        setStoredDoc("products", "product_1", {
            id: "product_1",
            name: "Mock Product",
            price: 25000,
            salePrice: null,
            status: "active",
            sizes: ["M"],
            stock: { M: 3 },
            images: [],
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("orders", "order_1", {
            id: "order_1",
            userId: "customer_one",
            phone: "+97699112233",
            items: [
                {
                    productId: "product_1",
                    productName: "Mock Product",
                    productImageUrl: null,
                    size: "M",
                    quantity: 1,
                    unitPrice: 25000,
                },
            ],
            deliveryOption: "pickup",
            deliveryAddress: null,
            notes: null,
            subtotal: 25000,
            deliveryFee: 0,
            total: 25000,
            status: "pending",
            paymentStatus: "awaiting_payment",
            paymentMethod: "qpay",
            paymentSession: {
                provider: "qpay",
                status: "awaiting_payment",
                invoiceId: "invoice_1",
                paidAmount: null,
                deepLinks: [],
                updatedAt: nextTimestamp(),
                expiresAt: nextTimestamp(),
            },
            inventoryReserved: true,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("payments", "order_1", {
            orderId: "order_1",
            provider: "qpay",
            status: "awaiting_payment",
            invoiceId: "invoice_1",
            amount: 25000,
            paidAmount: null,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });

        const response = await app.inject({
            method: "POST",
            url: "/v1/webhooks/qpay",
            headers: {
                "x-webhook-secret": "qpay-test-secret",
                "content-type": "application/json",
            },
            payload: {
                sender_invoice_no: "order_1",
                paid_amount: 25000,
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toEqual({
            received: true,
            orderId: "order_1",
            duplicate: false,
            status: "ignored",
        });
        expect(getStoredDoc("orders", "order_1")?.data.paymentStatus).toBe("awaiting_payment");
        expect(getStoredDoc("products", "product_1")?.data.stock).toEqual({ M: 3 });
    });

    it("does not fulfill a qpay order when the reported paid amount is too low", async () => {
        setStoredDoc("products", "product_1", {
            id: "product_1",
            name: "Mock Product",
            price: 25000,
            salePrice: null,
            status: "active",
            sizes: ["M"],
            stock: { M: 0 },
            images: [],
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("orders", "order_1", {
            id: "order_1",
            userId: "customer_one",
            phone: "+97699112233",
            items: [
                {
                    productId: "product_1",
                    productName: "Mock Product",
                    productImageUrl: null,
                    size: "M",
                    quantity: 1,
                    unitPrice: 25000,
                },
            ],
            deliveryOption: "pickup",
            deliveryAddress: null,
            notes: null,
            subtotal: 25000,
            deliveryFee: 0,
            total: 25000,
            status: "pending",
            paymentStatus: "awaiting_payment",
            paymentMethod: "qpay",
            paymentSession: {
                provider: "qpay",
                status: "awaiting_payment",
                invoiceId: "invoice_1",
                paidAmount: null,
                deepLinks: [],
                updatedAt: nextTimestamp(),
                expiresAt: nextTimestamp(),
            },
            inventoryReserved: true,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("payments", "order_1", {
            orderId: "order_1",
            provider: "qpay",
            status: "awaiting_payment",
            invoiceId: "invoice_1",
            amount: 25000,
            paidAmount: null,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        markQPayInvoicePaid(10000);

        const response = await app.inject({
            method: "POST",
            url: "/v1/webhooks/qpay",
            headers: {
                "x-webhook-secret": "qpay-test-secret",
                "content-type": "application/json",
            },
            payload: {
                sender_invoice_no: "order_1",
                paid_amount: 10000,
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toMatchObject({
            status: "ignored",
        });
        expect(getStoredDoc("orders", "order_1")?.data).toMatchObject({
            status: "pending",
            paymentStatus: "awaiting_payment",
            inventoryReserved: true,
        });
        expect(getStoredDoc("payments", "order_1")?.data.status).toBe("awaiting_payment");
        expect(getStoredDoc("products", "product_1")?.data.stock).toEqual({ M: 0 });

        const adminResponse = await app.inject({
            method: "PATCH",
            url: "/v1/admin/orders/order_1/status",
            headers: {
                authorization: "Bearer admin-token",
                "content-type": "application/json",
                "idempotency-key": "reject-underpaid-qpay-order",
            },
            payload: {
                status: "confirmed",
                paymentStatus: "paid",
            },
        });

        expect(adminResponse.statusCode).toBe(409);
        expect(adminResponse.json()).toMatchObject({ code: "payment_amount_mismatch" });
        expect(getStoredDoc("orders", "order_1")?.data.paymentStatus).toBe("awaiting_payment");
        expect(getStoredDoc("payments", "order_1")?.data.status).toBe("awaiting_payment");
    });

    it("rejects duplicate qpay cart lines before creating an orphaned invoice", async () => {
        setStoredDoc("products", "product_1", {
            id: "product_1",
            name: "Mock Product",
            price: 25000,
            salePrice: null,
            status: "active",
            sizes: ["M"],
            stock: { M: 1 },
            images: [],
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });

        const response = await app.inject({
            method: "POST",
            url: "/v1/orders/checkout/qpay",
            headers: {
                authorization: "Bearer customer-one-token",
                "content-type": "application/json",
                "idempotency-key": "duplicate-lines-checkout",
            },
            payload: {
                deliveryOption: "pickup",
                items: [
                    {
                        productId: "product_1",
                        size: "M",
                        quantity: 1,
                    },
                    {
                        productId: "product_1",
                        size: "M",
                        quantity: 1,
                    },
                ],
            },
        });

        expect(response.statusCode).toBe(400);
        expect(response.json()).toMatchObject({
            code: "product_out_of_stock",
        });
        expect(fetchMock).not.toHaveBeenCalled();
        expect(listCollectionDocs("orders")).toHaveLength(0);
        expect(listCollectionDocs("payments")).toHaveLength(0);
    });

    it("decrements product stock when a qpay order is finalized", async () => {
        setStoredDoc("products", "product_1", {
            id: "product_1",
            name: "Mock Product",
            price: 25000,
            salePrice: null,
            status: "active",
            sizes: ["M"],
            stock: { M: 3 },
            images: [],
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("orders", "order_1", {
            id: "order_1",
            userId: "customer_one",
            phone: "+97699112233",
            items: [
                {
                    productId: "product_1",
                    productName: "Mock Product",
                    productImageUrl: null,
                    size: "M",
                    quantity: 2,
                    unitPrice: 25000,
                },
            ],
            deliveryOption: "pickup",
            deliveryAddress: null,
            notes: null,
            subtotal: 50000,
            deliveryFee: 0,
            total: 50000,
            status: "pending",
            paymentStatus: "awaiting_payment",
            paymentMethod: "qpay",
            paymentSession: {
                provider: "qpay",
                status: "awaiting_payment",
                paidAmount: null,
                deepLinks: [],
                updatedAt: nextTimestamp(),
                expiresAt: nextTimestamp(),
            },
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("payments", "order_1", {
            orderId: "order_1",
            provider: "qpay",
            status: "awaiting_payment",
            invoiceId: "invoice_1",
            amount: 50000,
            paidAmount: null,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        markQPayInvoicePaid(50000);

        const response = await app.inject({
            method: "POST",
            url: "/v1/webhooks/qpay",
            headers: {
                "x-webhook-secret": "qpay-test-secret",
                "content-type": "application/json",
            },
            payload: {
                sender_invoice_no: "order_1",
                paid_amount: 50000,
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toEqual({
            received: true,
            orderId: "order_1",
            duplicate: false,
            status: "processed",
        });
        expect(getStoredDoc("products", "product_1")?.data.stock).toEqual({ M: 1 });
        expect(getStoredDoc("orders", "order_1")?.data.paymentStatus).toBe("paid");
        expect(getStoredDoc("orders", "order_1")?.data.status).toBe("confirmed");
    });

    it("creates admin notifications when a qpay order is paid", async () => {
        setStoredDoc("users", "admin_user", {
            id: "admin_user",
            role: "admin",
            phone: "+97699110000",
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("products", "product_1", {
            id: "product_1",
            name: "Mock Product",
            price: 25000,
            salePrice: null,
            status: "active",
            sizes: ["M"],
            stock: { M: 3 },
            images: [],
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("orders", "order_1", {
            id: "order_1",
            userId: "customer_one",
            phone: "+97699112233",
            items: [
                {
                    productId: "product_1",
                    productName: "Mock Product",
                    productImageUrl: null,
                    size: "M",
                    quantity: 1,
                    unitPrice: 25000,
                },
            ],
            deliveryOption: "pickup",
            deliveryAddress: null,
            notes: null,
            subtotal: 25000,
            deliveryFee: 0,
            total: 25000,
            status: "pending",
            paymentStatus: "awaiting_payment",
            paymentMethod: "qpay",
            paymentSession: {
                provider: "qpay",
                status: "awaiting_payment",
                invoiceId: "invoice_1",
                paidAmount: null,
                deepLinks: [],
                updatedAt: nextTimestamp(),
                expiresAt: nextTimestamp(),
            },
            inventoryReserved: true,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("payments", "order_1", {
            orderId: "order_1",
            provider: "qpay",
            status: "awaiting_payment",
            amount: 25000,
            paidAmount: null,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        markQPayInvoicePaid(25000);

        const response = await app.inject({
            method: "POST",
            url: "/v1/webhooks/qpay",
            headers: {
                "x-webhook-secret": "qpay-test-secret",
                "content-type": "application/json",
            },
            payload: {
                sender_invoice_no: "order_1",
                paid_amount: 25000,
            },
        });

        expect(response.statusCode).toBe(200);
        expect(getStoredDoc("notifications", "admin_new_order_order_1_admin_user")?.data).toMatchObject({
            userId: "admin_user",
            type: "system",
            title: "Шинэ захиалга",
            payload: {
                orderId: "order_1",
                target: "admin_orders",
                type: "admin_new_order",
            },
        });
    });

    it("delivers admin new order push to REFLEXAdmin device installations", async () => {
        const { messaging } = await import("../src/firebase");
        const sendEachForMulticast = vi.mocked(messaging.sendEachForMulticast);
        sendEachForMulticast.mockClear();
        sendEachForMulticast.mockImplementation(async (request: { tokens?: string[] }) => ({
            successCount: request.tokens?.length ?? 0,
            failureCount: 0,
            responses: (request.tokens ?? []).map(() => ({ success: true })),
        }));

        setStoredDoc("users", "admin_user", {
            id: "admin_user",
            role: "admin",
            phone: "+97699110000",
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("deviceInstallations", "admin_device", {
            id: "admin_device",
            userId: "admin_user",
            token: "admin-fcm-token",
            tokenHash: "admin-fcm-token",
            appId: "org.example.REFLEXAdmin",
            platform: "ios",
            isActive: true,
            registrationId: "reg_admin",
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("products", "product_1", {
            id: "product_1",
            name: "Mock Product",
            price: 25000,
            salePrice: null,
            status: "active",
            sizes: ["M"],
            stock: { M: 3 },
            images: [],
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("orders", "order_1", {
            id: "order_1",
            userId: "customer_one",
            phone: "+97699112233",
            items: [
                {
                    productId: "product_1",
                    productName: "Mock Product",
                    productImageUrl: null,
                    size: "M",
                    quantity: 1,
                    unitPrice: 25000,
                },
            ],
            deliveryOption: "pickup",
            deliveryAddress: null,
            notes: null,
            subtotal: 25000,
            deliveryFee: 0,
            total: 25000,
            status: "pending",
            paymentStatus: "awaiting_payment",
            paymentMethod: "qpay",
            paymentSession: {
                provider: "qpay",
                status: "awaiting_payment",
                invoiceId: "invoice_1",
                paidAmount: null,
                deepLinks: [],
                updatedAt: nextTimestamp(),
                expiresAt: nextTimestamp(),
            },
            inventoryReserved: true,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("payments", "order_1", {
            orderId: "order_1",
            provider: "qpay",
            status: "awaiting_payment",
            amount: 25000,
            paidAmount: null,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        markQPayInvoicePaid(25000);

        const response = await app.inject({
            method: "POST",
            url: "/v1/webhooks/qpay",
            headers: {
                "x-webhook-secret": "qpay-test-secret",
                "content-type": "application/json",
            },
            payload: {
                sender_invoice_no: "order_1",
                paid_amount: 25000,
            },
        });

        expect(response.statusCode).toBe(200);
        expect(sendEachForMulticast).toHaveBeenCalled();
        const adminTokens = sendEachForMulticast.mock.calls.flatMap((call) => call[0]?.tokens ?? []);
        expect(adminTokens).toContain("admin-fcm-token");
    });

    it("delivers admin new order push using tokens from duplicate-phone admin accounts", async () => {
        const { messaging } = await import("../src/firebase");
        const sendEachForMulticast = vi.mocked(messaging.sendEachForMulticast);
        sendEachForMulticast.mockClear();
        sendEachForMulticast.mockImplementation(async (request: { tokens?: string[] }) => ({
            successCount: request.tokens?.length ?? 0,
            failureCount: 0,
            responses: (request.tokens ?? []).map(() => ({ success: true })),
        }));

        setStoredDoc("users", "admin_login_user", {
            id: "admin_login_user",
            role: "admin",
            phone: "+97699117190",
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("users", "admin_token_user", {
            id: "admin_token_user",
            role: "admin",
            phone: "+97699117190",
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("deviceInstallations", "shared_phone_device", {
            id: "shared_phone_device",
            userId: "admin_token_user",
            token: "shared-phone-fcm-token",
            tokenHash: "shared-phone-fcm-token",
            appId: "org.example.REFLEX",
            platform: "ios",
            isActive: true,
            registrationId: "reg_shared_phone",
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("products", "product_1", {
            id: "product_1",
            name: "Mock Product",
            price: 25000,
            salePrice: null,
            status: "active",
            sizes: ["M"],
            stock: { M: 3 },
            images: [],
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("orders", "order_1", {
            id: "order_1",
            userId: "customer_one",
            phone: "+97699112233",
            items: [
                {
                    productId: "product_1",
                    productName: "Mock Product",
                    productImageUrl: null,
                    size: "M",
                    quantity: 1,
                    unitPrice: 25000,
                },
            ],
            deliveryOption: "pickup",
            deliveryAddress: null,
            notes: null,
            subtotal: 25000,
            deliveryFee: 0,
            total: 25000,
            status: "pending",
            paymentStatus: "awaiting_payment",
            paymentMethod: "qpay",
            paymentSession: {
                provider: "qpay",
                status: "awaiting_payment",
                invoiceId: "invoice_1",
                paidAmount: null,
                deepLinks: [],
                updatedAt: nextTimestamp(),
                expiresAt: nextTimestamp(),
            },
            inventoryReserved: true,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("payments", "order_1", {
            orderId: "order_1",
            provider: "qpay",
            status: "awaiting_payment",
            amount: 25000,
            paidAmount: null,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        markQPayInvoicePaid(25000);

        const response = await app.inject({
            method: "POST",
            url: "/v1/webhooks/qpay",
            headers: {
                "x-webhook-secret": "qpay-test-secret",
                "content-type": "application/json",
            },
            payload: {
                sender_invoice_no: "order_1",
                paid_amount: 25000,
            },
        });

        expect(response.statusCode).toBe(200);
        const tokens = sendEachForMulticast.mock.calls.flatMap((call) => call[0]?.tokens ?? []);
        expect(tokens).toContain("shared-phone-fcm-token");
        expect(tokens.filter((token) => token === "shared-phone-fcm-token")).toHaveLength(1);
    });

    it("delivers admin new order push to customer app when REFLEXAdmin token is missing", async () => {
        const { messaging } = await import("../src/firebase");
        const sendEachForMulticast = vi.mocked(messaging.sendEachForMulticast);
        sendEachForMulticast.mockClear();
        sendEachForMulticast.mockImplementation(async (request: { tokens?: string[] }) => ({
            successCount: request.tokens?.length ?? 0,
            failureCount: 0,
            responses: (request.tokens ?? []).map(() => ({ success: true })),
        }));

        setStoredDoc("users", "admin_user", {
            id: "admin_user",
            role: "admin",
            phone: "+97699110000",
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("deviceInstallations", "customer_device", {
            id: "customer_device",
            userId: "admin_user",
            token: "customer-fcm-token",
            tokenHash: "customer-fcm-token",
            appId: "org.example.REFLEX",
            platform: "ios",
            isActive: true,
            registrationId: "reg_customer",
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("products", "product_1", {
            id: "product_1",
            name: "Mock Product",
            price: 25000,
            salePrice: null,
            status: "active",
            sizes: ["M"],
            stock: { M: 3 },
            images: [],
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("orders", "order_1", {
            id: "order_1",
            userId: "customer_one",
            phone: "+97699112233",
            items: [
                {
                    productId: "product_1",
                    productName: "Mock Product",
                    productImageUrl: null,
                    size: "M",
                    quantity: 1,
                    unitPrice: 25000,
                },
            ],
            deliveryOption: "pickup",
            deliveryAddress: null,
            notes: null,
            subtotal: 25000,
            deliveryFee: 0,
            total: 25000,
            status: "pending",
            paymentStatus: "awaiting_payment",
            paymentMethod: "qpay",
            paymentSession: {
                provider: "qpay",
                status: "awaiting_payment",
                invoiceId: "invoice_1",
                paidAmount: null,
                deepLinks: [],
                updatedAt: nextTimestamp(),
                expiresAt: nextTimestamp(),
            },
            inventoryReserved: true,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("payments", "order_1", {
            orderId: "order_1",
            provider: "qpay",
            status: "awaiting_payment",
            amount: 25000,
            paidAmount: null,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        markQPayInvoicePaid(25000);

        const response = await app.inject({
            method: "POST",
            url: "/v1/webhooks/qpay",
            headers: {
                "x-webhook-secret": "qpay-test-secret",
                "content-type": "application/json",
            },
            payload: {
                sender_invoice_no: "order_1",
                paid_amount: 25000,
            },
        });

        expect(response.statusCode).toBe(200);
        const tokens = sendEachForMulticast.mock.calls.flatMap((call) => call[0]?.tokens ?? []);
        expect(tokens).toContain("customer-fcm-token");
        expect(tokens).not.toContain("admin-fcm-token");
    });

    it("retries qpay webhooks left in received state after an interrupted attempt", async () => {
        const { canonicalJsonStringify, hashValue } = await import("../src/lib/utils");
        const payload = {
            sender_invoice_no: "order_1",
            paid_amount: 50000,
        };
        setStoredDoc("products", "product_1", {
            id: "product_1",
            name: "Mock Product",
            price: 25000,
            salePrice: null,
            status: "active",
            sizes: ["M"],
            stock: { M: 3 },
            images: [],
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("orders", "order_1", {
            id: "order_1",
            userId: "customer_one",
            phone: "+97699112233",
            items: [
                {
                    productId: "product_1",
                    productName: "Mock Product",
                    productImageUrl: null,
                    size: "M",
                    quantity: 2,
                    unitPrice: 25000,
                },
            ],
            deliveryOption: "pickup",
            deliveryAddress: null,
            notes: null,
            subtotal: 50000,
            deliveryFee: 0,
            total: 50000,
            status: "pending",
            paymentStatus: "awaiting_payment",
            paymentMethod: "qpay",
            paymentSession: {
                provider: "qpay",
                status: "awaiting_payment",
                paidAmount: null,
                deepLinks: [],
                updatedAt: nextTimestamp(),
                expiresAt: nextTimestamp(),
            },
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("payments", "order_1", {
            orderId: "order_1",
            provider: "qpay",
            status: "awaiting_payment",
            invoiceId: "invoice_1",
            amount: 50000,
            paidAmount: null,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        markQPayInvoicePaid(50000);
        const fingerprint = hashValue(`qpay:${canonicalJsonStringify(payload)}`);
        setStoredDoc("opsState", `webhook_qpay_${fingerprint}`, {
            kind: "webhook",
            source: "qpay",
            fingerprint,
            payloadHash: fingerprint,
            status: "received",
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });

        const response = await app.inject({
            method: "POST",
            url: "/v1/webhooks/qpay",
            headers: {
                "x-webhook-secret": "qpay-test-secret",
                "content-type": "application/json",
            },
            payload,
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toEqual({
            received: true,
            orderId: "order_1",
            duplicate: false,
            status: "processed",
        });
        expect(getStoredDoc("products", "product_1")?.data.stock).toEqual({ M: 1 });
        expect(getStoredDoc("orders", "order_1")?.data.paymentStatus).toBe("paid");
        expect(getStoredDoc("opsState", `webhook_qpay_${fingerprint}`)?.data.status).toBe("processed");
    });

    it("keeps active qpay webhook duplicates retryable instead of reporting processed", async () => {
        const { canonicalJsonStringify, hashValue } = await import("../src/lib/utils");
        const payload = {
            sender_invoice_no: "order_1",
            paid_amount: 50000,
        };
        setStoredDoc("orders", "order_1", {
            id: "order_1",
            userId: "customer_one",
            phone: "+97699112233",
            items: [],
            deliveryOption: "pickup",
            deliveryAddress: null,
            notes: null,
            subtotal: 50000,
            deliveryFee: 0,
            total: 50000,
            status: "pending",
            paymentStatus: "awaiting_payment",
            paymentMethod: "qpay",
            paymentSession: {
                provider: "qpay",
                status: "awaiting_payment",
                paidAmount: null,
                deepLinks: [],
                updatedAt: nextTimestamp(),
                expiresAt: nextTimestamp(),
            },
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        const fingerprint = hashValue(`qpay:${canonicalJsonStringify(payload)}`);
        setStoredDoc("opsState", `webhook_qpay_${fingerprint}`, {
            kind: "webhook",
            source: "qpay",
            fingerprint,
            payloadHash: fingerprint,
            status: "processing",
            processingLeaseExpiresAt: "2099-01-01T00:00:00.000Z",
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });

        const response = await app.inject({
            method: "POST",
            url: "/v1/webhooks/qpay",
            headers: {
                "x-webhook-secret": "qpay-test-secret",
                "content-type": "application/json",
            },
            payload,
        });

        expect(response.statusCode).toBe(409);
        expect(response.json()).toMatchObject({
            code: "webhook_in_progress",
        });
        expect(getStoredDoc("orders", "order_1")?.data.paymentStatus).toBe("awaiting_payment");
    });

    it("does not fulfill a cancelled qpay delivery order when a late payment webhook arrives", async () => {
        const previousBoxfoxEnabled = process.env.BOXFOX_ENABLED;
        process.env.BOXFOX_ENABLED = "true";
        setStoredDoc("products", "product_1", {
            id: "product_1",
            name: "Mock Product",
            price: 25000,
            salePrice: null,
            status: "active",
            sizes: ["M"],
            stock: { M: 1 },
            images: [],
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("orders", "order_1", {
            id: "order_1",
            userId: "customer_one",
            phone: "+97699112233",
            items: [
                {
                    productId: "product_1",
                    productName: "Mock Product",
                    productImageUrl: null,
                    size: "M",
                    quantity: 1,
                    unitPrice: 25000,
                },
            ],
            deliveryOption: "delivery",
            deliveryAddress: { city: "UB", district: "SBD", khoroo: "1", building: "A", apartment: "1" },
            notes: null,
            subtotal: 25000,
            deliveryFee: 6000,
            total: 31000,
            status: "cancelled",
            paymentStatus: "awaiting_payment",
            paymentMethod: "qpay",
            paymentSession: {
                provider: "qpay",
                status: "awaiting_payment",
                invoiceId: "invoice_1",
                paidAmount: null,
                deepLinks: [],
                updatedAt: nextTimestamp(),
                expiresAt: nextTimestamp(),
            },
            inventoryReserved: false,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("payments", "order_1", {
            orderId: "order_1",
            provider: "qpay",
            status: "awaiting_payment",
            amount: 31000,
            paidAmount: null,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        markQPayInvoicePaid(31000);

        try {
            const response = await app.inject({
                method: "POST",
                url: "/v1/webhooks/qpay",
                headers: {
                    "x-webhook-secret": "qpay-test-secret",
                    "content-type": "application/json",
                },
                payload: {
                    sender_invoice_no: "order_1",
                    paid_amount: 31000,
                },
            });

            expect(response.statusCode).toBe(200);
            expect(getStoredDoc("products", "product_1")?.data.stock).toEqual({ M: 1 });
            expect(getStoredDoc("orders", "order_1")?.data).toMatchObject({
                status: "cancelled",
                paymentStatus: "paid",
                inventoryReserved: false,
                refundRequest: {
                    orderId: "order_1",
                    requestedBy: "system:qpay",
                    amount: 31000,
                    status: "requested",
                },
            });
            expect(getStoredDoc("payments", "order_1")?.data.status).toBe("paid");
            expect(getStoredDoc("deliveryJobs", "order_1")).toBeUndefined();
            expect(getStoredDoc("notifications", "order_status_order_1_confirmed")).toBeUndefined();
        } finally {
            if (previousBoxfoxEnabled == null) {
                delete process.env.BOXFOX_ENABLED;
            } else {
                process.env.BOXFOX_ENABLED = previousBoxfoxEnabled;
            }
        }
    });

    it("does not requeue delivered qpay delivery orders when a late payment webhook arrives", async () => {
        const previousBoxfoxEnabled = process.env.BOXFOX_ENABLED;
        process.env.BOXFOX_ENABLED = "true";
        setStoredDoc("products", "product_1", {
            id: "product_1",
            name: "Mock Product",
            price: 25000,
            salePrice: null,
            status: "active",
            sizes: ["M"],
            stock: { M: 0 },
            images: [],
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("orders", "order_1", {
            id: "order_1",
            userId: "customer_one",
            phone: "+97699112233",
            items: [
                {
                    productId: "product_1",
                    productName: "Mock Product",
                    productImageUrl: null,
                    size: "M",
                    quantity: 1,
                    unitPrice: 25000,
                },
            ],
            deliveryOption: "delivery",
            deliveryAddress: { city: "UB", district: "SBD", khoroo: "1", building: "A", apartment: "1" },
            notes: null,
            subtotal: 25000,
            deliveryFee: 6000,
            total: 31000,
            status: "delivered",
            paymentStatus: "awaiting_payment",
            paymentMethod: "qpay",
            paymentSession: {
                provider: "qpay",
                status: "awaiting_payment",
                invoiceId: "invoice_1",
                paidAmount: null,
                deepLinks: [],
                updatedAt: nextTimestamp(),
                expiresAt: nextTimestamp(),
            },
            inventoryReserved: true,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("payments", "order_1", {
            orderId: "order_1",
            provider: "qpay",
            status: "awaiting_payment",
            amount: 31000,
            paidAmount: null,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        markQPayInvoicePaid(31000);

        try {
            const response = await app.inject({
                method: "POST",
                url: "/v1/webhooks/qpay",
                headers: {
                    "x-webhook-secret": "qpay-test-secret",
                    "content-type": "application/json",
                },
                payload: {
                    sender_invoice_no: "order_1",
                    paid_amount: 31000,
                },
            });

            expect(response.statusCode).toBe(200);
            expect(getStoredDoc("products", "product_1")?.data.stock).toEqual({ M: 0 });
            expect(getStoredDoc("orders", "order_1")?.data).toMatchObject({
                status: "delivered",
                paymentStatus: "paid",
                inventoryReserved: true,
            });
            expect(getStoredDoc("payments", "order_1")?.data.status).toBe("paid");
            expect(getStoredDoc("deliveryJobs", "order_1")).toBeUndefined();
            expect(getStoredDoc("notifications", "order_status_order_1_confirmed")).toBeUndefined();
        } finally {
            if (previousBoxfoxEnabled == null) {
                delete process.env.BOXFOX_ENABLED;
            } else {
                process.env.BOXFOX_ENABLED = previousBoxfoxEnabled;
            }
        }
    });

    it("expires qpay payment status from the stored session expiry and releases stock", async () => {
        setStoredDoc("products", "product_1", {
            id: "product_1",
            name: "Mock Product",
            price: 25000,
            salePrice: null,
            status: "active",
            sizes: ["M"],
            stock: { M: 0 },
            images: [],
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("orders", "order_1", {
            id: "order_1",
            userId: "customer_one",
            phone: "+97699112233",
            items: [
                {
                    productId: "product_1",
                    productName: "Mock Product",
                    productImageUrl: null,
                    size: "M",
                    quantity: 1,
                    unitPrice: 25000,
                },
            ],
            deliveryOption: "pickup",
            deliveryAddress: null,
            notes: null,
            subtotal: 25000,
            deliveryFee: 0,
            total: 25000,
            status: "pending",
            paymentStatus: "awaiting_payment",
            paymentMethod: "qpay",
            paymentSession: {
                provider: "qpay",
                status: "awaiting_payment",
                invoiceId: "invoice_1",
                paidAmount: null,
                deepLinks: [],
                updatedAt: "2099-01-01T00:00:00.000Z",
                expiresAt: "2025-01-01T00:00:00.000Z",
            },
            inventoryReserved: true,
            createdAt: "2099-01-01T00:00:00.000Z",
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("payments", "order_1", {
            orderId: "order_1",
            provider: "qpay",
            status: "awaiting_payment",
            amount: 25000,
            paidAmount: null,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });

        const response = await app.inject({
            method: "GET",
            url: "/v1/orders/order_1/payment-status",
            headers: {
                authorization: "Bearer customer-one-token",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toMatchObject({
            id: "order_1",
            paymentStatus: "expired",
        });
        expect(deletedQPayInvoiceIds).toEqual(["invoice_1"]);
        expect(checkedQPayInvoiceIds).toEqual(["invoice_1", "invoice_1"]);
        expect(response.json().status).toBe("cancelled");
        expect(getStoredDoc("products", "product_1")?.data.stock).toEqual({ M: 1 });
        expect(getStoredDoc("orders", "order_1")?.data).toMatchObject({
            paymentStatus: "expired",
            inventoryReserved: false,
        });
        expect(getStoredDoc("payments", "order_1")?.data.status).toBe("expired");
    });

    it.each([false, true])("expires unpaid orders during reconciliation with earlier failures: %s", async (includeFailures) => {
        setStoredDoc("products", "product_1", {
            id: "product_1",
            name: "Mock Product",
            price: 25000,
            salePrice: null,
            status: "active",
            sizes: ["M"],
            stock: { M: 0 },
            images: [],
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("orders", "order_1", {
            id: "order_1",
            userId: "customer_one",
            phone: "+97699112233",
            items: [
                {
                    productId: "product_1",
                    productName: "Mock Product",
                    productImageUrl: null,
                    size: "M",
                    quantity: 1,
                    unitPrice: 25000,
                },
            ],
            deliveryOption: "pickup",
            deliveryAddress: null,
            notes: null,
            subtotal: 25000,
            deliveryFee: 0,
            total: 25000,
            status: "pending",
            paymentStatus: "awaiting_payment",
            paymentMethod: "qpay",
            paymentSession: {
                provider: "qpay",
                status: "awaiting_payment",
                invoiceId: "invoice_1",
                paidAmount: null,
                deepLinks: [],
                updatedAt: "2099-01-01T00:00:00.000Z",
                expiresAt: "2025-01-01T00:00:00.000Z",
            },
            inventoryReserved: true,
            createdAt: "2099-01-01T00:00:00.000Z",
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("payments", "order_1", {
            orderId: "order_1",
            provider: "qpay",
            status: "awaiting_payment",
            amount: 25000,
            paidAmount: null,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });

        if (includeFailures) {
            const order = getStoredDoc("orders", "order_1")!.data;
            setStoredDoc("orders", "order_failed", {
                ...order,
                createdAt: "2020-01-01T00:00:00.000Z",
                paymentSession: {
                    ...(order.paymentSession as Record<string, unknown>),
                    invoiceId: "invoice_failed",
                },
            });
            failedQPayInvoiceIds.add("invoice_failed");
            setStoredDoc("orders", "order_invalid", { ...order, total: -1, createdAt: "2021-01-01T00:00:00.000Z" });
            const pickupOrder = {
                ...order,
                paymentMethod: "pickup",
                paymentStatus: "pending",
                paymentSession: null,
                createdAt: "2020-01-01T00:00:00.000Z",
            };
            setStoredDoc("orders", "pickup_invalid", { ...pickupOrder, total: -1, createdAt: "2019-01-01T00:00:00.000Z" });
            setStoredDoc("orders", "pickup_expired", pickupOrder);
        }

        const response = await app.inject({
            method: "POST",
            url: "/v1/admin/maintenance/reconcile-payments",
            headers: {
                authorization: "Bearer admin-token",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toEqual({
            checked: includeFailures ? 5 : 1,
            finalized: 0,
            expired: includeFailures ? 2 : 1,
        });
        expect(getStoredDoc("products", "product_1")?.data.stock).toEqual({ M: includeFailures ? 2 : 1 });
        expect(getStoredDoc("orders", "order_1")?.data).toMatchObject({
            paymentStatus: "expired",
            inventoryReserved: false,
        });
        expect(getStoredDoc("payments", "order_1")?.data.status).toBe("expired");
        if (includeFailures) {
            expect(checkedQPayInvoiceIds).toEqual(["invoice_failed", "invoice_1", "invoice_1"]);
            expect(getStoredDoc("orders", "order_failed")?.data).toMatchObject({ paymentStatus: "awaiting_payment", inventoryReserved: true });
            expect(getStoredDoc("orders", "pickup_expired")?.data).toMatchObject({ status: "cancelled", inventoryReserved: false });
        }
    });

    it("reserves stock as soon as a qpay checkout is created", async () => {
        setStoredDoc("products", "product_1", {
            id: "product_1",
            name: "Mock Product",
            price: 25000,
            salePrice: null,
            status: "active",
            sizes: ["M"],
            stock: { M: 1 },
            images: [],
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });

        const firstResponse = await app.inject({
            method: "POST",
            url: "/v1/orders/checkout/qpay",
            headers: {
                authorization: "Bearer customer-one-token",
                "content-type": "application/json",
                "idempotency-key": "reserve-stock-first",
            },
            payload: {
                deliveryOption: "pickup",
                items: [
                    {
                        productId: "product_1",
                        size: "M",
                        quantity: 1,
                    },
                ],
            },
        });

        expect(firstResponse.statusCode).toBe(200);
        expect(getStoredDoc("products", "product_1")?.data.stock).toEqual({ M: 0 });

        const secondResponse = await app.inject({
            method: "POST",
            url: "/v1/orders/checkout/qpay",
            headers: {
                authorization: "Bearer customer-two-token",
                "content-type": "application/json",
                "idempotency-key": "reserve-stock-second",
            },
            payload: {
                deliveryOption: "pickup",
                items: [
                    {
                        productId: "product_1",
                        size: "M",
                        quantity: 1,
                    },
                ],
            },
        });

        expect(secondResponse.statusCode).toBe(400);
        expect(secondResponse.json()).toMatchObject({
            code: "product_out_of_stock",
        });
    });

    it("cancels an unpaid qpay invoice and releases reserved stock", async () => {
        setStoredDoc("products", "product_1", {
            id: "product_1",
            name: "Mock Product",
            price: 25000,
            salePrice: null,
            status: "active",
            sizes: ["M"],
            stock: { M: 0 },
            images: [],
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("orders", "order_1", {
            id: "order_1",
            userId: "customer_one",
            phone: "+97699112233",
            items: [{
                productId: "product_1",
                productName: "Mock Product",
                productImageUrl: null,
                size: "M",
                quantity: 1,
                unitPrice: 25000,
            }],
            deliveryOption: "pickup",
            deliveryAddress: null,
            subtotal: 25000,
            deliveryFee: 0,
            total: 25000,
            status: "pending",
            paymentStatus: "awaiting_payment",
            paymentMethod: "qpay",
            paymentSession: {
                provider: "qpay",
                status: "awaiting_payment",
                invoiceId: "invoice_1",
                deepLinks: [],
                updatedAt: nextTimestamp(),
                expiresAt: nextTimestamp(),
            },
            inventoryReserved: true,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("payments", "order_1", {
            orderId: "order_1",
            provider: "qpay",
            status: "awaiting_payment",
            invoiceId: "invoice_1",
            amount: 25000,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });

        const response = await app.inject({
            method: "POST",
            url: "/v1/orders/order_1/cancel",
            headers: {
                authorization: "Bearer customer-one-token",
                "idempotency-key": "cancel-order-1",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(getStoredDoc("products", "product_1")?.data.stock).toEqual({ M: 1 });
        expect(getStoredDoc("orders", "order_1")?.data).toMatchObject({
            status: "cancelled",
            paymentStatus: "expired",
            inventoryReserved: false,
        });
        expect(getStoredDoc("payments", "order_1")?.data.status).toBe("expired");
    });

    it("invalidates public catalog cache when checkout reserves stock", async () => {
        const { invalidateCatalogCache } = await import("../src/routes");
        invalidateCatalogCache();
        setStoredDoc("products", "product_1", {
            id: "product_1",
            name: "Mock Product",
            price: 25000,
            salePrice: null,
            status: "active",
            sizes: ["M"],
            stock: { M: 1 },
            images: [],
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });

        const beforeResponse = await app.inject({
            method: "GET",
            url: "/v1/catalog/products?limit=500",
        });
        expect(beforeResponse.statusCode).toBe(200);
        expect(beforeResponse.json().find((product: { id: string }) => product.id === "product_1")).toMatchObject({
            stock: { M: 1 },
        });

        const checkoutResponse = await app.inject({
            method: "POST",
            url: "/v1/orders/checkout/qpay",
            headers: {
                authorization: "Bearer customer-one-token",
                "content-type": "application/json",
                "idempotency-key": "catalog-cache-checkout",
            },
            payload: {
                deliveryOption: "pickup",
                items: [
                    {
                        productId: "product_1",
                        size: "M",
                        quantity: 1,
                    },
                ],
            },
        });
        expect(checkoutResponse.statusCode).toBe(200);

        const afterResponse = await app.inject({
            method: "GET",
            url: "/v1/catalog/products?limit=500",
        });
        expect(afterResponse.statusCode).toBe(200);
        expect(afterResponse.json().find((product: { id: string }) => product.id === "product_1")).toMatchObject({
            stock: { M: 0 },
        });
    });

    it("does not refill public catalog cache with pre-commit stock during checkout reservation", async () => {
        const { invalidateCatalogCache } = await import("../src/routes");
        invalidateCatalogCache();
        setStoredDoc("products", "product_1", {
            id: "product_1",
            name: "Mock Product",
            price: 25000,
            salePrice: null,
            status: "active",
            sizes: ["M"],
            stock: { M: 1 },
            images: [],
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });

        const beforeResponse = await app.inject({
            method: "GET",
            url: "/v1/catalog/products?limit=500",
        });
        expect(beforeResponse.statusCode).toBe(200);
        expect(beforeResponse.json().find((product: { id: string }) => product.id === "product_1")).toMatchObject({
            stock: { M: 1 },
        });

        const gate = holdTransactionCommits();
        const checkoutPromise = app.inject({
            method: "POST",
            url: "/v1/orders/checkout/qpay",
            headers: {
                authorization: "Bearer customer-one-token",
                "content-type": "application/json",
                "idempotency-key": "catalog-transaction-checkout",
            },
            payload: {
                deliveryOption: "pickup",
                items: [
                    {
                        productId: "product_1",
                        size: "M",
                        quantity: 1,
                    },
                ],
            },
        });
        await gate.waitUntilBlocked;

        const duringResponse = await app.inject({
            method: "GET",
            url: "/v1/catalog/products?limit=500",
        });
        expect(duringResponse.statusCode).toBe(200);
        expect(duringResponse.json().find((product: { id: string }) => product.id === "product_1")).toMatchObject({
            stock: { M: 1 },
        });

        await releaseTransactionCommits();
        const checkoutResponse = await checkoutPromise;
        expect(checkoutResponse.statusCode).toBe(200);

        const afterResponse = await app.inject({
            method: "GET",
            url: "/v1/catalog/products?limit=500",
        });
        expect(afterResponse.statusCode).toBe(200);
        expect(afterResponse.json().find((product: { id: string }) => product.id === "product_1")).toMatchObject({
            stock: { M: 0 },
        });
    });

    function seedBoxfoxRetry(overrides: Record<string, unknown> = {}) {
        seedReleaseOrder("retry", {
            deliveryOption: "delivery",
            deliveryAddress: { horooId: 42, building: "A", apartment: "B", district: "Test", khoroo: "1", id: "test" },
        });
        setStoredDoc("deliveryJobs", "retry", {
            provider: "boxfox", status: "queued", attempts: 1, boxfoxVersion: 3, v3Submitted: true, ...overrides,
        });
    }

    it.each([
        ["RETURNED", "failed_terminal", "issue", "confirmed", 0],
        ["DELIVERED", "delivered", "delivered", "delivered", 1],
        ["CREATED", "pending", "ready_for_handoff", "confirmed", 1],
        ["OUT_FOR_DELIVERY", "sent", "in_transit", "shipped", 1],
    ])("recovers the actual %s courier state on retry", async (remote, status, handoff, orderStatus, recovered) => {
        vi.stubEnv("BOXFOX_ENABLED", "true");
        vi.stubEnv("BOXFOX_API_VERSION", "3");
        const provider = await import("../src/lib/providers/boxfox");
        const lookup = vi.spyOn(provider, "listBoxfoxOrders").mockResolvedValue({
            list: [{ remoteId: "retry", sid: "v3:old", status: remote }],
        });
        try {
            seedBoxfoxRetry();
            const { retryFailedBoxfoxDeliveries } = await import("../src/routes");
            expect((await retryFailedBoxfoxDeliveries()).recovered).toBe(recovered);
            const job = { status, externalId: "v3:old", handoff: { status: handoff } };
            expect(getStoredDoc("deliveryJobs", "retry")?.data).toMatchObject(job);
            if (remote === "RETURNED") expect(getStoredDoc("deliveryJobs", "retry")?.data.courierReturned).toBe(true);
            expect(getStoredDoc("orders", "retry")?.data).toMatchObject({ status: orderStatus, deliveryJob: job });
        } finally {
            lookup.mockRestore();
            vi.unstubAllEnvs();
        }
    });

    it.each([true, false])("commits the delivery timeline and inbox even when logging fails (deleted customer %s)", async deleted => {
        vi.stubEnv("BOXFOX_ENABLED", "true");
        vi.stubEnv("BOXFOX_API_VERSION", "3");
        const provider = await import("../src/lib/providers/boxfox");
        const lookup = vi.spyOn(provider, "listBoxfoxOrders").mockResolvedValue({
            list: [{ remoteId: "retry", sid: "v3:old", status: "DELIVERED" }],
        });
        try {
            seedBoxfoxRetry();
            if (deleted) setStoredDoc("orders", "retry", { userId: "deleted:test" }, { merge: true });
            failNextDeliveryEvent = true;
            const { retryFailedBoxfoxDeliveries } = await import("../src/routes");
            await retryFailedBoxfoxDeliveries();
            expect(failNextDeliveryEvent).toBe(false);
            expect(getStoredDoc("deliveryJobs", "retry")?.data.status).toBe("delivered");
            expect(getStoredDoc("orders", "retry")?.data).toMatchObject({
                status: "delivered", deliveryJob: { status: "delivered" },
                ...(deleted ? { customerDataDeleted: true, deliveryAddress: null } : {}),
            });
            expect(listCollectionDocs("orderEvents").filter(e => e.data.type === "order_status_auto_updated")).toHaveLength(1);
            const notice = getStoredDoc("notifications", "order_status_retry_delivered");
            if (deleted) expect(notice).toBeUndefined();
            else expect(notice?.data).toMatchObject({ isRead: false, payload: { orderId: "retry", status: "delivered" } });
        } finally {
            failNextDeliveryEvent = false;
            lookup.mockRestore();
            vi.unstubAllEnvs();
        }
    });

    it("preserves the original read receipt when a courier moves an order back to shipped", async () => {
        vi.stubEnv("BOXFOX_ENABLED", "true");
        vi.stubEnv("BOXFOX_API_VERSION", "3");
        const provider = await import("../src/lib/providers/boxfox");
        const lookup = vi.spyOn(provider, "listBoxfoxOrders").mockResolvedValue({
            list: [{ remoteId: "retry", sid: "v3:old", status: "OUT_FOR_DELIVERY" }],
        });
        try {
            seedBoxfoxRetry();
            setStoredDoc("orders", "retry", { status: "processing" }, { merge: true });
            const original = { isRead: true, createdAt: nextTimestamp() };
            setStoredDoc("notifications", "order_status_retry_shipped", original);
            const { retryFailedBoxfoxDeliveries } = await import("../src/routes");
            await retryFailedBoxfoxDeliveries();
            expect(getStoredDoc("orders", "retry")?.data.status).toBe("shipped");
            expect(getStoredDoc("notifications", "order_status_retry_shipped")?.data).toMatchObject({
                ...original, payload: { status: "shipped" },
            });
        } finally {
            lookup.mockRestore();
            vi.unstubAllEnvs();
        }
    });

    it("does not advance a dispatch if a return wins the commit race", async () => {
        vi.stubEnv("BOXFOX_ENABLED", "true");
        vi.stubEnv("BOXFOX_API_VERSION", "3");
        const provider = await import("../src/lib/providers/boxfox");
        let blocked!: () => void;
        const waiting = new Promise<void>(resolve => { blocked = resolve; });
        const lookup = vi.spyOn(provider, "listBoxfoxOrders").mockImplementation(async () => {
            void holdTransactionCommits().waitUntilBlocked.then(blocked);
            return { list: [{ remoteId: "retry", sid: "v3:old", status: "OUT_FOR_DELIVERY" }] };
        });
        try {
            seedBoxfoxRetry();
            const { retryFailedBoxfoxDeliveries } = await import("../src/routes");
            const dispatch = retryFailedBoxfoxDeliveries();
            await waiting;
            setStoredDoc("deliveryJobs", "retry", { status: "failed_terminal", courierReturned: true, externalId: "v3:old" }, { merge: true });
            await releaseTransactionCommits();
            expect((await dispatch).recovered).toBe(0);
            expect(getStoredDoc("orders", "retry")?.data.status).toBe("confirmed");
            expect(listCollectionDocs("orderEvents").some(e => e.data.type === "order_status_auto_updated")).toBe(false);
        } finally {
            await releaseTransactionCommits();
            lookup.mockRestore();
            vi.unstubAllEnvs();
        }
    });

    it("leaves a paid 3.0-only address for the compatible worker after rollback", async () => {
        vi.stubEnv("BOXFOX_ENABLED", "true");
        vi.stubEnv("BOXFOX_API_VERSION", "1");
        try {
            seedReleaseOrder("area", { deliveryOption: "delivery", deliveryAddress: { horooId: 10001 } });
            setStoredDoc("deliveryJobs", "area", { provider: "boxfox", status: "queued", attempts: 0 });
            const { retryFailedBoxfoxDeliveries } = await import("../src/routes");
            await retryFailedBoxfoxDeliveries();
            expect(getStoredDoc("deliveryJobs", "area")?.data).toMatchObject({ status: "queued", attempts: 0, boxfoxVersion: 3 });
        } finally {
            vi.unstubAllEnvs();
        }
    });

    it.each(["unavailable", "missing", "rollback"])("avoids a second create on %s lookup", async scenario => {
        vi.stubEnv("BOXFOX_ENABLED", "true");
        vi.stubEnv("BOXFOX_API_VERSION", scenario === "rollback" ? "1" : "3");
        const provider = await import("../src/lib/providers/boxfox");
        const lookup = vi.spyOn(provider, "listBoxfoxOrders").mockResolvedValue({ list: [] });
        const create = vi.spyOn(provider, "createBoxfoxOrder").mockResolvedValue({ sid: "duplicate" });
        if (scenario === "unavailable") lookup.mockRejectedValue(new Error("offline"));
        try {
            seedBoxfoxRetry({ attempts: 4 });
            const { retryFailedBoxfoxDeliveries } = await import("../src/routes");
            expect((await retryFailedBoxfoxDeliveries()).recovered).toBe(0);
            expect(create).not.toHaveBeenCalled();
            expect(lookup).toHaveBeenCalledTimes(scenario === "rollback" ? 0 : 1);
            const job = getStoredDoc("deliveryJobs", "retry")?.data;
            expect(job?.attempts).toBe(scenario === "missing" ? 5 : 4);
            if (scenario === "unavailable") expect(job).toMatchObject({ status: "failed_retryable", nextRetryAt: expect.any(String) });
        } finally {
            create.mockRestore();
            lookup.mockRestore();
            vi.unstubAllEnvs();
        }
    });

    it.each(["queued", "failed_retryable"])("pages past 25 incompatible %s jobs", async status => {
        vi.stubEnv("BOXFOX_ENABLED", "true");
        vi.stubEnv("BOXFOX_API_VERSION", "3");
        const provider = await import("../src/lib/providers/boxfox");
        const lookup = vi.spyOn(provider, "listBoxfoxOrders").mockResolvedValue({
            list: [{ remoteId: "retry", sid: "v3:old", status: "CREATED" }],
        });
        try {
            const due = { status, nextRetryAt: "2025-01-01T00:00:00Z" };
            for (let i = 0; i < 25; i++) {
                setStoredDoc("deliveryJobs", "legacy-" + i, { ...due, provider: "boxfox", boxfoxVersion: 1 });
            }
            seedBoxfoxRetry(due);
            const { retryFailedBoxfoxDeliveries } = await import("../src/routes");
            expect((await retryFailedBoxfoxDeliveries()).recovered).toBe(1);
            expect(lookup).toHaveBeenCalledOnce();
            expect(getStoredDoc("deliveryJobs", "legacy-0")?.data.status).toBe(status);
        } finally {
            lookup.mockRestore();
            vi.unstubAllEnvs();
        }
    });

    it.each(["sent", "delivered", "cancelled"])("handles a create response arriving after %s", async status => {
        vi.stubEnv("BOXFOX_ENABLED", "true");
        vi.stubEnv("BOXFOX_API_VERSION", "3");
        const provider = await import("../src/lib/providers/boxfox");
        const handoff = { status: status === "sent" ? "in_transit" : status };
        const create = vi.spyOn(provider, "createBoxfoxOrder").mockImplementation(async (_, beforeSubmit) => {
            await beforeSubmit?.();
            const progress = { status, handoff, externalId: status === "delivered" ? null : "v3:old", callbackOnly: status === "sent" };
            setStoredDoc("orders", "retry", {
                deliveryJob: progress, status: status === "cancelled" ? "cancelled" : "confirmed",
            }, { merge: true });
            setStoredDoc("deliveryJobs", "retry", progress, { merge: true });
            return { sid: "v3:new" };
        });
        try {
            seedBoxfoxRetry({ attempts: 0, v3Submitted: false });
            const { retryFailedBoxfoxDeliveries } = await import("../src/routes");
            expect((await retryFailedBoxfoxDeliveries()).recovered).toBe(0);
            const expected = status === "cancelled"
                ? { status: "failed_terminal", externalId: "v3:new", lastError: expect.stringContaining("unconfirmed") }
                : { status, handoff, externalId: "v3:new" };
            expect(getStoredDoc("deliveryJobs", "retry")?.data).toMatchObject(expected);
            expect(getStoredDoc("orders", "retry")?.data.deliveryJob).toMatchObject(expected);
        } finally {
            create.mockRestore();
            vi.unstubAllEnvs();
        }
    });

    it("preserves an unconfirmed cancellation when a lookup finishes after the admin cancels", async () => {
        vi.stubEnv("BOXFOX_ENABLED", "true");
        vi.stubEnv("BOXFOX_API_VERSION", "3");
        const provider = await import("../src/lib/providers/boxfox");
        const warning = { status: "failed_terminal", externalId: "v3:old", lastError: "cancellation unconfirmed" };
        const lookup = vi.spyOn(provider, "listBoxfoxOrders").mockImplementation(async () => {
            setStoredDoc("orders", "retry", { status: "cancelled", deliveryJob: warning }, { merge: true });
            setStoredDoc("deliveryJobs", "retry", warning, { merge: true });
            return { list: [{ remoteId: "retry", sid: "v3:old", status: "OUT_FOR_DELIVERY" }] };
        });
        try {
            seedBoxfoxRetry();
            const { retryFailedBoxfoxDeliveries } = await import("../src/routes");
            expect((await retryFailedBoxfoxDeliveries()).recovered).toBe(0);
            expect(getStoredDoc("orders", "retry")?.data).toMatchObject({ status: "cancelled", deliveryJob: warning });
            expect(getStoredDoc("deliveryJobs", "retry")?.data).toMatchObject(warning);
        } finally {
            lookup.mockRestore();
            vi.unstubAllEnvs();
        }
    });

    it("holds stock while a legacy create races local cancellation", async () => {
        vi.stubEnv("BOXFOX_ENABLED", "true");
        vi.stubEnv("BOXFOX_API_VERSION", "1");
        const provider = await import("../src/lib/providers/boxfox");
        const create = vi.spyOn(provider, "createBoxfoxOrder").mockImplementation(async (_, beforeSubmit) => {
            await beforeSubmit?.();
            await app.inject({
                method: "PATCH", url: "/v1/admin/orders/retry/status",
                headers: { authorization: "Bearer admin-token", "idempotency-key": "legacy-race" },
                payload: { status: "cancelled" },
            });
            return { sid: "late" };
        });
        try {
            seedBoxfoxRetry({ attempts: 0, boxfoxVersion: 1, v3Submitted: false });
            // Simulate a job queued by the previous worker before it updated the order copy.
            expect(getStoredDoc("orders", "retry")?.data.deliveryJob).toBeFalsy();
            const { retryFailedBoxfoxDeliveries } = await import("../src/routes");
            await retryFailedBoxfoxDeliveries();
            expect(getStoredDoc("orders", "retry")?.data).toMatchObject({
                status: "cancelled", inventoryReserved: true, deliveryJob: { status: "failed_terminal", externalId: "late" },
            });
            expect(getStoredDoc("products", "product_retry")?.data.stock).toEqual({ M: 3 });
        } finally {
            create.mockRestore();
            vi.unstubAllEnvs();
        }
    });

    it("does not claim a legacy cancellation succeeded just because the order was cancelled", async () => {
        vi.stubEnv("BOXFOX_ENABLED", "true");
        vi.stubEnv("BOXFOX_API_VERSION", "1");
        try {
            seedBoxfoxRetry({ externalId: "legacy", boxfoxVersion: 1, v3Submitted: false });
            setStoredDoc("orders", "retry", { status: "cancelled" }, { merge: true });
            const { retryFailedBoxfoxDeliveries } = await import("../src/routes");
            await retryFailedBoxfoxDeliveries();
            const warning = { status: "failed_terminal", externalId: "legacy", lastError: expect.stringContaining("unconfirmed") };
            expect(getStoredDoc("orders", "retry")?.data.deliveryJob).toMatchObject(warning);
            expect(getStoredDoc("deliveryJobs", "retry")?.data).toMatchObject(warning);
        } finally {
            vi.unstubAllEnvs();
        }
    });

    it("keeps the first callback handle when a local create fails", async () => {
        vi.stubEnv("BOXFOX_ENABLED", "true");
        vi.stubEnv("BOXFOX_API_VERSION", "3");
        const provider = await import("../src/lib/providers/boxfox");
        const failure = { status: "failed_retryable", externalId: "v3:event" };
        const create = vi.spyOn(provider, "createBoxfoxOrder").mockImplementation(async (_, beforeSubmit) => {
            await beforeSubmit?.();
            setStoredDoc("orders", "retry", { deliveryJob: failure }, { merge: true });
            setStoredDoc("deliveryJobs", "retry", { ...failure, callbackOnly: true }, { merge: true });
            throw new Error("lost response");
        });
        try {
            seedBoxfoxRetry({ attempts: 0, v3Submitted: false });
            const { retryFailedBoxfoxDeliveries } = await import("../src/routes");
            await retryFailedBoxfoxDeliveries();
            expect(getStoredDoc("deliveryJobs", "retry")?.data).toMatchObject({ ...failure, callbackOnly: true });
            expect(getStoredDoc("orders", "retry")?.data.deliveryJob).toMatchObject(failure);
        } finally {
            create.mockRestore();
            vi.unstubAllEnvs();
        }
    });

    it.each(["provisional", "confirmed", "refused", "refund", "legacy-refund", "lost-create"])("checks the latest %s courier ID before releasing stock", async scenario => {
        vi.stubEnv("BOXFOX_ENABLED", "true");
        vi.stubEnv("BOXFOX_API_VERSION", "3");
        const provider = await import("../src/lib/providers/boxfox");
        const legacy = scenario === "legacy-refund";
        const refund = legacy || scenario === "refund";
        const held = legacy || scenario === "refused";
        const remove = vi.spyOn(provider, "deleteBoxfoxOrder").mockImplementation(async () => {
            expect(getStoredDoc("products", "product_callback_cancel")?.data.stock).toEqual({ M: 3 });
            if (held) throw new Error("already dispatched");
            return { deleted: true, sid: "v3:order" };
        });
        try {
            const job = { provider: "boxfox", status: "pending", externalId: scenario === "lost-create" ? null : legacy ? "legacy" : "v3:event", attempts: 1 };
            seedReleaseOrder("callback_cancel", { deliveryOption: "delivery", deliveryJob: job });
            if (refund) {
                const request = await app.inject({
                    method: "POST", url: "/v1/admin/orders/callback_cancel/refund-request",
                    headers: { authorization: "Bearer admin-token", "idempotency-key": "callback-refund" },
                    payload: { reason: "wrong_size", amount: 25000, externalReference: "settled" },
                });
                expect(request.statusCode).toBe(200);
            }
            const current = scenario === "confirmed" ? { externalId: "v3:order", callbackOnly: false }
                : scenario === "lost-create" ? { v3Submitted: true } : { callbackOnly: true };
            setStoredDoc("deliveryJobs", "callback_cancel", { ...job, boxfoxVersion: legacy ? 1 : 3, ...current, ...(legacy ? { callbackOnly: false } : {}) });
            const response = await app.inject({
                method: "PATCH", url: "/v1/admin/orders/callback_cancel/status",
                headers: { authorization: "Bearer admin-token", "idempotency-key": "callback-cancel" },
                payload: { status: "cancelled", ...(refund ? { paymentStatus: "refunded" } : {}) },
            });
            expect(response.statusCode).toBe(200);
            if (legacy) {
                expect(getStoredDoc("orders", "callback_cancel")?.data.paymentStatus).toBe("refunded");
                expect(remove).toHaveBeenCalledWith("legacy", "callback_cancel", "order");
            } else if (scenario === "confirmed") expect(remove).toHaveBeenCalledWith("v3:order", "callback_cancel", "order");
            else if (scenario === "lost-create") expect(remove).toHaveBeenCalledWith("", "callback_cancel", "submission");
            else expect(remove).toHaveBeenCalledWith("v3:event", "callback_cancel", "callback");
            expect(getStoredDoc("products", "product_callback_cancel")?.data.stock).toEqual({ M: held ? 3 : 4 });
            expect(getStoredDoc("orders", "callback_cancel")?.data.inventoryReserved).toBe(held);
            if (held) {
                expect(getStoredDoc("deliveryJobs", "callback_cancel")?.data.status).toBe("failed_terminal");
                return;
            }
            const confirmed = { status: "cancelled", externalId: "v3:order" };
            expect(getStoredDoc("deliveryJobs", "callback_cancel")?.data).toMatchObject({ ...confirmed, callbackOnly: false });
            expect(getStoredDoc("orders", "callback_cancel")?.data.deliveryJob).toMatchObject(confirmed);
        } finally {
            remove.mockRestore();
            vi.unstubAllEnvs();
        }
    });

    it.each([null, "v3:order", "legacy"])("requires admin verification to release an uncertain cancellation with ID %s", async externalId => {
        vi.stubEnv("BOXFOX_ENABLED", "true");
        const legacy = externalId === "legacy";
        vi.stubEnv("BOXFOX_API_VERSION", legacy ? "1" : "3");
        const provider = await import("../src/lib/providers/boxfox");
        const remove = vi.spyOn(provider, "deleteBoxfoxOrder").mockRejectedValue(new Error("no confirmation"));
        try {
            const job = { provider: "boxfox", status: "pending", externalId, attempts: 1 };
            seedReleaseOrder("hold", { deliveryOption: "delivery", deliveryJob: job });
            setStoredDoc("deliveryJobs", "hold", { ...job, boxfoxVersion: legacy ? 1 : 3, v3Submitted: !legacy });
            const response = await app.inject({
                method: "PATCH", url: "/v1/admin/orders/hold/status",
                headers: { authorization: "Bearer admin-token", "idempotency-key": "hold" },
                payload: { status: "cancelled" },
            });
            expect(response.statusCode).toBe(200);
            expect(remove).toHaveBeenCalledWith(externalId || "", "hold", externalId ? "order" : "submission");
            const verify = (key: string, token = "admin-token", expectedExternalId = externalId) => app.inject({
                method: "POST", url: "/v1/admin/orders/hold/boxfox-cancellation",
                headers: { authorization: "Bearer " + token, "idempotency-key": key },
                payload: { expectedExternalId, verifiedCancelled: true, cancellationReference: "verified-ticket" },
            });
            expect((await verify("staff", "staff-token")).statusCode).toBe(403);
            expect((await verify("stale", "admin-token", "v3:stale")).statusCode).toBe(409);
            expect(getStoredDoc("products", "product_hold")?.data.stock).toEqual({ M: 3 });
            expect((await verify("confirmed")).statusCode).toBe(200);
            expect((await verify("confirmed")).statusCode).toBe(200);
            expect((await verify("duplicate")).statusCode).toBe(409);
            expect(remove).toHaveBeenCalledOnce();
            expect(getStoredDoc("deliveryJobs", "hold")?.data).toMatchObject({
                status: "cancelled", cancellationVerification: { verifiedBy: "admin_user", cancellationReference: "verified-ticket" },
            });
            expect(getStoredDoc("orders", "hold")?.data).toMatchObject({ inventoryReserved: false, deliveryJob: { status: "cancelled" } });
            expect(getStoredDoc("products", "product_hold")?.data.stock).toEqual({ M: 4 });
            expect(listCollectionDocs("auditLogs").filter(e => e.data.action === "boxfox_cancellation_verified")).toHaveLength(1);
        } finally {
            remove.mockRestore();
            vi.unstubAllEnvs();
        }
    });

    it("stops local fulfillment but holds stock when the legacy courier cannot be cancelled on v3", async () => {
        vi.stubEnv("BOXFOX_ENABLED", "true");
        vi.stubEnv("BOXFOX_API_VERSION", "3");
        try {
            const job = { provider: "boxfox", status: "sent", externalId: "legacy", attempts: 1 };
            seedReleaseOrder("cancel_legacy", { deliveryOption: "delivery", deliveryJob: job, paymentStatus: "pending" });
            setStoredDoc("deliveryJobs", "cancel_legacy", job);
            const response = await app.inject({
                method: "PATCH", url: "/v1/admin/orders/cancel_legacy/status",
                headers: { authorization: "Bearer admin-token", "idempotency-key": "legacy-cancel" },
                payload: { status: "cancelled" },
            });
            expect(response.statusCode).toBe(200);
            expect(getStoredDoc("deliveryJobs", "cancel_legacy")?.data).toMatchObject({
                externalId: "legacy", status: "failed_terminal", lastError: expect.stringContaining("unconfirmed"),
            });
            expect(getStoredDoc("orders", "cancel_legacy")?.data).toMatchObject({ status: "cancelled", inventoryReserved: true });
        } finally {
            vi.unstubAllEnvs();
        }
    });

    it("returns reserved stock when an order is cancelled", async () => {
        setStoredDoc("products", "product_1", {
            id: "product_1",
            name: "Mock Product",
            price: 25000,
            salePrice: null,
            status: "active",
            sizes: ["M"],
            stock: { M: 1 },
            images: [],
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("orders", "order_1", {
            id: "order_1",
            userId: "customer_one",
            phone: "+97699112233",
            items: [
                {
                    productId: "product_1",
                    productName: "Mock Product",
                    productImageUrl: null,
                    size: "M",
                    quantity: 1,
                    unitPrice: 25000,
                },
            ],
            deliveryOption: "pickup",
            deliveryAddress: null,
            notes: null,
            subtotal: 25000,
            deliveryFee: 0,
            total: 25000,
            status: "confirmed",
            paymentStatus: "paid",
            paymentMethod: "pickup",
            paymentSession: null,
            inventoryReserved: true,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("payments", "order_1", {
            orderId: "order_1",
            provider: "pickup",
            status: "paid",
            amount: 25000,
            paidAmount: 25000,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });

        const response = await app.inject({
            method: "PATCH",
            url: "/v1/admin/orders/order_1/status",
            headers: {
                authorization: "Bearer admin-token",
                "content-type": "application/json",
                "idempotency-key": "cancel-paid-pickup-order",
            },
            payload: {
                status: "cancelled",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(getStoredDoc("products", "product_1")?.data.stock).toEqual({ M: 2 });
        expect(getStoredDoc("orders", "order_1")?.data.inventoryReserved).toBe(false);
    });

    it("does not cancel a delivered order and put sold stock back", async () => {
        setStoredDoc("products", "product_1", {
            id: "product_1",
            name: "Mock Product",
            price: 25000,
            salePrice: null,
            status: "active",
            sizes: ["M"],
            stock: { M: 0 },
            images: [],
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("orders", "order_1", {
            id: "order_1",
            userId: "customer_one",
            phone: "+97699112233",
            items: [{
                productId: "product_1",
                productName: "Mock Product",
                productImageUrl: null,
                size: "M",
                quantity: 1,
                unitPrice: 25000,
            }],
            deliveryOption: "pickup",
            deliveryAddress: null,
            notes: null,
            subtotal: 25000,
            deliveryFee: 0,
            total: 25000,
            status: "delivered",
            paymentStatus: "paid",
            paymentMethod: "pickup",
            paymentSession: null,
            inventoryReserved: true,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });

        const response = await app.inject({
            method: "PATCH",
            url: "/v1/admin/orders/order_1/status",
            headers: {
                authorization: "Bearer admin-token",
                "content-type": "application/json",
                "idempotency-key": "reject-delivered-order-cancellation",
            },
            payload: {
                status: "cancelled",
            },
        });

        expect(response.statusCode).toBe(409);
        expect(response.json()).toMatchObject({ code: "order_status_terminal" });
        expect(getStoredDoc("orders", "order_1")?.data).toMatchObject({
            status: "delivered",
            inventoryReserved: true,
        });
        expect(getStoredDoc("products", "product_1")?.data.stock).toEqual({ M: 0 });
    });

    it("rejects an admin cancel when the order was delivered after the pre-read", async () => {
        setStoredDoc("products", "product_1", {
            id: "product_1",
            name: "Mock Product",
            price: 25000,
            salePrice: null,
            status: "active",
            sizes: ["M"],
            stock: { M: 0 },
            images: [],
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("orders", "order_1", {
            id: "order_1",
            userId: "customer_one",
            phone: "+97699112233",
            items: [{
                productId: "product_1",
                productName: "Mock Product",
                productImageUrl: null,
                size: "M",
                quantity: 1,
                unitPrice: 25000,
            }],
            deliveryOption: "pickup",
            deliveryAddress: null,
            notes: null,
            subtotal: 25000,
            deliveryFee: 0,
            total: 25000,
            status: "processing",
            paymentStatus: "paid",
            paymentMethod: "pickup",
            paymentSession: null,
            inventoryReserved: true,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });

        const { waitUntilBlocked } = holdTransactionCommits();
        const patchPromise = app.inject({
            method: "PATCH",
            url: "/v1/admin/orders/order_1/status",
            headers: {
                authorization: "Bearer admin-token",
                "content-type": "application/json",
                "idempotency-key": "cancel-racing-delivery",
            },
            payload: { status: "cancelled" },
        });

        // The order is marked delivered while the cancel is about to commit.
        await waitUntilBlocked;
        setStoredDoc("orders", "order_1", { status: "delivered" }, { merge: true });
        await releaseTransactionCommits();

        const response = await patchPromise;
        expect(response.statusCode).toBe(409);
        expect(response.json()).toMatchObject({ code: "order_status_terminal" });
        expect(getStoredDoc("orders", "order_1")?.data).toMatchObject({
            status: "delivered",
            inventoryReserved: true,
        });
        expect(getStoredDoc("products", "product_1")?.data.stock).toEqual({ M: 0 });
    });

    it("does not reactivate a cancelled order without reserving stock again", async () => {
        setStoredDoc("products", "product_1", {
            id: "product_1",
            name: "Mock Product",
            price: 25000,
            salePrice: null,
            status: "active",
            sizes: ["M"],
            stock: { M: 1 },
            images: [],
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("orders", "order_1", {
            id: "order_1",
            userId: "customer_one",
            phone: "+97699112233",
            items: [{
                productId: "product_1",
                productName: "Mock Product",
                productImageUrl: null,
                size: "M",
                quantity: 1,
                unitPrice: 25000,
            }],
            deliveryOption: "pickup",
            deliveryAddress: null,
            notes: null,
            subtotal: 25000,
            deliveryFee: 0,
            total: 25000,
            status: "cancelled",
            paymentStatus: "paid",
            paymentMethod: "pickup",
            paymentSession: null,
            inventoryReserved: false,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });

        const response = await app.inject({
            method: "PATCH",
            url: "/v1/admin/orders/order_1/status",
            headers: {
                authorization: "Bearer admin-token",
                "content-type": "application/json",
                "idempotency-key": "reject-cancelled-order-reactivation",
            },
            payload: {
                status: "confirmed",
            },
        });

        expect(response.statusCode).toBe(409);
        expect(response.json()).toMatchObject({ code: "order_status_terminal" });
        expect(getStoredDoc("orders", "order_1")?.data).toMatchObject({
            status: "cancelled",
            inventoryReserved: false,
        });
        expect(getStoredDoc("products", "product_1")?.data.stock).toEqual({ M: 1 });
    });

    it("removes retained customer contact data when a deleted account order becomes delivered", async () => {
        setStoredDoc("orders", "order_1", {
            id: "order_1",
            userId: "deleted:abcdef1234567890",
            phone: "+97699112233",
            items: [],
            deliveryOption: "pickup",
            deliveryAddress: {
                id: "address_1",
                city: "Ulaanbaatar",
                district: "Test",
                khoroo: "1",
                building: "2",
                apartment: "3",
                isDefault: true,
            },
            notes: "Call me",
            subtotal: 25000,
            deliveryFee: 0,
            total: 25000,
            status: "shipped",
            paymentStatus: "paid",
            paymentMethod: "pickup",
            paymentSession: null,
            inventoryReserved: true,
            customerDataDeletionPending: true,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });

        const response = await app.inject({
            method: "PATCH",
            url: "/v1/admin/orders/order_1/status",
            headers: {
                authorization: "Bearer admin-token",
                "content-type": "application/json",
                "idempotency-key": "complete-deleted-customer-order",
            },
            payload: {
                status: "delivered",
            },
        });

        expect(getStoredDoc("notifications", "order_status_order_1_delivered")).toBeUndefined();
        expect(response.statusCode).toBe(200);
        expect(getStoredDoc("orders", "order_1")?.data).toMatchObject({
            status: "delivered",
            phone: "00000000",
            deliveryAddress: null,
            notes: null,
            customerDataDeleted: true,
            customerDataDeletionPending: false,
        });
    });

    it("uses paid-order finalization when admins mark qpay orders paid", async () => {
        setStoredDoc("products", "product_1", {
            id: "product_1",
            name: "Mock Product",
            price: 25000,
            salePrice: null,
            status: "active",
            sizes: ["M"],
            stock: { M: 3 },
            images: [],
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("orders", "order_1", {
            id: "order_1",
            userId: "customer_one",
            phone: "+97699112233",
            items: [
                {
                    productId: "product_1",
                    productName: "Mock Product",
                    productImageUrl: null,
                    size: "M",
                    quantity: 2,
                    unitPrice: 25000,
                },
            ],
            deliveryOption: "pickup",
            deliveryAddress: null,
            notes: null,
            subtotal: 50000,
            deliveryFee: 0,
            total: 50000,
            status: "pending",
            paymentStatus: "awaiting_payment",
            paymentMethod: "qpay",
            paymentSession: {
                provider: "qpay",
                invoiceId: "invoice_1",
                status: "awaiting_payment",
                paidAmount: null,
                deepLinks: [],
                updatedAt: nextTimestamp(),
                expiresAt: nextTimestamp(),
            },
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("payments", "order_1", {
            orderId: "order_1",
            provider: "qpay",
            invoiceId: "invoice_1",
            status: "awaiting_payment",
            amount: 50000,
            paidAmount: null,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });

        markQPayInvoicePaid(50000);

        const response = await app.inject({
            method: "PATCH",
            url: "/v1/admin/orders/order_1/status",
            headers: {
                authorization: "Bearer admin-token",
                "content-type": "application/json",
                "idempotency-key": "verify-paid-qpay-order",
            },
            payload: {
                status: "confirmed",
                paymentStatus: "paid",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(getStoredDoc("products", "product_1")?.data.stock).toEqual({ M: 1 });
        expect(getStoredDoc("orders", "order_1")?.data).toMatchObject({
            paymentStatus: "paid",
            status: "confirmed",
            inventoryReserved: true,
        });
        expect(getStoredDoc("payments", "order_1")?.data).toMatchObject({
            status: "paid",
            paidAmount: 50000,
        });
    });

    it("rejects staff attempts to change payment status", async () => {
        const response = await app.inject({
            method: "PATCH",
            url: "/v1/admin/orders/order_1/status",
            headers: {
                authorization: "Bearer staff-token",
                "content-type": "application/json",
            },
            payload: {
                status: "confirmed",
                paymentStatus: "paid",
            },
        });

        expect(response.statusCode).toBe(403);
        expect(response.json()).toMatchObject({
            error: "Only admins can change payment status",
        });
    });

    it("does not queue Boxfox or confirmed notifications when admins mark a qpay delivery order paid and cancelled together", async () => {
        const previousBoxfoxEnabled = process.env.BOXFOX_ENABLED;
        process.env.BOXFOX_ENABLED = "true";
        setStoredDoc("products", "product_1", {
            id: "product_1",
            name: "Mock Product",
            price: 25000,
            salePrice: null,
            status: "active",
            sizes: ["M"],
            stock: { M: 0 },
            images: [],
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("orders", "order_1", {
            id: "order_1",
            userId: "customer_one",
            phone: "+97699112233",
            items: [
                {
                    productId: "product_1",
                    productName: "Mock Product",
                    productImageUrl: null,
                    size: "M",
                    quantity: 1,
                    unitPrice: 25000,
                },
            ],
            deliveryOption: "delivery",
            deliveryAddress: {
                id: "addr_1",
                city: "Улаанбаатар",
                district: "District",
                districtId: 1,
                khoroo: "Khoroo",
                horooId: 1,
                building: "Building",
                apartment: "12",
                isDefault: true,
            },
            notes: null,
            subtotal: 25000,
            deliveryFee: 6000,
            total: 31000,
            status: "pending",
            paymentStatus: "awaiting_payment",
            paymentMethod: "qpay",
            paymentSession: {
                provider: "qpay",
                invoiceId: "invoice_1",
                status: "awaiting_payment",
                paidAmount: null,
                deepLinks: [],
                updatedAt: nextTimestamp(),
                expiresAt: nextTimestamp(),
            },
            inventoryReserved: true,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("payments", "order_1", {
            orderId: "order_1",
            provider: "qpay",
            invoiceId: "invoice_1",
            status: "awaiting_payment",
            amount: 31000,
            paidAmount: null,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        markQPayInvoicePaid(31000);

        try {
            const response = await app.inject({
                method: "PATCH",
                url: "/v1/admin/orders/order_1/status",
                headers: {
                    authorization: "Bearer admin-token",
                    "content-type": "application/json",
                    "idempotency-key": "verify-and-cancel-paid-qpay-order",
                },
                payload: {
                    status: "cancelled",
                    paymentStatus: "paid",
                },
            });

            expect(response.statusCode).toBe(200);
            expect(getStoredDoc("products", "product_1")?.data.stock).toEqual({ M: 1 });
            expect(getStoredDoc("orders", "order_1")?.data).toMatchObject({
                status: "cancelled",
                paymentStatus: "paid",
                inventoryReserved: false,
                paymentSession: expect.objectContaining({
                    status: "paid",
                }),
            });
            expect(getStoredDoc("payments", "order_1")?.data).toMatchObject({
                status: "paid",
                paidAmount: 31000,
            });
            expect(getStoredDoc("orders", "order_1")?.data.refundRequest).toMatchObject({
                status: "requested",
                amount: 31000,
            });
            expect(getStoredDoc("deliveryJobs", "order_1")).toBeUndefined();
            expect(getStoredDoc("notifications", "order_status_order_1_confirmed")).toBeUndefined();
            expect(getStoredDoc("notifications", "order_status_order_1_cancelled")).toBeTruthy();
        } finally {
            if (previousBoxfoxEnabled == null) {
                delete process.env.BOXFOX_ENABLED;
            } else {
                process.env.BOXFOX_ENABLED = previousBoxfoxEnabled;
            }
        }
    });

    it("creates only one refund request when concurrent admins race", async () => {
        setStoredDoc("orders", "order_1", {
            id: "order_1",
            userId: "customer_one",
            phone: "+97699112233",
            items: [
                {
                    productId: "product_1",
                    productName: "Mock Product",
                    productImageUrl: null,
                    size: "M",
                    quantity: 1,
                    unitPrice: 25000,
                },
            ],
            deliveryOption: "pickup",
            deliveryAddress: null,
            notes: null,
            subtotal: 25000,
            deliveryFee: 0,
            total: 25000,
            status: "delivered",
            paymentStatus: "paid",
            paymentMethod: "qpay",
            paymentSession: null,
            inventoryReserved: true,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("payments", "order_1", {
            orderId: "order_1",
            provider: "qpay",
            status: "paid",
            amount: 25000,
            paidAmount: 25000,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        holdDocReads("orders", "order_1");

        const first = app.inject({
            method: "POST",
            url: "/v1/admin/orders/order_1/refund-request",
            headers: {
                authorization: "Bearer admin-token",
                "content-type": "application/json",
                "idempotency-key": "refund-race-one",
            },
            payload: {
                reason: "wrong_size",
                amount: 25000,
                externalReference: "refund-ref-one",
            },
        });
        const second = app.inject({
            method: "POST",
            url: "/v1/admin/orders/order_1/refund-request",
            headers: {
                authorization: "Bearer admin-token",
                "content-type": "application/json",
                "idempotency-key": "refund-race-two",
            },
            payload: {
                reason: "customer_changed_mind",
                amount: 25000,
                externalReference: "refund-ref-two",
            },
        });

        const [firstResponse, secondResponse] = await Promise.all([first, second]);
        const accepted = [firstResponse, secondResponse].find((response) => response.statusCode === 200)?.json<StoredDoc>();
        const storedRefund = getStoredDoc("orders", "order_1")?.data.refundRequest;

        expect([firstResponse.statusCode, secondResponse.statusCode].sort()).toEqual([200, 409]);
        expect(accepted).toBeDefined();
        expect(storedRefund).toEqual(accepted);
        expect(getStoredDoc("payments", "order_1")?.data.refundRequest).toEqual(accepted);
        expect(listCollectionDocs("orderEvents").filter((event) => event.data.type === "refund_requested")).toHaveLength(1);
        expect(listCollectionDocs("auditLogs").filter((event) => event.data.action === "refund_requested")).toHaveLength(1);
    });

    it("rejects a webhook invoice belonging to another order before contacting QPay", async () => {
        const orderA = seedReleaseOrder("binding_a", { status: "pending", paymentStatus: "awaiting_payment" });
        const orderB = seedReleaseOrder("binding_b", { status: "pending", paymentStatus: "awaiting_payment" });
        markQPayInvoicePaid(25000);
        const response = await app.inject({
            method: "POST",
            url: "/v1/webhooks/qpay",
            headers: { "x-webhook-secret": "qpay-test-secret" },
            payload: { orderId: orderA.orderId, invoice_id: orderB.invoiceId },
        });
        expect(response.statusCode).toBe(409);
        expect(response.json()).toMatchObject({ code: "qpay_invoice_mismatch" });
        expect(checkedQPayInvoiceIds).toEqual([]);
        expect(getStoredDoc("orders", orderA.orderId)?.data.paymentStatus).toBe("awaiting_payment");
        expect(getStoredDoc("orders", orderB.orderId)?.data.paymentStatus).toBe("awaiting_payment");
    });

    it("fails closed when the saved order and payment invoices disagree", async () => {
        const order = seedReleaseOrder("invoice_conflict", { status: "pending", paymentStatus: "awaiting_payment" });
        setStoredDoc("payments", order.orderId, { invoiceId: "another_invoice" }, { merge: true });
        markQPayInvoicePaid(25000);
        const response = await app.inject({
            method: "POST",
            url: "/v1/webhooks/qpay",
            headers: { "x-webhook-secret": "qpay-test-secret" },
            payload: { orderId: order.orderId, invoice_id: order.invoiceId },
        });
        expect(response.statusCode).toBe(409);
        expect(checkedQPayInvoiceIds).toEqual([]);
        expect(getStoredDoc("orders", order.orderId)?.data.paymentStatus).toBe("awaiting_payment");
    });

    it("does not treat a payload invoice as a substitute for an unsaved invoice", async () => {
        const order = seedReleaseOrder("missing_invoice", { status: "pending", paymentStatus: "pending", paymentSession: null });
        setStoredDoc("payments", order.orderId, { invoiceId: null }, { merge: true });
        markQPayInvoicePaid(25000);
        const response = await app.inject({
            method: "POST", url: "/v1/webhooks/qpay",
            headers: { "x-webhook-secret": "qpay-test-secret" },
            payload: { orderId: order.orderId, invoice_id: "unbound_invoice" },
        });
        expect(response.statusCode).toBe(200);
        expect(checkedQPayInvoiceIds).toEqual([]);
        expect(getStoredDoc("orders", order.orderId)?.data.paymentStatus).toBe("pending");
    });

    it("attaches a missing refund settlement reference once and preserves the original request", async () => {
        const order = seedReleaseOrder("refund_reference");
        const url = `/v1/admin/orders/${order.orderId}/refund-request`;
        const created = await app.inject({ method: "POST", url,
            headers: { authorization: "Bearer admin-token", "idempotency-key": "create_refund" },
            payload: { reason: "wrong_size", amount: 25000 },
        });
        expect(created.statusCode).toBe(200);
        for (const key of ["attach_reference", "repeat_reference"]) {
            const updated = await app.inject({ method: "POST", url,
                headers: { authorization: "Bearer admin-token", "idempotency-key": key },
                payload: { reason: "wrong_size", amount: 25000, externalReference: "  local-settlement  " },
            });
            expect(updated.statusCode).toBe(200);
            expect(updated.json()).toMatchObject({ ...created.json(), externalReference: "local-settlement" });
        }
        const conflict = await app.inject({ method: "POST", url,
            headers: { authorization: "Bearer admin-token", "idempotency-key": "overwrite_reference" },
            payload: { reason: "wrong_size", externalReference: "another-settlement" },
        });
        expect(conflict.statusCode).toBe(409);
        expect(getStoredDoc("payments", order.orderId)?.data.refundRequest).toEqual(getStoredDoc("orders", order.orderId)?.data.refundRequest);
        expect(listCollectionDocs("auditLogs").filter((entry) => entry.data.action === "refund_reference_updated")).toHaveLength(1);
    });

    it.each(["shipped", "delivered"])("settles a %s refund without restocking or reopening it on payment replay", async (orderStatus) => {
        const order = seedReleaseOrder(`refund_${orderStatus}`, { status: orderStatus });
        const requested = await app.inject({ method: "POST", url: `/v1/admin/orders/${order.orderId}/refund-request`,
            headers: { authorization: "Bearer admin-token", "idempotency-key": "refund_request" },
            payload: { reason: "returned_goods", amount: 25000, externalReference: "local-settlement" },
        });
        expect(requested.statusCode).toBe(200);
        for (const key of ["settle_refund", "repeat_settlement"]) {
            const response = await app.inject({ method: "PATCH", url: `/v1/admin/orders/${order.orderId}/status`,
                headers: { authorization: "Bearer admin-token", "idempotency-key": key },
                payload: { status: "cancelled", paymentStatus: "refunded" },
            });
            expect(response.statusCode).toBe(200);
            expect(response.json()).toMatchObject({ status: orderStatus, paymentStatus: "refunded", refundRequest: { status: "confirmed" }, paymentSession: { status: "refunded" } });
        }
        markQPayInvoicePaid(25000);
        const poll = await app.inject({ method: "GET", url: `/v1/orders/${order.orderId}/payment-status`, headers: { authorization: "Bearer customer-one-token" } });
        expect(poll.statusCode).toBe(200);
        const webhook = await app.inject({ method: "POST", url: "/v1/webhooks/qpay", headers: { "x-webhook-secret": "qpay-test-secret" }, payload: { orderId: order.orderId, invoice_id: order.invoiceId } });
        expect(webhook.statusCode).toBe(200);
        expect(getStoredDoc("orders", order.orderId)?.data).toMatchObject({ status: orderStatus, paymentStatus: "refunded" });
        expect(getStoredDoc("products", order.productId)?.data.stock).toEqual({ M: 3 });
        expect(listCollectionDocs("orderEvents").filter((event) => event.data.type === "refund_confirmed")).toHaveLength(1);
    });

    it("settles an overpayment refund without cancelling fulfillment or refunding the entire purchase", async () => {
        const order = seedReleaseOrder("partial_refund", {}, 30000);
        const requested = await app.inject({ method: "POST", url: `/v1/admin/orders/${order.orderId}/refund-request`,
            headers: { authorization: "Bearer admin-token", "idempotency-key": "partial_request" },
            payload: { reason: "overpayment", amount: 5000, externalReference: "local-overpayment-settlement" },
        });
        expect(requested.statusCode).toBe(200);
        const response = await app.inject({ method: "PATCH", url: `/v1/admin/orders/${order.orderId}/status`,
            headers: { authorization: "Bearer admin-token", "idempotency-key": "partial_confirm" },
            payload: { status: "cancelled", paymentStatus: "refunded" },
        });
        expect(response.statusCode).toBe(200);
        expect(response.json()).toMatchObject({ status: "confirmed", paymentStatus: "paid", refundRequest: { status: "confirmed", amount: 5000 } });
        expect(getStoredDoc("products", order.productId)?.data.stock).toEqual({ M: 3 });
        expect(getStoredDoc("orders", order.orderId)?.data.inventoryReserved).toBe(true);
    });

    it.each(["confirmed", "delivered"])("settles a %s refund after account deletion without restoring customer data", async (orderStatus) => {
        const delivered = orderStatus === "delivered";
        const deletedUserId = "deleted:abcdef1234567890";
        const order = seedReleaseOrder(`deleted_refund_${orderStatus}`, {
            userId: deletedUserId,
            status: orderStatus,
            phone: delivered ? "00000000" : "+97699112233",
            deliveryAddress: delivered ? null : {
                id: "deleted_customer_address", city: "Ulaanbaatar", district: "Test", khoroo: "1",
                building: "2", apartment: "3", isDefault: true,
            },
            notes: delivered ? null : "Retained until fulfillment ends",
            customerDataDeleted: delivered,
            customerDataDeletionPending: !delivered,
        });
        setStoredDoc("payments", order.orderId, { userId: deletedUserId }, { merge: true });
        const requested = await app.inject({ method: "POST", url: `/v1/admin/orders/${order.orderId}/refund-request`,
            headers: { authorization: "Bearer admin-token", "idempotency-key": "deleted_refund_request" },
            payload: { reason: "returned_goods", amount: 25000, externalReference: "local-deleted-customer-settlement" },
        });
        expect(requested.statusCode).toBe(200);
        for (const key of ["deleted_refund_confirm", "deleted_refund_repeat"]) {
            const response = await app.inject({ method: "PATCH", url: `/v1/admin/orders/${order.orderId}/status`,
                headers: { authorization: "Bearer admin-token", "idempotency-key": key },
                payload: { status: "cancelled", paymentStatus: "refunded" },
            });
            expect(response.statusCode).toBe(200);
            expect(getStoredDoc("orders", order.orderId)?.data).toMatchObject({
                userId: deletedUserId, status: delivered ? "delivered" : "cancelled", paymentStatus: "refunded",
                phone: "00000000", deliveryAddress: null, notes: null,
                customerDataDeleted: true, customerDataDeletionPending: false,
                refundRequest: { status: "confirmed" },
            });
        }
        expect(getStoredDoc("payments", order.orderId)?.data).toMatchObject({ userId: deletedUserId, status: "refunded" });
        expect(getStoredDoc("products", order.productId)?.data.stock).toEqual({ M: delivered ? 3 : 4 });
        expect(listCollectionDocs("orderEvents").filter((event) => event.data.type === "refund_confirmed")).toHaveLength(1);
    });

    it.each(["pickup", "checkout/qpay"])("preserves selected colors through %s checkout and validates cached cart hashes", async (route) => {
        const seeded = seedReleaseOrder("color_cart");
        const payload = {
            items: [
                { productId: seeded.productId, size: "M", color: "red", quantity: 1 },
                { productId: seeded.productId, size: "M", color: "black", quantity: 1 },
            ],
            ...(route === "checkout/qpay" ? { deliveryOption: "pickup" } : {}),
        };
        const headers = { authorization: "Bearer customer-one-token", "idempotency-key": "color_checkout" };
        const original = await app.inject({ method: "POST", url: `/v1/orders/${route}`, headers, payload });
        expect(original.statusCode).toBe(200);
        expect(original.json()).toMatchObject({ items: [{ color: "red" }, { color: "black" }] });
        const exact = await app.inject({ method: "POST", url: `/v1/orders/${route}`, headers, payload });
        expect(exact.statusCode).toBe(200);
        expect(exact.json()).toEqual(original.json());
        const changed = await app.inject({ method: "POST", url: `/v1/orders/${route}`, headers, payload: { ...payload, items: [payload.items[0]] } });
        expect(changed.statusCode).toBe(409);
        expect(changed.json()).toMatchObject({ code: "idempotency_payload_mismatch" });
        expect(getStoredDoc("products", seeded.productId)?.data.stock).toEqual({ M: 1 });
    });

    it("validates a legacy completed checkout against its persisted request hash", async () => {
        const seeded = seedReleaseOrder("legacy_checkout");
        const payload = { items: [{ productId: seeded.productId, size: "M", quantity: 1 }] };
        const headers = { authorization: "Bearer customer-one-token", "idempotency-key": "legacy_checkout" };
        const original = await app.inject({ method: "POST", url: "/v1/orders/pickup", headers, payload });
        expect(original.statusCode).toBe(200);
        const entry = listCollectionDocs("opsState").find((doc) => doc.data.scope === "checkout:pickup");
        expect(entry).toBeDefined();
        if (!entry) throw new Error("Missing checkout idempotency record");
        delete entry.data.requestHash;
        setStoredDoc("opsState", entry.id, entry.data);
        const exact = await app.inject({ method: "POST", url: "/v1/orders/pickup", headers, payload });
        expect(exact.statusCode).toBe(200);
        expect(exact.json()).toEqual(original.json());
        const changed = await app.inject({ method: "POST", url: "/v1/orders/pickup", headers, payload: { items: [{ ...payload.items[0], quantity: 2 }] } });
        expect(changed.statusCode).toBe(409);
        expect(getStoredDoc("products", seeded.productId)?.data.stock).toEqual({ M: 2 });
        const orderId = original.json<{ id: string }>().id;
        const savedOrder = getStoredDoc("orders", orderId);
        if (!savedOrder) throw new Error("Missing checkout order");
        const legacyOrder = { ...savedOrder.data };
        delete legacyOrder.checkoutRequestHash;
        setStoredDoc("orders", orderId, legacyOrder);
        const unverifiable = await app.inject({ method: "POST", url: "/v1/orders/pickup", headers, payload });
        expect(unverifiable.statusCode).toBe(409);
        expect(unverifiable.json()).toMatchObject({ code: "idempotency_payload_mismatch" });
        expect(getStoredDoc("products", seeded.productId)?.data.stock).toEqual({ M: 2 });
    });

    it("rejects an unavailable color without creating an invoice", async () => {
        const seeded = seedReleaseOrder("invalid_color");
        const response = await app.inject({ method: "POST", url: "/v1/orders/checkout/qpay",
            headers: { authorization: "Bearer customer-one-token", "idempotency-key": "invalid_color" },
            payload: { items: [{ productId: seeded.productId, size: "M", color: "unavailable", quantity: 1 }], deliveryOption: "pickup" },
        });
        expect(response.statusCode).toBe(400);
        expect(response.json()).toMatchObject({ code: "product_color_invalid" });
        expect(fetchMock).not.toHaveBeenCalled();
    });

    it.each([undefined, []])("rejects a supplied color when the catalog palette is %j", async (colors) => {
        const seeded = seedReleaseOrder("colorless_product");
        const product = getStoredDoc("products", seeded.productId);
        if (!product) throw new Error("Missing checkout product");
        const data = { ...product.data };
        if (colors === undefined) delete data.colors;
        else data.colors = colors;
        setStoredDoc("products", seeded.productId, data);
        const response = await app.inject({ method: "POST", url: "/v1/orders/checkout/qpay",
            headers: { authorization: "Bearer customer-one-token", "idempotency-key": "colorless_product" },
            payload: { items: [{ productId: seeded.productId, size: "M", color: "unlisted", quantity: 1 }], deliveryOption: "pickup" },
        });
        expect(response.statusCode).toBe(400);
        expect(response.json()).toMatchObject({ code: "product_color_invalid" });
        expect(getStoredDoc("products", seeded.productId)?.data.stock).toEqual({ M: 3 });
        expect(fetchMock).not.toHaveBeenCalled();
    });

    it("keeps colorless products purchasable without a selected color", async () => {
        const seeded = seedReleaseOrder("colorless_checkout");
        const product = getStoredDoc("products", seeded.productId);
        if (!product) throw new Error("Missing checkout product");
        setStoredDoc("products", seeded.productId, { ...product.data, colors: [] });
        const response = await app.inject({ method: "POST", url: "/v1/orders/pickup",
            headers: { authorization: "Bearer customer-one-token", "idempotency-key": "colorless_checkout" },
            payload: { items: [{ productId: seeded.productId, size: "M", quantity: 1 }] },
        });
        expect(response.statusCode).toBe(200);
        expect(response.json()).toMatchObject({ items: [{ color: null }] });
        expect(getStoredDoc("products", seeded.productId)?.data.stock).toEqual({ M: 2 });
    });

    it("sets the settlement reference on an auto-created refund request so it can be confirmed", async () => {
        setStoredDoc("orders", "order_1", {
            id: "order_1",
            userId: "customer_one",
            phone: "+97699112233",
            items: [],
            deliveryOption: "pickup",
            deliveryAddress: null,
            notes: null,
            subtotal: 25000,
            deliveryFee: 0,
            total: 25000,
            status: "cancelled",
            paymentStatus: "paid",
            paymentMethod: "qpay",
            paymentSession: { provider: "qpay", status: "paid", paidAmount: 25000 },
            refundRequest: {
                orderId: "order_1",
                requestedBy: "system:qpay",
                reason: "Payment completed after the order was cancelled",
                notes: null,
                amount: 25000,
                externalReference: null,
                status: "requested",
                createdAt: "2025-01-01T00:00:00.000Z",
                confirmedAt: null,
            },
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });

        const response = await app.inject({
            method: "POST",
            url: "/v1/admin/orders/order_1/refund-request",
            headers: {
                authorization: "Bearer admin-token",
                "content-type": "application/json",
                "idempotency-key": "refund-reference-update",
            },
            payload: { reason: "late_payment", externalReference: "bank-ref-1" },
        });
        expect(response.statusCode).toBe(200);
        expect(response.json()).toMatchObject({ externalReference: "bank-ref-1", status: "requested", requestedBy: "system:qpay" });
        expect(getStoredDoc("payments", "order_1")?.data.refundRequest).toMatchObject({ externalReference: "bank-ref-1" });

        const confirm = await app.inject({
            method: "PATCH",
            url: "/v1/admin/orders/order_1/status",
            headers: {
                authorization: "Bearer admin-token",
                "content-type": "application/json",
                "idempotency-key": "refund-reference-confirm",
            },
            payload: { status: "cancelled", paymentStatus: "refunded" },
        });
        expect(confirm.statusCode).toBe(200);
        expect(confirm.json()).toMatchObject({
            status: "cancelled",
            paymentStatus: "refunded",
            refundRequest: { status: "confirmed", externalReference: "bank-ref-1" },
        });
    });

    it("confirms an overpayment refund without cancelling the order or releasing stock", async () => {
        setStoredDoc("products", "product_1", {
            id: "product_1",
            name: "Mock Product",
            price: 25000,
            salePrice: null,
            status: "active",
            sizes: ["M"],
            stock: { M: 0 },
            images: [],
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("orders", "order_1", {
            id: "order_1",
            userId: "customer_one",
            phone: "+97699112233",
            items: [{
                productId: "product_1",
                productName: "Mock Product",
                productImageUrl: null,
                size: "M",
                quantity: 1,
                unitPrice: 25000,
            }],
            deliveryOption: "pickup",
            deliveryAddress: null,
            notes: null,
            subtotal: 25000,
            deliveryFee: 0,
            total: 25000,
            status: "delivered",
            paymentStatus: "paid",
            paymentMethod: "qpay",
            paymentSession: { provider: "qpay", status: "paid", paidAmount: 30000 },
            inventoryReserved: true,
            refundRequest: {
                orderId: "order_1",
                requestedBy: "system:qpay",
                reason: "QPay payment exceeded the order total",
                notes: null,
                amount: 5000,
                externalReference: "bank-ref-2",
                status: "requested",
                createdAt: "2025-01-01T00:00:00.000Z",
                confirmedAt: null,
            },
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });

        const response = await app.inject({
            method: "PATCH",
            url: "/v1/admin/orders/order_1/status",
            headers: {
                authorization: "Bearer admin-token",
                "content-type": "application/json",
                "idempotency-key": "refund-overpayment-confirm",
            },
            payload: { status: "cancelled", paymentStatus: "refunded" },
        });

        expect(response.statusCode).toBe(200);
        expect(getStoredDoc("orders", "order_1")?.data).toMatchObject({
            status: "delivered",
            paymentStatus: "paid",
            inventoryReserved: true,
            refundRequest: { status: "confirmed", amount: 5000 },
        });
        expect(getStoredDoc("payments", "order_1")?.data.refundRequest).toMatchObject({ status: "confirmed" });
        expect(getStoredDoc("products", "product_1")?.data.stock).toEqual({ M: 0 });
    });

    it.each([undefined, null, 0, 25001])("rejects an invalid refund amount of %s", async (amount) => {
        setStoredDoc("orders", "order_1", {
            id: "order_1",
            userId: "customer_one",
            phone: "+97699112233",
            items: [],
            deliveryOption: "pickup",
            deliveryAddress: null,
            notes: null,
            subtotal: 25000,
            deliveryFee: 0,
            total: 25000,
            status: "delivered",
            paymentStatus: "paid",
            paymentMethod: "qpay",
            paymentSession: null,
            inventoryReserved: true,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });

        const response = await app.inject({
            method: "POST",
            url: "/v1/admin/orders/order_1/refund-request",
            headers: {
                authorization: "Bearer admin-token",
                "content-type": "application/json",
                "idempotency-key": `refund-invalid-${amount}`,
            },
            payload: {
                reason: "customer_changed_mind",
                amount,
                externalReference: "refund-ref",
            },
        });

        expect(response.statusCode).toBe(400);
        expect(response.json()).toMatchObject({ code: "refund_amount_invalid" });
        expect(getStoredDoc("orders", "order_1")?.data.refundRequest).toBeUndefined();
    });

    it("archives and unarchives delivered customer orders without deleting them", async () => {
        setStoredDoc("orders", "order_1", {
            userId: "customer_one",
            phone: "+97699112233",
            items: [
                {
                    productId: "product_1",
                    productName: "Mock Product",
                    productImageUrl: "https://cdn.example.invalid/product.jpg",
                    size: "M",
                    quantity: 1,
                    unitPrice: 25000,
                },
            ],
            deliveryOption: "pickup",
            deliveryAddress: null,
            notes: null,
            subtotal: 25000,
            deliveryFee: 0,
            total: 25000,
            status: "delivered",
            paymentStatus: "paid",
            paymentMethod: "pickup",
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });

        const archiveResponse = await app.inject({
            method: "POST",
            url: "/v1/orders/order_1/archive",
            headers: {
                authorization: "Bearer customer-one-token",
            },
        });

        expect(archiveResponse.statusCode).toBe(200);
        expect(archiveResponse.json()).toEqual({ ok: true });
        expect(getStoredDoc("orders", "order_1")?.data.customerArchivedAt).toBeTruthy();

        const unarchiveResponse = await app.inject({
            method: "POST",
            url: "/v1/orders/order_1/unarchive",
            headers: {
                authorization: "Bearer customer-one-token",
            },
        });

        expect(unarchiveResponse.statusCode).toBe(200);
        expect(unarchiveResponse.json()).toEqual({ ok: true });
        expect(getStoredDoc("orders", "order_1")?.data.customerArchivedAt).toBeNull();
        expect(getStoredDoc("orders", "order_1")?.data.status).toBe("delivered");
    });

    it("rejects hiding active orders from customer history", async () => {
        setStoredDoc("orders", "order_1", {
            userId: "customer_one",
            phone: "+97699112233",
            items: [
                {
                    productId: "product_1",
                    productName: "Mock Product",
                    productImageUrl: "https://cdn.example.invalid/product.jpg",
                    size: "M",
                    quantity: 1,
                    unitPrice: 25000,
                },
            ],
            deliveryOption: "pickup",
            deliveryAddress: null,
            notes: null,
            subtotal: 25000,
            deliveryFee: 0,
            total: 25000,
            status: "confirmed",
            paymentStatus: "paid",
            paymentMethod: "pickup",
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });

        const response = await app.inject({
            method: "POST",
            url: "/v1/orders/order_1/archive",
            headers: {
                authorization: "Bearer customer-one-token",
            },
        });

        expect(response.statusCode).toBe(400);
        expect(response.json()).toMatchObject({
            code: "order_archive_not_allowed",
        });
        expect(getStoredDoc("orders", "order_1")?.data.customerArchivedAt).toBeUndefined();
    });

    it("prevents customers from archiving someone else's order", async () => {
        setStoredDoc("orders", "order_1", {
            userId: "customer_one",
            phone: "+97699112233",
            items: [
                {
                    productId: "product_1",
                    productName: "Mock Product",
                    productImageUrl: null,
                    size: "M",
                    quantity: 1,
                    unitPrice: 25000,
                },
            ],
            deliveryOption: "pickup",
            deliveryAddress: null,
            notes: null,
            subtotal: 25000,
            deliveryFee: 0,
            total: 25000,
            status: "confirmed",
            paymentStatus: "paid",
            paymentMethod: "pickup",
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });

        const response = await app.inject({
            method: "POST",
            url: "/v1/orders/order_1/archive",
            headers: {
                authorization: "Bearer customer-two-token",
            },
        });

        expect(response.statusCode).toBe(403);
        expect(getStoredDoc("orders", "order_1")?.data.customerArchivedAt).toBeUndefined();
    });

    it("filters archived orders out of the default customer list and keeps detail readable", async () => {
        setStoredDoc("orders", "order_active", {
            userId: "customer_one",
            phone: "+97699112233",
            items: [
                {
                    productId: "product_1",
                    productName: "Live Product",
                    productImageUrl: "https://cdn.example.invalid/live.jpg",
                    size: "M",
                    quantity: 1,
                    unitPrice: 25000,
                },
            ],
            deliveryOption: "pickup",
            deliveryAddress: null,
            notes: null,
            subtotal: 25000,
            deliveryFee: 0,
            total: 25000,
            status: "confirmed",
            paymentStatus: "paid",
            paymentMethod: "pickup",
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("orders", "order_archived", {
            userId: "customer_one",
            phone: "+97699112233",
            items: [
                {
                    productId: "product_2",
                    productName: "Archived Product",
                    productImageUrl: "https://cdn.example.invalid/archived.jpg",
                    size: "L",
                    quantity: 1,
                    unitPrice: 30000,
                },
            ],
            deliveryOption: "pickup",
            deliveryAddress: null,
            notes: null,
            subtotal: 30000,
            deliveryFee: 0,
            total: 30000,
            status: "delivered",
            paymentStatus: "paid",
            paymentMethod: "pickup",
            customerArchivedAt: nextTimestamp(),
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });

        const activeResponse = await app.inject({
            method: "GET",
            url: "/v1/orders",
            headers: {
                authorization: "Bearer customer-one-token",
            },
        });
        const archivedResponse = await app.inject({
            method: "GET",
            url: "/v1/orders?archived=true",
            headers: {
                authorization: "Bearer customer-one-token",
            },
        });
        const archivedFalseResponse = await app.inject({
            method: "GET",
            url: "/v1/orders?archived=false",
            headers: {
                authorization: "Bearer customer-one-token",
            },
        });
        const archivedZeroResponse = await app.inject({
            method: "GET",
            url: "/v1/orders?archived=0",
            headers: {
                authorization: "Bearer customer-one-token",
            },
        });
        const detailResponse = await app.inject({
            method: "GET",
            url: "/v1/orders/order_archived",
            headers: {
                authorization: "Bearer customer-one-token",
            },
        });

        expect(activeResponse.statusCode).toBe(200);
        expect(activeResponse.json().map((order: { id: string }) => order.id)).toEqual(["order_active"]);
        expect(archivedResponse.statusCode).toBe(200);
        expect(archivedResponse.json().map((order: { id: string }) => order.id)).toEqual(["order_archived"]);
        expect(archivedFalseResponse.statusCode).toBe(200);
        expect(archivedFalseResponse.json().map((order: { id: string }) => order.id)).toEqual(["order_active"]);
        expect(archivedZeroResponse.statusCode).toBe(200);
        expect(archivedZeroResponse.json().map((order: { id: string }) => order.id)).toEqual(["order_active"]);
        expect(detailResponse.statusCode).toBe(200);
        expect(detailResponse.json()).toMatchObject({
            id: "order_archived",
            customerArchivedAt: expect.any(String),
        });
    });

    it("treats archived delivered orders as verified purchases for reviews", async () => {
        setStoredDoc("orders", "order_archived_review", {
            userId: "customer_one",
            phone: "+97699112233",
            items: [
                {
                    productId: "product_1",
                    productName: "Reviewable Product",
                    productImageUrl: "https://cdn.example.invalid/review.jpg",
                    size: "M",
                    quantity: 1,
                    unitPrice: 25000,
                },
            ],
            deliveryOption: "pickup",
            deliveryAddress: null,
            notes: null,
            subtotal: 25000,
            deliveryFee: 0,
            total: 25000,
            status: "delivered",
            paymentStatus: "paid",
            paymentMethod: "pickup",
            customerArchivedAt: nextTimestamp(),
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });

        const response = await app.inject({
            method: "POST",
            url: "/v1/reviews",
            headers: {
                authorization: "Bearer customer-one-token",
                "content-type": "application/json",
            },
            payload: {
                productId: "product_1",
                userName: "Customer One",
                rating: 5,
                title: "Great",
                comment: "Still counts after archive",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toMatchObject({
            productId: "product_1",
            isVerifiedPurchase: true,
        });
    });

    it("allows only one concurrent review per customer and product", async () => {
        setStoredDoc("orders", "order_reviewable", {
            userId: "customer_one",
            phone: "+97699112233",
            items: [
                {
                    productId: "product_1",
                    productName: "Reviewable Product",
                    productImageUrl: "https://cdn.example.invalid/review.jpg",
                    size: "M",
                    quantity: 1,
                    unitPrice: 25000,
                },
            ],
            deliveryOption: "pickup",
            deliveryAddress: null,
            notes: null,
            subtotal: 25000,
            deliveryFee: 0,
            total: 25000,
            status: "delivered",
            paymentStatus: "paid",
            paymentMethod: "pickup",
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        holdDuplicateReviewQueries();
        const request = {
            method: "POST" as const,
            url: "/v1/reviews",
            headers: {
                authorization: "Bearer customer-one-token",
                "content-type": "application/json",
            },
            payload: {
                productId: "product_1",
                userName: "Customer One",
                rating: 5,
                title: "Great",
                comment: "Only one review should be created",
            },
        };

        const [first, second] = await Promise.all([
            app.inject(request),
            app.inject(request),
        ]);
        const statuses = [first.statusCode, second.statusCode].sort();

        expect(statuses).toEqual([200, 400]);
        expect([first.json(), second.json()]).toEqual(expect.arrayContaining([
            expect.objectContaining({ productId: "product_1" }),
            expect.objectContaining({ code: "review_exists" }),
        ]));
        expect(listCollectionDocs("reviews")).toHaveLength(1);
    });

    it("keeps a concurrently finalized payment when an admin cancels an order", async () => {
        setStoredDoc("products", "product_1", {
            id: "product_1",
            name: "Mock Product",
            price: 25000,
            salePrice: null,
            status: "active",
            sizes: ["M"],
            stock: { M: 1 },
            images: [],
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("orders", "order_1", {
            id: "order_1",
            userId: "customer_one",
            phone: "+97699112233",
            items: [
                {
                    productId: "product_1",
                    productName: "Mock Product",
                    productImageUrl: null,
                    size: "M",
                    quantity: 1,
                    unitPrice: 25000,
                },
            ],
            deliveryOption: "pickup",
            deliveryAddress: null,
            notes: null,
            subtotal: 25000,
            deliveryFee: 0,
            total: 25000,
            status: "pending",
            paymentStatus: "awaiting_payment",
            paymentMethod: "qpay",
            paymentSession: {
                provider: "qpay",
                status: "awaiting_payment",
                invoiceId: "invoice_1",
                updatedAt: nextTimestamp(),
            },
            inventoryReserved: true,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });

        const { waitUntilBlocked } = holdTransactionCommits();
        const patchPromise = app.inject({
            method: "PATCH",
            url: "/v1/admin/orders/order_1/status",
            headers: {
                authorization: "Bearer admin-token",
                "content-type": "application/json",
                "idempotency-key": "cancel-order-1",
            },
            payload: { status: "cancelled" },
        });

        // While the cancel transaction is about to commit, the payment
        // webhook finalizes the order as paid. The cancel must not clobber
        // that back to the stale unpaid status.
        await waitUntilBlocked;
        setStoredDoc("orders", "order_1", {
            paymentStatus: "paid",
            paymentSession: {
                provider: "qpay",
                status: "paid",
                invoiceId: "invoice_1",
                paidAmount: 25000,
                updatedAt: nextTimestamp(),
            },
        }, { merge: true });
        await releaseTransactionCommits();

        const response = await patchPromise;
        expect(response.statusCode).toBe(409);
        expect(response.json().code).toBe("payment_status_changed");
        expect(getStoredDoc("orders", "order_1")?.data).toMatchObject({
            status: "pending",
            paymentStatus: "paid",
            inventoryReserved: true,
        });
        // The paid order still owns its reservation.
        expect(getStoredDoc("products", "product_1")?.data.stock).toEqual({ M: 1 });
    });

    it("keeps a concurrently finalized payment when an admin re-stamps a non-cancelled status", async () => {
        setStoredDoc("orders", "order_1", {
            id: "order_1",
            userId: "customer_one",
            phone: "+97699112233",
            items: [],
            deliveryOption: "pickup",
            deliveryAddress: null,
            notes: null,
            subtotal: 25000,
            deliveryFee: 0,
            total: 25000,
            status: "pending",
            paymentStatus: "awaiting_payment",
            paymentMethod: "qpay",
            paymentSession: {
                provider: "qpay",
                status: "awaiting_payment",
                invoiceId: "invoice_1",
                updatedAt: nextTimestamp(),
            },
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });

        const { waitUntilBlocked } = holdTransactionCommits();
        const patchPromise = app.inject({
            method: "PATCH",
            url: "/v1/admin/orders/order_1/status",
            headers: {
                authorization: "Bearer admin-token",
                "content-type": "application/json",
                "idempotency-key": "restamp-order-1",
            },
            payload: { status: "pending" },
        });

        // While the status PATCH is about to commit, the payment webhook
        // finalizes the order as paid. The PATCH did not ask to change
        // paymentStatus, so it must not clobber "paid" back to the stale
        // unpaid value read before the transaction.
        await waitUntilBlocked;
        setStoredDoc("orders", "order_1", {
            paymentStatus: "paid",
            paymentSession: {
                provider: "qpay",
                status: "paid",
                invoiceId: "invoice_1",
                paidAmount: 25000,
                updatedAt: nextTimestamp(),
            },
        }, { merge: true });
        await releaseTransactionCommits();

        const response = await patchPromise;
        expect(response.statusCode).toBe(200);
        expect(getStoredDoc("orders", "order_1")?.data).toMatchObject({
            status: "pending",
            paymentStatus: "paid",
        });
    });

    it("cancels and scrubs unpaid qpay orders when the account is deleted", async () => {
        setStoredDoc("products", "product_1", {
            id: "product_1",
            name: "Mock Product",
            price: 25000,
            salePrice: null,
            status: "active",
            sizes: ["M"],
            stock: { M: 1 },
            images: [],
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });
        setStoredDoc("users", "customer_one", {
            role: "customer",
            phone: "+97699112233",
        });
        setStoredDoc("orders", "order_1", {
            id: "order_1",
            userId: "customer_one",
            phone: "+97699112233",
            items: [
                {
                    productId: "product_1",
                    productName: "Mock Product",
                    productImageUrl: null,
                    size: "M",
                    quantity: 1,
                    unitPrice: 25000,
                },
            ],
            deliveryOption: "delivery",
            deliveryAddress: { district: "Test", khoroo: "1", building: "2", apartment: "3" },
            notes: "Call me",
            subtotal: 25000,
            deliveryFee: 6000,
            total: 31000,
            status: "pending",
            paymentStatus: "awaiting_payment",
            paymentMethod: "qpay",
            paymentSession: {
                provider: "qpay",
                status: "awaiting_payment",
                invoiceId: "invoice_1",
                updatedAt: nextTimestamp(),
            },
            inventoryReserved: true,
            createdAt: nextTimestamp(),
            updatedAt: nextTimestamp(),
        });

        const { waitUntilBlocked } = holdTransactionCommits();
        const deleting = app.inject({
            method: "DELETE",
            url: "/v1/me",
            headers: { authorization: "Bearer customer-one-token" },
        });
        // A delivery notification lands while account deletion is settling the unpaid invoice.
        await waitUntilBlocked;
        setStoredDoc("notifications", "order_status_other_shipped", { userId: "customer_one" });
        await releaseTransactionCommits();
        const response = await deleting;
        expect(getStoredDoc("notifications", "order_status_other_shipped")).toBeUndefined();
        expect(response.statusCode).toBe(200);
        expect(getStoredDoc("users", "customer_one")).toBeUndefined();
        // Nobody can pay this order any more: it must land in a terminal
        // cancelled state with the customer's contact data scrubbed, instead
        // of staying "pending" with phone and address retained forever.
        expect(getStoredDoc("orders", "order_1")?.data).toMatchObject({
            userId: expect.stringMatching(/^deleted:/),
            status: "cancelled",
            paymentStatus: "expired",
            phone: "00000000",
            deliveryAddress: null,
            notes: null,
            customerDataDeleted: true,
            customerDataDeletionPending: false,
        });
        // Reserved stock returned and the QPay invoice cancelled.
        expect(getStoredDoc("products", "product_1")?.data.stock).toEqual({ M: 2 });
        expect(fetchMock.mock.calls.some((call) => {
            const url = typeof call[0] === "string" ? call[0] : String(call[0]);
            const init = (call as unknown[])[1] as { method?: string } | undefined;
            return url.includes("/invoice/invoice_1") && init?.method === "DELETE";
        })).toBe(true);
    });

    describe("one open qpay invoice per customer", () => {
        // An unpaid QPay order A with an invoice and 1 reserved unit of its
        // product (stock left: 3).
        function seedOpenOrder(orderId: string, overrides: StoredDoc = {}) {
            return seedReleaseOrder(orderId, { status: "pending", paymentStatus: "awaiting_payment", ...overrides });
        }

        it("expires pickup holds before waiting for QPay", async () => {
            const { reconcilePendingPayments } = await import("../src/routes");
            const pickup = seedOpenOrder("old_pickup", {
                paymentMethod: "pickup", paymentStatus: "pending", paymentSession: null, createdAt: "2020-01-01T00:00:00Z",
            });
            seedOpenOrder("slow_qpay");
            const gate = holdQPayCall("/payment/check");
            const run = reconcilePendingPayments();
            try {
                await gate.reached;
                expect(getStoredDoc("orders", pickup.orderId)?.data.inventoryReserved).toBe(false);
                expect(getStoredDoc("products", pickup.productId)?.data.stock).toEqual({ M: 4 });
            } finally {
                gate.release();
                await run;
            }
        });

        function staffCancel(orderId: string, key: string, paymentStatus?: string) {
            return app.inject({
                method: "PATCH",
                url: `/v1/admin/orders/${orderId}/status`,
                headers: { authorization: "Bearer admin-token", "idempotency-key": key },
                payload: { status: "cancelled", paymentStatus },
            });
        }

        it.each([undefined, "paid"])("cancels a partial QPay payment and refunds only the amount received (%s)", async (status) => {
            const { orderId, invoiceId, productId } = seedOpenOrder("staff_partial");
            markQPayInvoicePaid(7000);
            const response = await staffCancel(orderId, "partial-cancel", status);
            expect(response.statusCode).toBe(200);
            expect(deletedQPayInvoiceIds).toEqual([invoiceId]);
            expect(checkedQPayInvoiceIds).toEqual([invoiceId, invoiceId]);
            expect(response.json()).toMatchObject({
                status: "cancelled", paymentStatus: "paid", paymentSession: { paidAmount: 7000 },
                refundRequest: { amount: 7000, status: "requested" },
            });
            expect(getStoredDoc("payments", orderId)?.data).toMatchObject({
                status: "paid", paidAmount: 7000, refundRequest: response.json().refundRequest,
            });
            expect(getStoredDoc("deliveryJobs", orderId)).toBeUndefined();
            expect((await app.inject({
                method: "POST", url: `/v1/admin/orders/${orderId}/refund-request`,
                headers: { authorization: "Bearer admin-token", "idempotency-key": "partial-reference" },
                payload: { reason: "cancelled", externalReference: "bank-partial", amount: 7000 },
            })).statusCode).toBe(200);
            const confirmed = await staffCancel(orderId, "partial-confirm", "refunded");
            expect(confirmed.json()).toMatchObject({ paymentStatus: "refunded", refundRequest: { status: "confirmed", amount: 7000 } });
            expect(getStoredDoc("products", productId)?.data.stock).toEqual({ M: 4 });
        });

        it("recovers a staff partial payment if the recheck fails and QPay forgets the invoice", async () => {
            const { orderId, invoiceId, productId } = seedOpenOrder("lost_recheck");
            markQPayInvoicePaid(7000);
            forgetOnDeleteInvoiceIds.add(invoiceId);
            expect((await staffCancel(orderId, "recheck")).statusCode).toBeGreaterThanOrEqual(500);
            expect(getStoredDoc("products", productId)?.data.stock).toEqual({ M: 3 });
            const { reconcilePendingPayments } = await import("../src/routes");
            await reconcilePendingPayments();
            expect(getStoredDoc("orders", orderId)?.data).toMatchObject({
                status: "cancelled", paymentStatus: "paid", refundRequest: { status: "requested", amount: 7000 },
            });
            expect(getStoredDoc("products", productId)?.data.stock).toEqual({ M: 4 });
        });

        it("refunds the full QPay receipt when more money arrives during partial cancellation", async () => {
            const { orderId, invoiceId } = seedOpenOrder("partial_top_up");
            markQPayInvoicePaid(7000);
            paidDuringDeleteInvoiceIds.add(invoiceId);
            const response = await staffCancel(orderId, "top-up");
            expect(response.json()).toMatchObject({ status: "cancelled", refundRequest: { amount: 25000 } });
            expect(getStoredDoc("orders", orderId)?.data.qpayCancellationReceipt).toEqual({ invoiceId, paidAmount: 25000 });
        });

        it("recovers a top-up when QPay refuses DELETE because the invoice is now paid", async () => {
            const { orderId, invoiceId, productId } = seedOpenOrder("delete_paid");
            markQPayInvoicePaid(7000);
            failedDeleteInvoiceIds.add(invoiceId);
            paidDuringDeleteInvoiceIds.add(invoiceId);
            expect((await staffCancel(orderId, "refused")).statusCode).toBeGreaterThanOrEqual(500);
            expect(getStoredDoc("products", productId)?.data.stock).toEqual({ M: 3 });
            const { reconcilePendingPayments } = await import("../src/routes");
            await reconcilePendingPayments();
            expect(getStoredDoc("orders", orderId)?.data).toMatchObject({
                status: "cancelled", paymentStatus: "paid", refundRequest: { amount: 25000 },
                qpayCancellationReceipt: { invoiceId, paidAmount: 25000 },
            });
            expect(getStoredDoc("products", productId)?.data.stock).toEqual({ M: 4 });
            expect(getStoredDoc("deliveryJobs", orderId)).toBeUndefined();
        });

        it("keeps the stock hold when a partially paid invoice cannot be closed", async () => {
            const { orderId, invoiceId, productId } = seedOpenOrder("partial_delete_failed");
            markQPayInvoicePaid(7000);
            failedDeleteInvoiceIds.add(invoiceId);
            expect((await staffCancel(orderId, "partial-fail")).statusCode).toBeGreaterThanOrEqual(500);
            expect(getStoredDoc("orders", orderId)?.data.status).toBe("pending");
            expect(getStoredDoc("products", productId)?.data.stock).toEqual({ M: 3 });
            failedDeleteInvoiceIds.clear();
            expect((await staffCancel(orderId, "partial-retry")).json().refundRequest.amount).toBe(7000);
        });

        it.each([undefined, "paid"])("creates a single refund on a previously paid QPay cancellation (%s)", async (status) => {
            const { orderId, productId } = seedReleaseOrder("paid_cancel", {}, 30000);
            const response = await staffCancel(orderId, "already-paid", status);
            expect(response.statusCode).toBe(200);
            const refund = response.json().refundRequest;
            expect(refund).toMatchObject({ amount: 30000, status: "requested", requestedBy: "system:qpay" });
            expect(getStoredDoc("payments", orderId)?.data.refundRequest).toEqual(refund);
            expect((await staffCancel(orderId, "already-paid-again")).json().refundRequest).toEqual(refund);
            expect(listCollectionDocs("orderEvents").filter((doc) => doc.data.type === "refund_requested_automatically")).toHaveLength(1);
            expect(getStoredDoc("products", productId)?.data.stock).toEqual({ M: 4 });
            expect(checkedQPayInvoiceIds).toEqual([]);
        });

        it("expands an unreferenced overpayment request to the full received amount", async () => {
            const { orderId, invoiceId } = seedOpenOrder("overpaid_cancel");
            markQPayInvoicePaid(30000);
            const webhook = await app.inject({
                method: "POST", url: "/v1/webhooks/qpay", headers: { "x-webhook-secret": "qpay-test-secret" },
                payload: { orderId, invoice_id: invoiceId },
            });
            expect(webhook.statusCode).toBe(200);
            expect(getStoredDoc("orders", orderId)?.data.refundRequest).toMatchObject({ amount: 5000 });
            const cancelled = await staffCancel(orderId, "cancel-overpaid");
            expect(cancelled.json().refundRequest).toMatchObject({ amount: 30000, status: "requested" });
            expect(getStoredDoc("payments", orderId)?.data.refundRequest).toEqual(cancelled.json().refundRequest);
        });

        it("does not overwrite a partial refund with a bank reference", async () => {
            const { orderId, productId } = seedReleaseOrder("partial_reference");
            const requested = await app.inject({
                method: "POST", url: `/v1/admin/orders/${orderId}/refund-request`,
                headers: { authorization: "Bearer admin-token", "idempotency-key": "partial-reference" },
                payload: { reason: "return", amount: 4000, externalReference: "existing-payment" },
            });
            expect(requested.statusCode).toBe(200);
            const cancelled = await staffCancel(orderId, "cancel-referenced");
            expect(cancelled.statusCode).toBe(409);
            expect(getStoredDoc("orders", orderId)?.data).toMatchObject({ status: "confirmed", refundRequest: requested.json() });
            expect(getStoredDoc("products", productId)?.data.stock).toEqual({ M: 3 });
        });

        it("requests only the unrefunded balance after a confirmed partial refund", async () => {
            const { orderId, productId } = seedReleaseOrder("remaining_refund", {}, 30000);
            const reference = (key: string, externalReference: string, amount: number) => app.inject({
                method: "POST", url: `/v1/admin/orders/${orderId}/refund-request`,
                headers: { authorization: "Bearer admin-token", "idempotency-key": key },
                payload: { reason: "overpayment", amount, externalReference },
            });
            expect((await reference("first", "bank-1", 5000)).statusCode).toBe(200);
            const first = (await staffCancel(orderId, "confirmed-first", "refunded")).json();
            expect(first).toMatchObject({ status: "confirmed", paymentStatus: "paid", refundRequest: { status: "confirmed" } });
            const cancelled = await staffCancel(orderId, "remaining");
            expect(cancelled.statusCode).toBe(200);
            const balance = cancelled.json().refundRequest;
            expect(balance).toMatchObject({ amount: 25000, externalReference: null, status: "requested" });
            expect((await staffCancel(orderId, "retry")).json().refundRequest).toEqual(balance);
            for (const collection of ["orders", "payments"]) {
                expect(getStoredDoc(collection, orderId)?.data).toMatchObject({
                    priorConfirmedRefund: first.refundRequest, refundRequest: balance,
                });
            }
            expect((await reference("duplicate", "bank-1", 25000)).statusCode).toBe(409);
            expect((await reference("second", "bank-2", 25000)).statusCode).toBe(200);
            const settled = await staffCancel(orderId, "confirmed-second", "refunded");
            expect(settled.json()).toMatchObject({ status: "cancelled", paymentStatus: "refunded" });
            expect(getStoredDoc("payments", orderId)?.data).toMatchObject({
                status: "refunded", priorConfirmedRefund: first.refundRequest,
                refundRequest: { status: "confirmed", amount: 25000, externalReference: "bank-2" },
            });
            expect(getStoredDoc("products", productId)?.data.stock).toEqual({ M: 4 });
        });

        it("keeps an existing full refund reference when cancelling a paid order", async () => {
            const { orderId } = seedReleaseOrder("referenced");
            const requested = await app.inject({
                method: "POST", url: `/v1/admin/orders/${orderId}/refund-request`,
                headers: { authorization: "Bearer admin-token", "idempotency-key": "reference" },
                payload: { reason: "cancelled", amount: 25000, externalReference: "bank-reference" },
            });
            expect(requested.statusCode).toBe(200);
            const cancelled = await staffCancel(orderId, "with-reference");
            expect(cancelled.json().refundRequest).toEqual(requested.json());
            expect(getStoredDoc("payments", orderId)?.data.refundRequest).toEqual(requested.json());
        });

        it("handles an explicit paid cancellation when the webhook wins the payment check", async () => {
            const { orderId, invoiceId } = seedOpenOrder("paid_race");
            markQPayInvoicePaid(25000);
            const gate = holdQPayCall("/payment/check");
            const cancel = staffCancel(orderId, "paid-race", "paid").then((result) => result);
            await gate.reached;
            try {
                const webhook = await app.inject({
                    method: "POST", url: "/v1/webhooks/qpay", headers: { "x-webhook-secret": "qpay-test-secret" },
                    payload: { orderId, invoice_id: invoiceId },
                });
                expect(webhook.statusCode).toBe(200);
            } finally {
                gate.release();
            }
            expect((await cancel).json()).toMatchObject({ status: "cancelled", refundRequest: { amount: 25000 } });
        });

        it("keeps stock reserved until staff cancellation closes a failed QPay invoice", async () => {
            const { orderId, productId, invoiceId } = seedOpenOrder("cancel_failed", { paymentStatus: "failed" });
            failedDeleteInvoiceIds.add(invoiceId);
            const failed = await staffCancel(orderId, "staff-cancel-fail", "expired");
            expect(failed.statusCode).toBeGreaterThanOrEqual(500);
            expect(getStoredDoc("orders", orderId)?.data.inventoryReserved).toBe(true);
            expect(getStoredDoc("products", productId)?.data.stock).toEqual({ M: 3 });

            failedDeleteInvoiceIds.clear();
            const retry = await staffCancel(orderId, "staff-cancel-retry", "expired");
            expect(retry.statusCode).toBe(200);
            expect(deletedQPayInvoiceIds).toEqual([invoiceId]);
            expect(checkedQPayInvoiceIds).toEqual([invoiceId, invoiceId, invoiceId]);
            expect(getStoredDoc("orders", orderId)?.data).toMatchObject({
                status: "cancelled", paymentStatus: "expired", inventoryReserved: false,
            });
            expect(getStoredDoc("products", productId)?.data.stock).toEqual({ M: 4 });
        });

        it("requires a refresh if a webhook confirms payment during staff cancellation", async () => {
            const { orderId, productId, invoiceId } = seedOpenOrder("cancel_webhook");
            const gate = holdQPayCall("/payment/check");
            const cancellation = staffCancel(orderId, "cancel-webhook").then((result) => result);
            await gate.reached;
            try {
                markQPayInvoicePaid(25000);
                const webhook = await app.inject({
                    method: "POST",
                    url: "/v1/webhooks/qpay",
                    headers: { "x-webhook-secret": "qpay-test-secret" },
                    payload: { orderId, invoice_id: invoiceId },
                });
                expect(webhook.statusCode).toBe(200);
            } finally {
                gate.release();
            }
            const response = await cancellation;
            expect(response.statusCode).toBe(409);
            expect(response.json().code).toBe("payment_status_changed");
            expect(getStoredDoc("orders", orderId)?.data).toMatchObject({
                status: "confirmed", paymentStatus: "paid", inventoryReserved: true,
            });
            expect(getStoredDoc("products", productId)?.data.stock).toEqual({ M: 3 });
            expect(deletedQPayInvoiceIds).toEqual([]);
        });

        it("sends payment during staff cancellation to refund review once", async () => {
            const { orderId, productId, invoiceId } = seedOpenOrder("cancel_paid");
            paidDuringDeleteInvoiceIds.add(invoiceId);
            expect((await staffCancel(orderId, "cancel-paid")).statusCode).toBe(200);
            expect((await staffCancel(orderId, "cancel-paid-again")).statusCode).toBe(200);
            expect(deletedQPayInvoiceIds).toEqual([invoiceId]);
            expect(getStoredDoc("orders", orderId)?.data).toMatchObject({
                status: "cancelled", paymentStatus: "paid", inventoryReserved: false,
                refundRequest: { amount: 25000, status: "requested" },
            });
            expect(getStoredDoc("products", productId)?.data.stock).toEqual({ M: 4 });
        });

        it("refuses to release stock for an invoice replaced during staff cancellation", async () => {
            const { orderId, productId } = seedOpenOrder("cancel_replaced");
            const gate = holdQPayCall("/payment/check");
            const response = staffCancel(orderId, "cancel-replaced").then((result) => result);
            await gate.reached;
            setStoredDoc("orders", orderId, { paymentSession: { invoiceId: "replacement" } }, { merge: true });
            gate.release();
            expect((await response).statusCode).toBe(409);
            expect(getStoredDoc("orders", orderId)?.data.qpayInvoiceDeletedAt).toBeUndefined();
            expect(getStoredDoc("products", productId)?.data.stock).toEqual({ M: 3 });
        });

        function expiredSession(invoiceId: string) {
            return {
                provider: "qpay",
                status: "awaiting_payment",
                invoiceId,
                paidAmount: null,
                deepLinks: [],
                expiresAt: new Date(Date.now() - 60_000).toISOString(),
                updatedAt: nextTimestamp(),
            };
        }

        function checkout(
            key: string,
            token = "customer-one-token",
            items: Array<{ productId: string; size: string; quantity: number }> = [{ productId: "product_new", size: "M", quantity: 1 }],
        ) {
            setStoredDoc("products", "product_new", {
                id: "product_new",
                name: "New product",
                status: "active",
                price: 30000,
                sizes: ["M"],
                stock: { M: 5 },
                images: [],
                createdAt: nextTimestamp(),
                updatedAt: nextTimestamp(),
            }, { merge: true });
            return app.inject({
                method: "POST",
                url: "/v1/orders/checkout/qpay",
                headers: { authorization: `Bearer ${token}`, "content-type": "application/json", "idempotency-key": key },
                payload: { deliveryOption: "pickup", items },
            });
        }

        function createdInvoiceCount() {
            return fetchMock.mock.calls.filter(([input]) => String(input).endsWith("/invoice")).length;
        }

        function cancel(orderId: string, key: string) {
            return app.inject({
                method: "POST",
                url: `/v1/orders/${orderId}/cancel`,
                headers: { authorization: "Bearer customer-one-token", "idempotency-key": key },
            });
        }

        it("keeps the account intact if an expired invoice is only partially paid", async () => {
            setStoredDoc("users", "customer_one", { role: "customer" });
            const order = seedOpenOrder("partial", { paymentStatus: "expired", inventoryReserved: false });
            markQPayInvoicePaid(1000);
            const response = await app.inject({
                method: "DELETE", url: "/v1/me", headers: { authorization: "Bearer customer-one-token" },
            });

            expect(response.statusCode).toBe(409);
            expect(response.json().code).toBe("order_settlement_pending");
            expect(getStoredDoc("users", "customer_one")).toBeDefined();
            expect(getStoredDoc("orders", order.orderId)?.data.userId).toBe("customer_one");
        });

        it.each(["status", "reconciler"])("releases failed orders with missing invoices after expiry via %s", async (source) => {
            const order = seedOpenOrder("failed_expiry", { paymentStatus: "failed" });
            setStoredDoc("orders", order.orderId, { paymentSession: expiredSession(order.invoiceId) }, { merge: true });
            missingQPayInvoiceIds.add(order.invoiceId);
            if (source === "status") {
                const response = await app.inject({
                    method: "GET", url: `/v1/orders/${order.orderId}/payment-status`,
                    headers: { authorization: "Bearer customer-one-token" },
                });
                expect(response.statusCode).toBe(200);
            } else {
                const { reconcilePendingPayments } = await import("../src/routes");
                await reconcilePendingPayments();
            }
            expect(getStoredDoc("orders", order.orderId)?.data).toMatchObject({
                status: "cancelled", paymentStatus: "expired", inventoryReserved: false,
            });
            expect(getStoredDoc("products", order.productId)?.data.stock).toEqual({ M: 4 });
        });

        it("pages past failed invoice closures and returns to retry them", async () => {
            const blocked = seedOpenOrder("blocked");
            setStoredDoc("orders", blocked.orderId, { paymentSession: expiredSession(blocked.invoiceId) }, { merge: true });
            const paid = seedOpenOrder("later");
            const { reconcilePendingPayments } = await import("../src/routes");

            failedDeleteInvoiceIds.add(blocked.invoiceId);
            await reconcilePendingPayments(1);
            expect(getStoredDoc("orders", blocked.orderId)?.data.inventoryReserved).toBe(true);

            markQPayInvoicePaid(25000);
            await reconcilePendingPayments(1);
            expect(checkedQPayInvoiceIds).toEqual([blocked.invoiceId, paid.invoiceId]);
            expect(getStoredDoc("orders", paid.orderId)?.data.paymentStatus).toBe("paid");
            expect(getStoredDoc("orders", blocked.orderId)?.data.inventoryReserved).toBe(true);

            missingQPayInvoiceIds.add(blocked.invoiceId);
            await reconcilePendingPayments(1);
            expect(getStoredDoc("orders", blocked.orderId)?.data.inventoryReserved).toBe(false);
        });

        it("holds stock through a failed expiry delete and honors payment during the retry", async () => {
            const order = seedOpenOrder("expiry_race");
            setStoredDoc("orders", order.orderId, { paymentSession: expiredSession(order.invoiceId) }, { merge: true });
            failedDeleteInvoiceIds.add(order.invoiceId);
            const { reconcilePendingPayments } = await import("../src/routes");

            expect(await reconcilePendingPayments()).toEqual({ checked: 1, finalized: 0, expired: 0 });
            expect(getStoredDoc("orders", order.orderId)?.data).toMatchObject({ inventoryReserved: true, paymentStatus: "awaiting_payment" });
            expect(getStoredDoc("products", order.productId)?.data.stock).toEqual({ M: 3 });

            failedDeleteInvoiceIds.clear();
            paidDuringDeleteInvoiceIds.add(order.invoiceId);
            expect(await reconcilePendingPayments()).toEqual({ checked: 1, finalized: 1, expired: 0 });
            expect(getStoredDoc("orders", order.orderId)?.data).toMatchObject({ status: "confirmed", paymentStatus: "paid", inventoryReserved: true });
            expect(getStoredDoc("products", order.productId)?.data.stock).toEqual({ M: 3 });
        });

        it("drains released unpaid orders once without returning stock twice", async () => {
            const legacy = seedOpenOrder("legacy", { paymentStatus: "expired", inventoryReserved: false });
            const noInvoice = seedOpenOrder("no_invoice", { paymentStatus: "expired", inventoryReserved: false, paymentSession: null });
            const { reconcilePendingPayments } = await import("../src/routes");

            expect(await reconcilePendingPayments()).toEqual({ checked: 2, finalized: 0, expired: 2 });
            expect(await reconcilePendingPayments()).toEqual({ checked: 0, finalized: 0, expired: 0 });
            expect(deletedQPayInvoiceIds).toEqual([legacy.invoiceId]);
            expect(checkedQPayInvoiceIds).toEqual([legacy.invoiceId, legacy.invoiceId]);
            for (const order of [legacy, noInvoice]) {
                expect(getStoredDoc("orders", order.orderId)?.data.status).toBe("cancelled");
                expect(getStoredDoc("products", order.productId)?.data.stock).toEqual({ M: 3 });
            }
        });

        it.each(["webhook", "reconciler"])("records one refund from the %s after legacy expiry released the last unit", async (caller) => {
            const order = seedOpenOrder("late_paid", { paymentStatus: "expired", inventoryReserved: false });
            setStoredDoc("products", order.productId, { stock: { M: 0 } }, { merge: true });
            markQPayInvoicePaid(25000);
            const { reconcilePendingPayments } = await import("../src/routes");
            if (caller === "reconciler") {
                expect(await reconcilePendingPayments()).toEqual({ checked: 1, finalized: 1, expired: 0 });
            }
            const notify = () => app.inject({
                method: "POST",
                url: "/v1/webhooks/qpay",
                headers: { "x-webhook-secret": "qpay-test-secret" },
                payload: { sender_invoice_no: order.orderId, invoice_id: order.invoiceId },
            });
            expect((await notify()).statusCode).toBe(200);
            expect((await notify()).statusCode).toBe(200);
            expect(await reconcilePendingPayments()).toEqual({ checked: 0, finalized: 0, expired: 0 });
            const refundRequest = { amount: 25000, status: "requested" };
            expect(getStoredDoc("orders", order.orderId)?.data).toMatchObject({
                status: "cancelled", paymentStatus: "paid", inventoryReserved: false, refundRequest,
            });
            expect(getStoredDoc("payments", order.orderId)?.data).toMatchObject({ status: "paid", refundRequest });
            expect(getStoredDoc("products", order.productId)?.data.stock).toEqual({ M: 0 });
            expect(listCollectionDocs("orderEvents").filter((doc) => doc.data.type === "refund_requested_automatically")).toHaveLength(1);
            expect((await checkout("new-after-late-payment")).statusCode).toBe(200);
        });

        it("refuses a new checkout when the earlier invoice was paid", async () => {
            const earlier = seedOpenOrder("earlier_paid");
            markQPayInvoicePaid(25000);

            const response = await checkout("new-after-paid");

            expect(response.statusCode).toBe(409);
            expect(response.json()).toMatchObject({ code: "earlier_order_paid", details: { orderId: earlier.orderId } });
            expect(createdInvoiceCount()).toBe(0);
            expect(getStoredDoc("orders", earlier.orderId)?.data).toMatchObject({ paymentStatus: "paid", status: "confirmed" });
            expect(listCollectionDocs("orders").map((doc) => doc.id)).toEqual([earlier.orderId]);
        });

        it("cancels an unpaid earlier order, releases its stock, and creates the new one", async () => {
            const earlier = seedOpenOrder("earlier_unpaid");

            const response = await checkout("new-after-unpaid");

            expect(response.statusCode).toBe(200);
            expect(response.json().id).not.toBe(earlier.orderId);
            expect(deletedQPayInvoiceIds).toEqual([earlier.invoiceId]);
            // Checked before and after the delete.
            expect(checkedQPayInvoiceIds).toEqual([earlier.invoiceId, earlier.invoiceId]);
            expect(getStoredDoc("orders", earlier.orderId)?.data).toMatchObject({
                status: "cancelled",
                paymentStatus: "expired",
                inventoryReserved: false,
            });
            expect(getStoredDoc("products", earlier.productId)?.data.stock).toEqual({ M: 4 });
            expect(createdInvoiceCount()).toBe(1);
        });

        it("treats an earlier invoice paid during the delete as paid", async () => {
            const earlier = seedOpenOrder("earlier_race");
            paidDuringDeleteInvoiceIds.add(earlier.invoiceId);

            const response = await checkout("new-after-race");

            expect(response.statusCode).toBe(409);
            expect(response.json()).toMatchObject({ code: "earlier_order_paid", details: { orderId: earlier.orderId } });
            expect(getStoredDoc("orders", earlier.orderId)?.data.paymentStatus).toBe("paid");
            expect(createdInvoiceCount()).toBe(0);
        });

        it("refuses a new checkout when QPay cannot answer for the earlier order", async () => {
            const earlier = seedOpenOrder("earlier_error");
            failedQPayInvoiceIds.add(earlier.invoiceId);

            const response = await checkout("new-after-error");

            expect(response.statusCode).toBe(409);
            expect(response.json()).toMatchObject({ code: "earlier_order_unresolved", details: { orderId: earlier.orderId } });
            expect(getStoredDoc("orders", earlier.orderId)?.data).toMatchObject({ status: "pending", paymentStatus: "awaiting_payment" });
            expect(deletedQPayInvoiceIds).toEqual([]);
            expect(createdInvoiceCount()).toBe(0);
            expect(listCollectionDocs("orders")).toHaveLength(1);
        });

        it("counts an unknown invoice as closed only after its payment window", async () => {
            const fresh = seedOpenOrder("earlier_missing_fresh");
            missingQPayInvoiceIds.add(fresh.invoiceId);
            const blocked = await checkout("new-while-fresh");
            expect(blocked.statusCode).toBe(409);
            expect(blocked.json()).toMatchObject({ code: "earlier_order_unresolved" });

            setStoredDoc("orders", fresh.orderId, { paymentSession: expiredSession(fresh.invoiceId) }, { merge: true });
            const allowed = await checkout("new-after-expiry");

            expect(allowed.statusCode).toBe(200);
            expect(getStoredDoc("orders", fresh.orderId)?.data).toMatchObject({ status: "cancelled", inventoryReserved: false });
            expect(getStoredDoc("products", fresh.productId)?.data.stock).toEqual({ M: 4 });
        });

        it("keeps the earlier order when its invoice delete fails, even past its payment window", async () => {
            const earlier = seedOpenOrder("earlier_delete_failed");
            setStoredDoc("orders", earlier.orderId, { paymentSession: expiredSession(earlier.invoiceId) }, { merge: true });
            failedDeleteInvoiceIds.add(earlier.invoiceId);

            const response = await checkout("new-after-delete-failed");

            expect(response.statusCode).toBe(409);
            expect(response.json()).toMatchObject({ code: "earlier_order_unresolved", details: { orderId: earlier.orderId } });
            expect(getStoredDoc("orders", earlier.orderId)?.data).toMatchObject({ status: "pending", paymentStatus: "awaiting_payment" });
            expect(createdInvoiceCount()).toBe(0);
        });

        it("lets only one of two simultaneous checkouts through", async () => {
            // Hold the first checkout while it creates its invoice.
            const { reached, release } = holdQPayCall("/invoice");
            const firstPending = checkout("parallel-a");
            await reached;

            const second = await checkout("parallel-b");
            release();
            const first = await firstPending;

            expect(first.statusCode).toBe(200);
            expect(second.statusCode).toBe(409);
            expect(second.json()).toMatchObject({ code: "checkout_in_progress" });
            expect(createdInvoiceCount()).toBe(1);

            // The lease is released afterwards, so the next checkout goes through.
            expect((await checkout("after-parallel")).statusCode).toBe(200);
        });

        it("answers a replay of a replaced checkout's key with checkout_recovery_required", async () => {
            const first = await checkout("replaced-key");
            expect(first.statusCode).toBe(200);
            expect((await checkout("replacing-key")).statusCode).toBe(200);
            expect(getStoredDoc("orders", first.json().id)?.data.status).toBe("cancelled");

            const replay = await checkout("replaced-key");

            expect(replay.statusCode).toBe(409);
            expect(replay.json()).toMatchObject({ code: "checkout_recovery_required" });
        });

        it("stops before creating an invoice when its lease was taken after expiry", async () => {
            const earlier = seedOpenOrder("earlier_slow");
            // Hold the first checkout on the earlier order's QPay check, then
            // let another checkout take the (expired) lease.
            const { reached, release } = holdQPayCall("/payment/check");
            const pending = checkout("slow-checkout");
            await reached;
            const leaseDoc = listCollectionDocs("opsState").find((doc) => doc.id.startsWith("job_checkout_qpay_"));
            expect(leaseDoc).toBeDefined();
            setStoredDoc("opsState", leaseDoc!.id, { leaseId: "other-checkout", leaseUntil: new Date(Date.now() + 70_000).toISOString() }, { merge: true });
            release();

            const response = await pending;

            expect(response.statusCode).toBe(409);
            expect(response.json()).toMatchObject({ code: "checkout_in_progress" });
            expect(createdInvoiceCount()).toBe(0);
            expect(getStoredDoc("orders", earlier.orderId)?.data.status).toBe("cancelled");
        });

        it("resumes closing an earlier order whose invoice was deleted before a failed recheck", async () => {
            const earlier = seedOpenOrder("earlier_recheck_failed");
            forgetOnDeleteInvoiceIds.add(earlier.invoiceId);

            const first = await checkout("recheck-fails");
            expect(first.statusCode).toBe(409);
            expect(first.json()).toMatchObject({ code: "earlier_order_unresolved" });
            expect(getStoredDoc("orders", earlier.orderId)?.data).toMatchObject({ status: "pending", paymentStatus: "awaiting_payment" });
            expect(getStoredDoc("orders", earlier.orderId)?.data.qpayInvoiceDeletedAt).toEqual(expect.any(String));

            // Still inside the payment window, but the order remembers the delete.
            const retry = await checkout("recheck-retry");

            expect(retry.statusCode).toBe(200);
            expect(getStoredDoc("orders", earlier.orderId)?.data).toMatchObject({ status: "cancelled", inventoryReserved: false });
        });

        it("keeps the earlier checkout when the new cart is invalid", async () => {
            const earlier = seedOpenOrder("earlier_kept");
            setStoredDoc("products", "product_inactive", {
                id: "product_inactive",
                name: "Hidden",
                status: "draft",
                price: 10000,
                sizes: ["M"],
                stock: { M: 5 },
                images: [],
            });

            const response = await checkout("invalid-cart", "customer-one-token", [{ productId: "product_inactive", size: "M", quantity: 1 }]);

            expect(response.statusCode).toBe(400);
            expect(response.json()).toMatchObject({ code: "product_inactive" });
            expect(checkedQPayInvoiceIds).toEqual([]);
            expect(getStoredDoc("orders", earlier.orderId)?.data).toMatchObject({ status: "pending", paymentStatus: "awaiting_payment" });
        });

        it("lets the new cart use stock the earlier order holds", async () => {
            const earlier = seedOpenOrder("earlier_holds_last");
            // The earlier order holds the last unit.
            setStoredDoc("products", earlier.productId, { stock: { M: 0 } }, { merge: true });

            const response = await checkout("take-held-unit", "customer-one-token", [{ productId: earlier.productId, size: "M", quantity: 1 }]);

            expect(response.statusCode).toBe(200);
            expect(getStoredDoc("orders", earlier.orderId)?.data.status).toBe("cancelled");
            expect(getStoredDoc("products", earlier.productId)?.data.stock).toEqual({ M: 0 });
        });

        it("answers a payment-status poll of a replaced order with its stored state", async () => {
            const earlier = seedOpenOrder("earlier_polled");
            expect((await checkout("replace-polled")).statusCode).toBe(200);
            missingQPayInvoiceIds.add(earlier.invoiceId);

            const response = await app.inject({
                method: "GET",
                url: `/v1/orders/${earlier.orderId}/payment-status`,
                headers: { authorization: "Bearer customer-one-token" },
            });

            expect(response.statusCode).toBe(200);
            expect(response.json()).toMatchObject({ id: earlier.orderId, status: "cancelled", paymentStatus: "expired" });
        });

        it("closes an earlier order whose product staff deleted, releasing the other lines", async () => {
            const earlier = seedOpenOrder("earlier_deleted_product");
            setStoredDoc("products", "product_kept", {
                id: "product_kept", name: "Kept", status: "active", price: 10000, sizes: ["M"], stock: { M: 2 }, images: [],
            });
            const items = getStoredDoc("orders", earlier.orderId)?.data.items as StoredDoc[];
            setStoredDoc("orders", earlier.orderId, {
                items: [...items, { productId: "product_kept", productName: "Kept", size: "M", quantity: 1, unitPrice: 10000 }],
            }, { merge: true });
            docs.delete(docKey("products", earlier.productId));

            const response = await checkout("after-deleted-product");

            expect(response.statusCode).toBe(200);
            expect(getStoredDoc("orders", earlier.orderId)?.data).toMatchObject({ status: "cancelled", inventoryReserved: false });
            expect(getStoredDoc("products", "product_kept")?.data.stock).toEqual({ M: 3 });
        });

        it.each(["payment-status poll", "reconciler"])("finishes a half-done close from the %s", async (caller) => {
            // The invoice was deleted at QPay, but the recheck failed, so the
            // order is still open with its stock reserved.
            const order = seedOpenOrder(`half_closed_${caller === "reconciler" ? "job" : "poll"}`, {
                qpayInvoiceDeletedAt: new Date().toISOString(),
            });
            missingQPayInvoiceIds.add(order.invoiceId);

            if (caller === "reconciler") {
                const { reconcilePendingPayments } = await import("../src/routes");
                await reconcilePendingPayments();
            } else {
                const response = await app.inject({
                    method: "GET",
                    url: `/v1/orders/${order.orderId}/payment-status`,
                    headers: { authorization: "Bearer customer-one-token" },
                });
                expect(response.statusCode).toBe(200);
                expect(response.json()).toMatchObject({ status: "cancelled", paymentStatus: "expired" });
            }

            expect(getStoredDoc("orders", order.orderId)?.data).toMatchObject({ status: "cancelled", inventoryReserved: false });
            expect(getStoredDoc("products", order.productId)?.data.stock).toEqual({ M: 4 });
        });

        it("leaves a refunded order with a deleted-invoice mark alone when polled", async () => {
            // Payment landed during the delete, so the order was paid, shipped,
            // then refunded, and still carries the deleted-invoice mark.
            const order = seedOpenOrder("refunded_after_delete_race", {
                qpayInvoiceDeletedAt: new Date().toISOString(),
                status: "shipped",
                paymentStatus: "refunded",
            });
            missingQPayInvoiceIds.add(order.invoiceId);

            await app.inject({
                method: "GET",
                url: `/v1/orders/${order.orderId}/payment-status`,
                headers: { authorization: "Bearer customer-one-token" },
            });

            expect(getStoredDoc("orders", order.orderId)?.data).toMatchObject({ status: "shipped", paymentStatus: "refunded" });
            expect(getStoredDoc("products", order.productId)?.data.stock).toEqual({ M: 3 });
        });

        it("returns the same order when the same key is replayed", async () => {
            const first = await checkout("same-key");
            const replay = await checkout("same-key");

            expect(first.statusCode).toBe(200);
            expect(replay.statusCode).toBe(200);
            expect(replay.json().id).toBe(first.json().id);
            expect(getStoredDoc("orders", first.json().id)?.data.paymentStatus).toBe("awaiting_payment");
            expect(deletedQPayInvoiceIds).toEqual([]);
            expect(createdInvoiceCount()).toBe(1);
        });

        it("leaves other customers' open orders alone", async () => {
            const other = seedOpenOrder("other_customer", { userId: "customer_two" });

            const response = await checkout("new-for-customer-one");

            expect(response.statusCode).toBe(200);
            expect(checkedQPayInvoiceIds).not.toContain(other.invoiceId);
            expect(getStoredDoc("orders", other.orderId)?.data).toMatchObject({ status: "pending", paymentStatus: "awaiting_payment" });
        });

        it("does not cancel an order whose payment lands during the cancel", async () => {
            const order = seedOpenOrder("cancel_race");
            paidDuringDeleteInvoiceIds.add(order.invoiceId);

            const response = await cancel(order.orderId, "cancel-race");

            expect(response.statusCode).toBe(409);
            expect(response.json()).toMatchObject({ code: "order_already_paid" });
            expect(getStoredDoc("orders", order.orderId)?.data).toMatchObject({ status: "confirmed", paymentStatus: "paid" });
            expect(getStoredDoc("orders", order.orderId)?.data.refundRequest).toBeUndefined();
            expect(getStoredDoc("products", order.productId)?.data.stock).toEqual({ M: 3 });
        });

        it("finishes a cancel whose invoice was already deleted", async () => {
            const order = seedOpenOrder("cancel_retry");
            missingQPayInvoiceIds.add(order.invoiceId);

            const response = await cancel(order.orderId, "cancel-retry");

            expect(response.statusCode).toBe(200);
            expect(getStoredDoc("orders", order.orderId)?.data).toMatchObject({ status: "cancelled", paymentStatus: "expired" });
            expect(getStoredDoc("products", order.productId)?.data.stock).toEqual({ M: 4 });
        });
    });

});
