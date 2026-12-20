import { afterAll, beforeAll, beforeEach, describe, expect, it, vi } from "vitest";
import type { FastifyInstance } from "fastify";

type StoredDoc = Record<string, unknown>;
type StoredRef = {
    id: string;
    get: () => Promise<StoredSnapshot>;
    set: (payload: StoredDoc, options?: { merge?: boolean }) => Promise<void>;
    delete: () => Promise<void>;
};
type StoredSnapshot = {
    id: string;
    exists: boolean;
    data: () => StoredDoc | undefined;
    get: (field: string) => unknown;
    ref: StoredRef;
};

const docs = new Map<string, StoredDoc>();
const verifiedTokens = new Map<string, { uid: string; role?: string }>();
const deleteUser = vi.fn(async (_uid: string) => undefined);

const TIMESTAMP = "2025-01-01T00:00:00.000Z";

function clone<T>(value: T): T {
    return JSON.parse(JSON.stringify(value)) as T;
}

function docKey(collection: string, id: string) {
    return `${collection}/${id}`;
}

function normalizeWrite(data: StoredDoc) {
    return Object.entries(data).reduce<StoredDoc>((acc, [key, value]) => {
        if ((key === "createdAt" || key === "updatedAt" || key === "accountDeletedAt") && typeof value === "object" && value != null) {
            acc[key] = TIMESTAMP;
            return acc;
        }
        acc[key] = value;
        return acc;
    }, {});
}

function makeRef(collection: string, id: string): StoredRef {
    return {
        id,
        async get() {
            return makeSnapshot(collection, id);
        },
        async set(payload: StoredDoc, options?: { merge?: boolean }) {
            const key = docKey(collection, id);
            const existing = docs.get(key) || {};
            const next = options?.merge
                ? { ...existing, ...normalizeWrite(payload) }
                : normalizeWrite(payload);
            docs.set(key, clone(next));
        },
        async delete() {
            docs.delete(docKey(collection, id));
        },
    };
}

function makeSnapshot(collection: string, id: string): StoredSnapshot {
    const data = docs.get(docKey(collection, id));
    return {
        id,
        exists: Boolean(data),
        data: () => data ? clone(data) : undefined,
        get: (field: string) => data?.[field],
        ref: makeRef(collection, id),
    };
}

function queryCollection(collection: string, field: string, value: unknown) {
    const docsForCollection = [...docs.entries()]
        .filter(([key, data]) => key.startsWith(`${collection}/`) && data[field] === value)
        .map(([key]) => makeSnapshot(collection, key.slice(collection.length + 1)));
    return {
        docs: docsForCollection,
        empty: docsForCollection.length === 0,
    };
}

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
        deleteUser,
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
        batch() {
            const operations: Array<() => Promise<void>> = [];
            return {
                delete(ref: StoredRef) {
                    operations.push(() => ref.delete());
                },
                set(ref: StoredRef, payload: StoredDoc, options?: { merge?: boolean }) {
                    operations.push(() => ref.set(payload, options));
                },
                async commit() {
                    for (const operation of operations) {
                        await operation();
                    }
                },
            };
        },
        collection(name: string) {
            return {
                doc(id: string) {
                    return makeRef(name, id);
                },
                where(field: string, _operator: string, value: unknown) {
                    return {
                        async get() {
                            return queryCollection(name, field, value);
                        },
                    };
                },
            };
        },
        // Settling unpaid orders during deletion runs through transactions;
        // a plain read-then-write is enough fidelity for these tests.
        async runTransaction<T>(handler: (transaction: {
            get: (ref: StoredRef) => Promise<StoredSnapshot>;
            set: (ref: StoredRef, payload: StoredDoc, options?: { merge?: boolean }) => void;
        }) => Promise<T>) {
            return handler({
                get: (ref) => ref.get(),
                set: (ref, payload, options) => {
                    void ref.set(payload, options);
                },
            });
        },
    },
}));

describe("account deletion route", () => {
    let app: FastifyInstance;

    beforeAll(async () => {
        const { buildApp } = await import("../src/app");
        app = await buildApp({ skipBootstrapping: true });
        await app.ready();
    });

    beforeEach(() => {
        docs.clear();
        verifiedTokens.clear();
        deleteUser.mockClear();
        verifiedTokens.set("customer-token", {
            uid: "customer-user",
            role: "customer",
        });
    });

    afterAll(async () => {
        await app.close();
    });

    it("deletes account documents, anonymizes orders, and deletes the auth user", async () => {
        docs.set("users/customer-user", { role: "customer", phone: "+97699112233" });
        docs.set("notificationPreferences/customer-user", { userId: "customer-user" });
        docs.set("deviceInstallations/device-1", { userId: "customer-user", token: "token" });
        docs.set("notifications/notification-1", { userId: "customer-user", title: "Order" });
        docs.set("feedback/feedback-1", { userId: "customer-user", message: "Help" });
        docs.set("reviews/review-1", { userId: "customer-user", comment: "Good" });
        docs.set("orders/order-1", {
            userId: "customer-user",
            status: "delivered",
            total: 1000,
            phone: "+97699112233",
            deliveryAddress: { district: "Test", khoroo: "1", building: "2", apartment: "3" },
            notes: "Call me",
        });
        docs.set("orders/order-2", { userId: "other-user", status: "pending", total: 2000 });

        const response = await app.inject({
            method: "DELETE",
            url: "/v1/me",
            headers: {
                authorization: "Bearer customer-token",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toEqual({ ok: true });
        expect(deleteUser).toHaveBeenCalledWith("customer-user");
        expect(docs.has("users/customer-user")).toBe(false);
        expect(docs.has("notificationPreferences/customer-user")).toBe(false);
        expect(docs.has("deviceInstallations/device-1")).toBe(false);
        expect(docs.has("notifications/notification-1")).toBe(false);
        expect(docs.has("feedback/feedback-1")).toBe(false);
        expect(docs.has("reviews/review-1")).toBe(false);
        expect(docs.get("orders/order-1")).toMatchObject({
            userId: expect.stringMatching(/^deleted:/),
            status: "delivered",
            phone: "00000000",
            deliveryAddress: null,
            notes: null,
            customerDataDeleted: true,
            customerDataDeletionPending: false,
            accountDeletedAt: TIMESTAMP,
        });
        expect(docs.get("orders/order-2")).toMatchObject({
            userId: "other-user",
        });
    });

    it("requires authentication", async () => {
        const response = await app.inject({
            method: "DELETE",
            url: "/v1/me",
        });

        expect(response.statusCode).toBe(401);
        expect(deleteUser).not.toHaveBeenCalled();
    });

    it("keeps paid in-flight orders deliverable, flagged for scrubbing at the terminal status", async () => {
        docs.set("users/customer-user", { role: "customer", phone: "+97699112233" });
        docs.set("orders/order-1", {
            userId: "customer-user",
            status: "confirmed",
            paymentStatus: "paid",
            paymentMethod: "qpay",
            total: 1000,
            phone: "+97699112233",
            deliveryAddress: { district: "Test", khoroo: "1", building: "2", apartment: "3" },
            notes: "Call me",
        });

        const response = await app.inject({
            method: "DELETE",
            url: "/v1/me",
            headers: {
                authorization: "Bearer customer-token",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toEqual({ ok: true });
        expect(deleteUser).toHaveBeenCalledWith("customer-user");
        expect(docs.has("users/customer-user")).toBe(false);
        expect(docs.get("orders/order-1")).toMatchObject({
            userId: expect.stringMatching(/^deleted:/),
            status: "confirmed",
            paymentStatus: "paid",
            phone: "+97699112233",
            deliveryAddress: { district: "Test", khoroo: "1", building: "2", apartment: "3" },
            notes: "Call me",
            customerDataDeletionPending: true,
            accountDeletedAt: TIMESTAMP,
        });
    });

    it("cancels and scrubs expired-unpaid and non-qpay pending orders during deletion", async () => {
        docs.set("users/customer-user", { role: "customer", phone: "+97699112233" });
        // A QPay order whose payment already expired: previously skipped by
        // settlement, so it stayed status "pending" with PII retained forever.
        docs.set("orders/order-1", {
            userId: "customer-user",
            status: "pending",
            paymentStatus: "expired",
            paymentMethod: "qpay",
            total: 1000,
            phone: "+97699112233",
            deliveryAddress: { district: "Test", khoroo: "1", building: "2", apartment: "3" },
            notes: "Call me",
        });
        // A non-QPay (pickup) pending order: previously skipped because
        // settlement only looked at QPay orders.
        docs.set("orders/order-2", {
            userId: "customer-user",
            status: "pending",
            paymentStatus: "pending",
            paymentMethod: "pickup",
            total: 2000,
            phone: "+97699112233",
            deliveryAddress: null,
            notes: "Pickup after 6pm",
        });

        const response = await app.inject({
            method: "DELETE",
            url: "/v1/me",
            headers: {
                authorization: "Bearer customer-token",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toEqual({ ok: true });
        for (const orderKey of ["orders/order-1", "orders/order-2"]) {
            expect(docs.get(orderKey)).toMatchObject({
                userId: expect.stringMatching(/^deleted:/),
                status: "cancelled",
                paymentStatus: "expired",
                phone: "00000000",
                deliveryAddress: null,
                notes: null,
                customerDataDeleted: true,
                customerDataDeletionPending: false,
            });
        }
    });
});
