import { afterAll, beforeAll, beforeEach, describe, expect, it, vi } from "vitest";
import type { FastifyInstance } from "fastify";

type StoredDoc = Record<string, unknown>;
type QueryFilter = { field: string; value: unknown };
type QuerySort = { field: string; direction: "asc" | "desc" };

const docs = new Map<string, StoredDoc>();
const verifiedTokens = new Map<string, { uid: string; role?: string }>();
const appCheckVerifyToken = vi.fn();

function clone<T>(value: T): T {
    return JSON.parse(JSON.stringify(value)) as T;
}

function docKey(collection: string, id: string) {
    return `${collection}/${id}`;
}

function normalizeWrite(data: StoredDoc) {
    return Object.entries(data).reduce<StoredDoc>((acc, [key, value]) => {
        if ((key === "createdAt" || key === "updatedAt") && value === SERVER_TIMESTAMP) {
            acc[key] = "2025-01-01T00:00:00.000Z";
            return acc;
        }
        acc[key] = value;
        return acc;
    }, {});
}

function makeRef(collection: string, id: string) {
    return {
        id,
        async get() {
            return makeSnapshot(collection, id);
        },
        async set(payload: StoredDoc, options?: { merge?: boolean }) {
            const key = docKey(collection, id);
            const existing = docs.get(key) || {};
            docs.set(key, options?.merge ? { ...existing, ...normalizeWrite(payload) } : normalizeWrite(payload));
        },
        async create(payload: StoredDoc) {
            const key = docKey(collection, id);
            if (docs.has(key)) {
                throw { code: "already-exists" };
            }
            docs.set(key, normalizeWrite(payload));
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
        get: (field: string) => data?.[field],
        ref: makeRef(collection, id),
    };
}

function matchesFilters(data: StoredDoc, filters: QueryFilter[]) {
    return filters.every((filter) => data[filter.field] === filter.value);
}

function makeQuery(
    collection: string,
    filters: QueryFilter[] = [],
    sort: QuerySort | null = null,
    maxResults: number | null = null,
) {
    return {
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
            let snapshots = [...docs.entries()]
                .filter(([key]) => key.startsWith(`${collection}/`) && !key.slice(collection.length + 1).includes("/"))
                .map(([key]) => makeSnapshot(collection, key.slice(collection.length + 1)))
                .filter((snapshot) => matchesFilters(snapshot.data() || {}, filters));

            if (sort) {
                snapshots = snapshots.sort((left, right) => {
                    const leftValue = String(left.get(sort.field) || "");
                    const rightValue = String(right.get(sort.field) || "");
                    const order = leftValue.localeCompare(rightValue);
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

const SERVER_TIMESTAMP = "__server_timestamp__";

vi.mock("firebase-admin/firestore", () => ({
    FieldValue: {
        serverTimestamp: () => SERVER_TIMESTAMP,
    },
    Timestamp: class Timestamp {
        toDate() {
            return new Date("2025-01-01T00:00:00.000Z");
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
        verifyToken: appCheckVerifyToken,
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
                set(ref: ReturnType<typeof makeRef>, payload: StoredDoc, options?: { merge?: boolean }) {
                    operations.push(() => ref.set(payload, options));
                },
                async commit() {
                    await Promise.all(operations.map((operation) => operation()));
                },
            };
        },
        collection(name: string) {
            return {
                doc(id: string) {
                    return makeRef(name, id);
                },
                where(field: string, op: string, value: unknown) {
                    return makeQuery(name).where(field, op, value);
                },
                orderBy(field: string, direction: "asc" | "desc" = "asc") {
                    return makeQuery(name).orderBy(field, direction);
                },
                async get() {
                    return makeQuery(name).get();
                },
            };
        },
    },
}));

describe("notification customer routes", () => {
    let app: FastifyInstance;

    beforeAll(async () => {
        const { buildApp } = await import("../src/app");
        app = await buildApp({ skipBootstrapping: true });
        await app.ready();
    });

    beforeEach(() => {
        docs.clear();
        verifiedTokens.clear();
        appCheckVerifyToken.mockClear();
        verifiedTokens.set("customer-token", {
            uid: "customer-user",
            role: "customer",
        });
        verifiedTokens.set("other-token", {
            uid: "other-user",
            role: "customer",
        });
    });

    afterAll(async () => {
        await app.close();
    });

    it("creates default preferences for the signed-in customer", async () => {
        const response = await app.inject({
            method: "GET",
            url: "/v1/notifications/preferences",
            headers: {
                authorization: "Bearer customer-token",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toMatchObject({
            userId: "customer-user",
            orderUpdates: true,
            promotions: true,
            newArrivals: false,
        });
        expect(docs.get("notificationPreferences/customer-user")).toMatchObject({
            userId: "customer-user",
            orderUpdates: true,
        });
    });

    it("updates only the signed-in customer's preferences", async () => {
        docs.set("notificationPreferences/other-user", {
            userId: "other-user",
            orderUpdates: true,
            promotions: true,
            newArrivals: true,
            updatedAt: "2025-01-01T00:00:00.000Z",
        });

        const response = await app.inject({
            method: "PATCH",
            url: "/v1/notifications/preferences",
            headers: {
                authorization: "Bearer customer-token",
                "content-type": "application/json",
            },
            payload: {
                orderUpdates: false,
                promotions: false,
                newArrivals: true,
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toMatchObject({
            userId: "customer-user",
            orderUpdates: false,
            promotions: false,
            newArrivals: true,
        });
        expect(docs.get("notificationPreferences/other-user")).toMatchObject({
            orderUpdates: true,
            promotions: true,
            newArrivals: true,
        });
    });

    it("registers Android device tokens against the signed-in customer", async () => {
        const response = await app.inject({
            method: "POST",
            url: "/v1/notifications/installations",
            headers: {
                authorization: "Bearer customer-token",
                "content-type": "application/json",
            },
            payload: {
                token: "android-token",
                platform: "android",
                appId: "mn.reflex",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toMatchObject({
            isActive: true,
        });
        const tokenHash = response.json().tokenHash;
        expect(typeof tokenHash).toBe("string");
        const { deviceInstallationDocId } = await import("../src/lib/notifications");
        expect(docs.get(`deviceInstallations/${deviceInstallationDocId(tokenHash, "mn.reflex")}`)).toMatchObject({
            userId: "customer-user",
            token: "android-token",
            platform: "android",
            appId: "mn.reflex",
            isActive: true,
        });
    });

    it("mirrors REFLEXAdmin installation when staff registers a customer app token", async () => {
        verifiedTokens.set("staff-customer-token", {
            uid: "staff_user",
            role: "staff",
        });
        const { hashValue } = await import("../src/lib/utils");
        const { deviceInstallationDocId } = await import("../src/lib/notifications");
        const token = "staff-customer-fcm-token";
        const tokenHash = hashValue(token);

        const response = await app.inject({
            method: "POST",
            url: "/v1/notifications/installations",
            headers: {
                authorization: "Bearer staff-customer-token",
                "content-type": "application/json",
            },
            payload: {
                token,
                platform: "ios",
                appId: "org.example.REFLEX",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(docs.get(`deviceInstallations/${deviceInstallationDocId(tokenHash, "org.example.REFLEX")}`)).toMatchObject({
            userId: "staff_user",
            appId: "org.example.REFLEX",
            isActive: true,
        });
        expect(docs.get(`deviceInstallations/${deviceInstallationDocId(tokenHash, "org.example.REFLEXAdmin")}`)).toMatchObject({
            userId: "staff_user",
            appId: "org.example.REFLEXAdmin",
            isActive: true,
        });
    });

    it("does not deactivate another customer's device installation", async () => {
        docs.set("deviceInstallations/other-installation", {
            id: "other-installation",
            userId: "other-user",
            isActive: true,
            updatedAt: "2025-01-01T00:00:00.000Z",
        });

        const response = await app.inject({
            method: "DELETE",
            url: "/v1/notifications/installations/other-installation",
            headers: {
                authorization: "Bearer customer-token",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toEqual({ deactivated: false });
        expect(docs.get("deviceInstallations/other-installation")).toMatchObject({
            userId: "other-user",
            isActive: true,
        });
    });

    it("does not mark another customer's notification as read", async () => {
        docs.set("notifications/other-notification", {
            id: "other-notification",
            userId: "other-user",
            type: "order_update",
            title: "Order updated",
            body: "Your order changed",
            payload: { orderId: "order-1" },
            isRead: false,
            createdAt: "2025-01-01T00:00:00.000Z",
        });

        const response = await app.inject({
            method: "POST",
            url: "/v1/notifications/other-notification/read",
            headers: {
                authorization: "Bearer customer-token",
            },
        });

        expect(response.statusCode).toBe(404);
        expect(docs.get("notifications/other-notification")).toMatchObject({
            userId: "other-user",
            isRead: false,
        });
    });
});
