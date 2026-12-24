import { afterAll, beforeAll, beforeEach, describe, expect, it, vi } from "vitest";
import type { FastifyInstance } from "fastify";

type StoredDoc = Record<string, unknown>;

const docs = new Map<string, StoredDoc>();
// Runs once right before the next transaction, to simulate a concurrent write
// landing between a route's pre-read and its transaction.
let beforeNextTransaction: (() => void) | null = null;

function clone<T>(value: T): T {
    return JSON.parse(JSON.stringify(value)) as T;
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

function makeSnapshot(collection: string, id: string) {
    const key = docKey(collection, id);
    const data = docs.get(key);
    return {
        id,
        exists: data != null,
        data: () => (data ? clone(data) : undefined),
        get: (field: string) => data?.[field],
        ref: makeDocRef(collection, id),
    };
}

function makeDocRef(collection: string, id: string) {
    const key = docKey(collection, id);
    return {
        id,
        async get() {
            return makeSnapshot(collection, id);
        },
        async set(payload: StoredDoc, options?: { merge?: boolean }) {
            const next = options?.merge ? mergeDocs(docs.get(key), clone(payload)) : clone(payload);
            docs.set(key, next);
        },
        async create(payload: StoredDoc) {
            if (docs.has(key)) {
                throw { code: "already-exists" };
            }
            docs.set(key, clone(payload));
        },
    };
}

vi.mock("../src/firebase", () => ({
    auth: {},
    appCheck: {
        verifyToken: vi.fn(),
    },
    storage: {},
    db: {
        settings: vi.fn(),
        async runTransaction<T>(handler: (transaction: {
            get: (ref: ReturnType<typeof makeDocRef>) => Promise<ReturnType<typeof makeSnapshot>>;
            set: (ref: ReturnType<typeof makeDocRef>, payload: StoredDoc, options?: { merge?: boolean }) => void;
        }) => Promise<T>) {
            const hook = beforeNextTransaction;
            beforeNextTransaction = null;
            hook?.();
            const writes: Array<() => Promise<void>> = [];
            const result = await handler({
                get: (ref) => ref.get(),
                set: (ref, payload, options) => { writes.push(() => ref.set(payload, options)); },
            });
            await Promise.all(writes.map((write) => write()));
            return result;
        },
        collection(name: string) {
            return {
                doc(id: string) {
                    return makeDocRef(name, id);
                },
                async add(payload: StoredDoc) {
                    const id = `generated_${docs.size + 1}`;
                    docs.set(docKey(name, id), clone(payload));
                    return makeDocRef(name, id);
                },
            };
        },
    },
}));

describe("Boxfox webhook", () => {
    let app: FastifyInstance;

    beforeAll(async () => {
        process.env.BOXFOX_WEBHOOK_SECRET = "boxfox-test-secret";
        const { buildApp } = await import("../src/app");
        app = await buildApp({ skipBootstrapping: true });
        await app.ready();
    });

    beforeEach(() => {
        docs.clear();
        beforeNextTransaction = null;
    });

    afterAll(async () => {
        delete process.env.BOXFOX_WEBHOOK_SECRET;
        await app.close();
    });

    it("ignores unknown remote order ids without creating order state", async () => {
        const response = await app.inject({
            method: "POST",
            url: "/v1/webhooks/boxfox",
            headers: {
                "x-webhook-secret": "boxfox-test-secret",
                "content-type": "application/json",
            },
            payload: {
                remoteId: "missing-order",
                status: "delivered",
                sid: "boxfox-123",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toEqual({
            received: true,
            orderId: "missing-order",
            duplicate: false,
            status: "ignored",
        });
        expect(docs.has("orders/missing-order")).toBe(false);
        expect(docs.has("deliveryJobs/missing-order")).toBe(false);
    });

    it("ignores late delivery webhooks for cancelled orders without overwriting cancellation state", async () => {
        const cancelledDeliveryJob = {
            provider: "boxfox",
            status: "cancelled",
            externalId: "boxfox-123",
            attempts: 1,
            lastError: null,
            nextRetryAt: null,
            processingLeaseUntil: null,
            handoff: {
                handoffCode: "BX-ORDER_1",
                status: "issue",
                lineItems: [],
                packedBy: null,
                packedAt: null,
                verifiedAt: null,
                updatedAt: "2025-01-01T00:00:00.000Z",
            },
            updatedAt: "2025-01-01T00:00:00.000Z",
        };
        docs.set("orders/order_1", {
            id: "order_1",
            userId: "customer_1",
            phone: "+97699112233",
            items: [],
            deliveryOption: "delivery",
            deliveryAddress: null,
            notes: null,
            subtotal: 0,
            deliveryFee: 0,
            total: 0,
            status: "cancelled",
            paymentStatus: "paid",
            paymentMethod: "qpay",
            paymentSession: null,
            deliveryJob: cancelledDeliveryJob,
            createdAt: "2025-01-01T00:00:00.000Z",
            updatedAt: "2025-01-01T00:00:00.000Z",
        });
        docs.set("deliveryJobs/order_1", cancelledDeliveryJob);

        const response = await app.inject({
            method: "POST",
            url: "/v1/webhooks/boxfox",
            headers: {
                "x-webhook-secret": "boxfox-test-secret",
                "content-type": "application/json",
            },
            payload: {
                remoteId: "order_1",
                status: "delivered",
                sid: "boxfox-123",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toEqual({
            received: true,
            orderId: "order_1",
            duplicate: false,
            status: "ignored",
        });
        expect(docs.get("orders/order_1")).toMatchObject({
            status: "cancelled",
            deliveryJob: {
                status: "cancelled",
            },
        });
        expect(docs.get("deliveryJobs/order_1")).toMatchObject({
            status: "cancelled",
        });
        expect(Array.from(docs.values()).some((entry) => entry.type === "delivery_status_webhook")).toBe(false);
    });

    function seedShippedOrder() {
        docs.set("orders/order_1", {
            id: "order_1",
            userId: "customer_1",
            phone: "+97699112233",
            items: [],
            deliveryOption: "delivery",
            deliveryAddress: null,
            notes: null,
            subtotal: 0,
            deliveryFee: 0,
            total: 0,
            status: "shipped",
            paymentStatus: "paid",
            paymentMethod: "qpay",
            paymentSession: null,
            createdAt: "2025-01-01T00:00:00.000Z",
            updatedAt: "2025-01-01T00:00:00.000Z",
        });
    }

    async function sendStatus(status: string) {
        const response = await app.inject({
            method: "POST", url: "/v1/webhooks/boxfox",
            headers: { "x-webhook-secret": "boxfox-test-secret" },
            payload: { remoteId: "order_1", status, sid: "abc" },
        });
        expect(response.statusCode).toBe(200);
    }

    it.each(["RETURNED", "PICKUP_RETURN"])("keeps %s terminal after a late dispatch", async status => {
        seedShippedOrder();
        docs.set("orders/order_1", { ...docs.get("orders/order_1"), status: "confirmed" });
        docs.set("deliveryJobs/order_1", { boxfoxVersion: 3 });
        await sendStatus(status);
        await sendStatus("OUT_FOR_DELIVERY");
        expect(docs.get("deliveryJobs/order_1")).toMatchObject({ status: "failed_terminal", courierReturned: true });
        expect(docs.get("orders/order_1")).toMatchObject({ status: "confirmed", deliveryJob: { status: "failed_terminal" } });
    });

    it("records a courier error after dispatch and permits recovery", async () => {
        seedShippedOrder();
        docs.set("deliveryJobs/order_1", { status: "sent", externalId: "v3:abc" });
        await sendStatus("error");
        const failure = { status: "failed_retryable", handoff: { status: "issue" } };
        expect(docs.get("deliveryJobs/order_1")).toMatchObject(failure);
        expect(docs.get("orders/order_1")).toMatchObject({ deliveryJob: failure });
        await sendStatus("OUT_FOR_DELIVERY");
        expect(docs.get("deliveryJobs/order_1")).toMatchObject({ status: "sent" });
    });

    it("reads a leading comment marker and replaces a numeric legacy ID with the callback SID", async () => {
        seedShippedOrder();
        docs.set("deliveryJobs/order_1", { externalId: "123" });
        const response = await app.inject({
            method: "POST", url: "/v1/webhooks/boxfox",
            headers: { "x-webhook-secret": "boxfox-test-secret" },
            payload: { comment: "[REFLEX_ORDER_ID:order_1] notes", status: "OUT_FOR_DELIVERY", sid: "legacy-123" },
        });
        expect(response.statusCode).toBe(200);
        expect(docs.get("deliveryJobs/order_1")).toMatchObject({ status: "sent", externalId: "legacy-123" });
    });

    it.each([
        [{ externalId: "v3:abc" }, undefined],
        [{ externalId: "v3:abc" }, "other"],
        [{ boxfoxVersion: 3 }, "abc"],
        [{ v3Submitted: true }, "v3:abc"],
    ] as const)("keeps the 3.0 handle for %j when the callback sends %s", async (job, sid) => {
        seedShippedOrder();
        docs.set("deliveryJobs/order_1", job);
        const response = await app.inject({
            method: "POST", url: "/v1/webhooks/boxfox",
            headers: { "x-webhook-secret": "boxfox-test-secret" },
            payload: { remoteId: "order_1", status: "OUT_FOR_DELIVERY", sid },
        });
        expect(response.statusCode).toBe(200);
        expect(docs.get("orders/order_1")).toMatchObject({ deliveryJob: { externalId: "v3:abc" } });
        expect(docs.get("deliveryJobs/order_1")).toMatchObject({ status: "sent", externalId: "v3:abc" });
        expect(Boolean(docs.get("deliveryJobs/order_1")?.callbackOnly)).toBe(!("externalId" in job));
    });

    it("does not advance an order that an admin cancelled while the delivery webhook was processing", async () => {
        seedShippedOrder();
        beforeNextTransaction = () => {
            docs.set("orders/order_1", { ...docs.get("orders/order_1"), status: "cancelled" });
        };

        const response = await app.inject({
            method: "POST",
            url: "/v1/webhooks/boxfox",
            headers: {
                "x-webhook-secret": "boxfox-test-secret",
                "content-type": "application/json",
            },
            payload: {
                remoteId: "order_1",
                status: "delivered",
                sid: "boxfox-123",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(docs.get("orders/order_1")).toMatchObject({ status: "cancelled" });
        expect(Array.from(docs.values()).some((entry) => entry.type === "order_status_auto_updated")).toBe(false);
    });
});
