import { afterAll, beforeAll, beforeEach, describe, expect, it, vi } from "vitest";
import type { FastifyInstance } from "fastify";
import sharp from "sharp";

type StoredDoc = Record<string, unknown>;
type QueryFilter =
    | { type: "field"; field: string; value: unknown }
    | { type: "or"; filters: QueryFilter[] };

const docs = new Map<string, StoredDoc>();
const batchDocumentReads: string[][] = [];
const queryReads: Array<{
    collection: string;
    filters: QueryFilter[];
    limit?: number;
    orderBy?: { field: string; direction: "asc" | "desc" };
}> = [];
const verifiedTokens = new Map<string, {
    uid: string;
    role?: string;
    phone_number?: string;
    email?: string;
}>();
const authUsersByPhone = new Map<string, {
    uid: string;
    email?: string;
    customClaims?: Record<string, unknown>;
}>();
let setCustomUserClaimsShouldThrow = false;
let storageSignedUrlShouldThrow = false;
const deletedStoragePaths: string[] = [];
const storageFileMetadata = new Map<string, Record<string, unknown>>();
const storageFileContents = new Map<string, Buffer>();
let storageMetadataReads = 0;

function clone<T>(value: T): T {
    return JSON.parse(JSON.stringify(value)) as T;
}

function docKey(collection: string, id: string) {
    return `${collection}/${id}`;
}

function setStoredDoc(collection: string, id: string, payload: StoredDoc) {
    docs.set(docKey(collection, id), clone(payload));
}

function mergeStoredDoc(collection: string, id: string, payload: StoredDoc) {
    const key = docKey(collection, id);
    const existing = docs.get(key) ?? {};
    docs.set(key, {
        ...clone(existing),
        ...clone(payload),
    });
}

function listCollectionDocs(collection: string) {
    return Array.from(docs.entries())
        .filter(([key]) => key.startsWith(`${collection}/`) && !key.slice(collection.length + 1).includes("/"))
        .map(([key, data]) => ({
            id: key.slice(collection.length + 1),
            data: clone(data),
        }));
}

function makeSnapshot(collection: string, id: string, data: StoredDoc) {
    return {
        id,
        exists: true,
        data: () => clone(data),
        get: (field: string) => data[field],
        ref: {
            collection,
            id,
            path: docKey(collection, id),
        },
    };
}

function normalizeFilter(raw: unknown): QueryFilter {
    if (typeof raw !== "object" || raw == null) {
        throw new Error("Unsupported filter");
    }

    if ("filters" in raw && Array.isArray((raw as { filters: unknown[] }).filters)) {
        const composite = raw as { operator?: string; filters: unknown[] };
        if (composite.operator !== "OR") {
            throw new Error(`Unsupported composite filter: ${String(composite.operator)}`);
        }

        return {
            type: "or",
            filters: composite.filters.map(normalizeFilter),
        };
    }

    const unary = raw as { field?: unknown; operator?: string; value?: unknown };
    if (typeof unary.field !== "string" || unary.operator !== "==") {
        throw new Error("Unsupported unary filter");
    }

    return {
        type: "field",
        field: unary.field,
        value: clone(unary.value),
    };
}

function matchesFilter(data: StoredDoc, filter: QueryFilter): boolean {
    if (filter.type === "field") {
        return data[filter.field] === filter.value;
    }

    return filter.filters.some((entry): boolean => matchesFilter(data, entry));
}

function makeQuery(collection: string, state?: {
    filters?: QueryFilter[];
    limit?: number;
    orderBy?: { field: string; direction: "asc" | "desc" };
}) {
    const nextState = {
        filters: state?.filters ?? [],
        limit: state?.limit,
        orderBy: state?.orderBy,
    };

    return {
        doc(id: string) {
            return {
                id,
                path: docKey(collection, id),
                async get() {
                    const data = docs.get(docKey(collection, id));
                    if (!data) {
                        return {
                            id,
                            exists: false,
                            data: () => undefined,
                            get: (_field: string) => undefined,
                        };
                    }

                    return makeSnapshot(collection, id, data);
                },
                async set(payload: StoredDoc, options?: { merge?: boolean }) {
                    if (options?.merge) {
                        mergeStoredDoc(collection, id, payload);
                    } else {
                        setStoredDoc(collection, id, payload);
                    }
                },
                async create(payload: StoredDoc) {
                    if (docs.has(docKey(collection, id))) {
                        throw { code: "already-exists" };
                    }
                    setStoredDoc(collection, id, payload);
                },
                async delete() {
                    docs.delete(docKey(collection, id));
                },
            };
        },
        async add(payload: StoredDoc) {
            const id = `${collection}_${docs.size + 1}`;
            setStoredDoc(collection, id, payload);
            return {
                id,
                path: docKey(collection, id),
            };
        },
        where(fieldOrFilter: string | unknown, operator?: string, value?: unknown) {
            const filter = typeof fieldOrFilter === "string"
                ? (() => {
                    if (operator !== "==") {
                        throw new Error(`Unsupported operator: ${operator}`);
                    }

                    return {
                        type: "field" as const,
                        field: fieldOrFilter,
                        value: clone(value),
                    };
                })()
                : normalizeFilter(fieldOrFilter);
            return makeQuery(collection, {
                ...nextState,
                filters: [
                    ...nextState.filters,
                    filter,
                ],
            });
        },
        orderBy(field: string, direction: "asc" | "desc" = "asc") {
            return makeQuery(collection, {
                ...nextState,
                orderBy: { field, direction },
            });
        },
        limit(limit: number) {
            return makeQuery(collection, {
                ...nextState,
                limit,
            });
        },
        async get() {
            queryReads.push({
                collection,
                filters: clone(nextState.filters),
                limit: nextState.limit,
                orderBy: nextState.orderBy ? { ...nextState.orderBy } : undefined,
            });
            let entries = listCollectionDocs(collection);
            if (nextState.filters.length > 0) {
                entries = entries.filter((entry) => nextState.filters.every((filter) => matchesFilter(entry.data, filter)));
            }
            if (nextState.orderBy) {
                const { field, direction } = nextState.orderBy;
                entries = entries.filter((entry) => entry.data[field] != null);
                entries = entries.sort((left, right) => {
                    const leftValue = left.data[field];
                    const rightValue = right.data[field];
                    if (leftValue === rightValue) return 0;
                    if (leftValue == null) return direction === "asc" ? -1 : 1;
                    if (rightValue == null) return direction === "asc" ? 1 : -1;
                    return leftValue < rightValue
                        ? (direction === "asc" ? -1 : 1)
                        : (direction === "asc" ? 1 : -1);
                });
            }

            if (typeof nextState.limit === "number") {
                entries = entries.slice(0, nextState.limit);
            }

            const docs = entries.map((entry) => makeSnapshot(collection, entry.id, entry.data));
            return {
                docs,
                empty: docs.length === 0,
                size: docs.length,
            };
        },
    };
}

vi.mock("../src/lib/market-insights", () => ({
    getMarketExchangeRates: vi.fn(async () => ({
        rates: [
            { currency: "USD", midRate: 3580.84, buyRate: 3570, sellRate: 3595 },
            { currency: "CNY", midRate: 527.53, buyRate: 525.5, sellRate: 529.5 },
        ],
        fetchedAt: "2026-07-01T00:00:00.000Z",
        source: "Хаан банк",
    })),
    getMacroIndicators: vi.fn(async () => ({
        indicators: [
            { code: "inflation", year: 2026, value: 7.4, previousYear: 2025, previousValue: 8.6 },
            { code: "gdpGrowth", year: 2026, value: 5.3, previousYear: 2025, previousValue: 6.8 },
            { code: "unemployment", year: 2026, value: 5, previousYear: 2025, previousValue: 5.3 },
        ],
        fetchedAt: "2026-07-01T00:00:00.000Z",
        source: "ОУВС (IMF)",
    })),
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
        getUser: vi.fn(async (uid: string) => ({
            uid,
            customClaims: {},
        })),
        getUserByPhoneNumber: vi.fn(async (phone: string) => {
            const user = authUsersByPhone.get(phone);
            if (!user) {
                throw { code: "auth/user-not-found" };
            }
            return {
                uid: user.uid,
                email: user.email,
                customClaims: clone(user.customClaims || {}),
            };
        }),
        setCustomUserClaims: vi.fn(async () => {
            if (setCustomUserClaimsShouldThrow) {
                throw new Error("auth-write-failed");
            }
        }),
        revokeRefreshTokens: vi.fn(async () => undefined),
    },
    appCheck: {
        verifyToken: vi.fn(),
    },
    storage: {
        bucket: vi.fn(() => ({
            name: "test-bucket",
            file: (objectPath: string) => ({
                async getSignedUrl() {
                    if (storageSignedUrlShouldThrow) {
                        throw new Error("signed-url-failed");
                    }
                    return [`https://signed.example/upload/${encodeURIComponent(objectPath)}`];
                },
                async save(body: Buffer) {
                    storageFileContents.set(objectPath, body);
                    if (!storageFileMetadata.has(objectPath)) {
                        storageFileMetadata.set(objectPath, {});
                    }
                    return;
                },
                async download() {
                    return [storageFileContents.get(objectPath) || Buffer.alloc(0)];
                },
                async delete() {
                    deletedStoragePaths.push(objectPath);
                    storageFileMetadata.delete(objectPath);
                    return;
                },
                async getMetadata() {
                    storageMetadataReads += 1;
                    return [{
                        metadata: clone(storageFileMetadata.get(objectPath) ?? {}),
                    }];
                },
                async setMetadata(payload: { metadata?: Record<string, unknown> }) {
                    storageFileMetadata.set(objectPath, clone(payload.metadata ?? {}));
                    return;
                },
                async exists() {
                    return [storageFileMetadata.has(objectPath)];
                },
            }),
        })),
    },
    messaging: {
        sendEachForMulticast: vi.fn(async () => ({
            successCount: 0,
            failureCount: 0,
            responses: [],
        })),
    },
    db: {
        settings: vi.fn(),
        async getAll(...refs: Array<ReturnType<ReturnType<typeof makeQuery>["doc"]>>) {
            batchDocumentReads.push(refs.map((ref) => ref.path));
            return Promise.all(refs.map((ref) => ref.get()));
        },
        batch() {
            const operations: Array<() => Promise<void>> = [];
            return {
                set(
                    ref: ReturnType<ReturnType<typeof makeQuery>["doc"]>,
                    payload: StoredDoc,
                    options?: { merge?: boolean },
                ) {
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
            get: (ref: ReturnType<ReturnType<typeof makeQuery>["doc"]>) => Promise<ReturnType<typeof makeSnapshot> | {
                id: string;
                exists: boolean;
                data: () => undefined;
                get: (_field: string) => undefined;
            }>;
            set: (ref: ReturnType<ReturnType<typeof makeQuery>["doc"]>, payload: StoredDoc, options?: { merge?: boolean }) => void;
            update: (ref: ReturnType<ReturnType<typeof makeQuery>["doc"]>, payload: StoredDoc) => void;
        }) => Promise<T>) {
            const transaction = {
                get: (ref: ReturnType<ReturnType<typeof makeQuery>["doc"]>) => ref.get(),
                update: (ref: ReturnType<ReturnType<typeof makeQuery>["doc"]>, payload: StoredDoc) => {
                    mergeStoredDoc(ref.path.slice(0, ref.path.lastIndexOf("/")), ref.id, payload);
                },
                set: (ref: ReturnType<ReturnType<typeof makeQuery>["doc"]>, payload: StoredDoc, options?: { merge?: boolean }) => {
                    void ref.set(payload, options);
                },
            };
            return handler(transaction);
        },
    },
}));

describe("admin list routes", () => {
    let app: FastifyInstance;

    beforeAll(async () => {
        const { buildApp } = await import("../src/app");
        app = await buildApp({ skipBootstrapping: true });
        await app.ready();
    });

    beforeEach(async () => {
        docs.clear();
        queryReads.length = 0;
        batchDocumentReads.length = 0;
        verifiedTokens.clear();
        authUsersByPhone.clear();
        setCustomUserClaimsShouldThrow = false;
        storageSignedUrlShouldThrow = false;
        deletedStoragePaths.length = 0;
        storageFileMetadata.clear();
        storageFileContents.clear();
        storageMetadataReads = 0;

        // Tests reuse the same FastifyInstance across cases, but each test
        // seeds different docs. Make sure the in-memory catalog cache is
        // cleared so the second test in a row sees the fresh fixture data.
        const { invalidateCatalogCache } = await import("../src/routes");
        invalidateCatalogCache();

        verifiedTokens.set("staff-token", {
            uid: "staff_user",
            role: "staff",
        });
        verifiedTokens.set("admin-token", {
            uid: "admin_user",
            role: "admin",
        });
        verifiedTokens.set("stale-staff-token", {
            uid: "staff_user",
            role: "staff",
        });
        verifiedTokens.set("customer-token", {
            uid: "customer_user",
            role: "customer",
        });

        setStoredDoc("orders", "order_1", {
            id: "order_1",
            userId: "user_1",
            phone: "+97699112233",
            deliveryAddress: { city: "UB", district: "SBD", khoroo: "1", building: "A", apartment: "1" },
            items: [],
            subtotal: 1000,
            deliveryFee: 0,
            total: 1000,
            status: "pending",
            paymentMethod: "qpay",
            paymentStatus: "pending",
            createdAt: "2025-01-01T00:00:00.000Z",
            updatedAt: "2025-01-01T00:00:00.000Z",
        });
        setStoredDoc("orders", "order_2", {
            id: "order_2",
            userId: "user_2",
            phone: "+97699112234",
            deliveryAddress: { city: "UB", district: "SBD", khoroo: "1", building: "B", apartment: "2" },
            items: [],
            subtotal: 2000,
            deliveryFee: 0,
            total: 2000,
            status: "confirmed",
            paymentMethod: "qpay",
            paymentStatus: "paid",
            createdAt: "2025-01-02T00:00:00.000Z",
            updatedAt: "2025-01-02T00:00:00.000Z",
        });
        setStoredDoc("orders", "order_3", {
            id: "order_3",
            userId: "user_3",
            phone: "+97699112235",
            deliveryAddress: { city: "UB", district: "SBD", khoroo: "1", building: "C", apartment: "3" },
            items: [],
            subtotal: 3000,
            deliveryFee: 0,
            total: 3000,
            status: "shipped",
            paymentMethod: "cash",
            paymentStatus: "paid",
            createdAt: "2025-01-03T00:00:00.000Z",
            updatedAt: "2025-01-03T00:00:00.000Z",
        });

        setStoredDoc("users", "user_1", {
            id: "user_1",
            fullName: "First User",
            phone: "+97699110001",
            role: "customer",
            createdAt: "2025-01-01T00:00:00.000Z",
            updatedAt: "2025-01-01T00:00:00.000Z",
        });
        setStoredDoc("users", "user_2", {
            id: "user_2",
            fullName: "Second User",
            phone: "+97699110002",
            role: "staff",
            createdAt: "2025-01-02T00:00:00.000Z",
            updatedAt: "2025-01-02T00:00:00.000Z",
        });
        setStoredDoc("users", "user_3", {
            id: "user_3",
            fullName: "Third User",
            phone: "+97699110003",
            role: "admin",
            createdAt: "2025-01-03T00:00:00.000Z",
            updatedAt: "2025-01-03T00:00:00.000Z",
        });

        setStoredDoc("products", "product_legacy", {
            id: "product_legacy",
            name: "Legacy Product",
            description: "Imported before timestamps and status",
            price: 1000,
            salePrice: null,
            images: [],
            sizes: ["M"],
            stock: { M: 5 },
            categoryId: null,
            featured: false,
            isNewArrival: false,
            active: true,
            sortOrder: 1,
            updatedAt: "2025-01-01T00:00:00.000Z",
        });
        setStoredDoc("products", "product_new", {
            id: "product_new",
            name: "New Product",
            description: "Has timestamps",
            price: 2000,
            salePrice: null,
            images: [],
            sizes: ["L"],
            stock: { L: 3 },
            categoryId: null,
            featured: false,
            isNewArrival: true,
            status: "active",
            sortOrder: 2,
            createdAt: "2025-01-02T00:00:00.000Z",
            updatedAt: "2025-01-02T00:00:00.000Z",
        });
        setStoredDoc("products", "product_archived", {
            id: "product_archived",
            name: "Archived Product",
            description: "Archived but should still be visible in admin",
            price: 3000,
            salePrice: null,
            images: [],
            sizes: ["S"],
            stock: { S: 0 },
            categoryId: null,
            featured: false,
            isNewArrival: false,
            status: "archived",
            sortOrder: 3,
            createdAt: "2025-01-03T00:00:00.000Z",
            updatedAt: "2025-01-03T00:00:00.000Z",
        });

        setStoredDoc("feedback", "feedback_1", {
            userId: "user_1",
            type: "bug",
            message: "Checkout failed",
            npsRating: null,
            createdAt: "2025-01-01T00:00:00.000Z",
        });
        setStoredDoc("feedback", "feedback_2", {
            userId: "user_2",
            type: "feature_request",
            message: "Add wishlists",
            npsRating: null,
            createdAt: "2025-01-02T00:00:00.000Z",
        });
        setStoredDoc("feedback", "feedback_3", {
            userId: "user_3",
            type: "nps",
            message: "Love the app",
            npsRating: 10,
            createdAt: "2025-01-03T00:00:00.000Z",
        });
    });

    afterAll(async () => {
        await app.close();
    });

    it("returns only the requested order to staff and admins", async () => {
        const getOrder = (token: string, id: string) => app.inject({
            method: "GET",
            url: `/v1/admin/orders/${id}`,
            headers: { authorization: `Bearer ${token}` },
        });
        const response = await getOrder("staff-token", "order_2");
        expect(response.statusCode).toBe(200);
        expect(response.json()).toMatchObject({ id: "order_2", userId: "user_2", total: 2000 });
        expect((await getOrder("admin-token", "order_1")).statusCode).toBe(200);
        const missing = await getOrder("staff-token", "missing");
        expect(missing.statusCode).toBe(404);
        expect(missing.json().code).toBe("order_not_found");
        expect((await getOrder("customer-token", "order_2")).statusCode).toBe(403);
    });

    it("returns full admin orders when limit is omitted", async () => {
        const response = await app.inject({
            method: "GET",
            url: "/v1/admin/orders",
            headers: {
                authorization: "Bearer staff-token",
            },
        });

        expect(response.statusCode).toBe(200);
        const body = response.json();
        expect(body).toHaveLength(3);
        expect(body.map((order: { id: string }) => order.id)).toEqual(["order_3", "order_2", "order_1"]);
    });

    it("still honors explicit order limits", async () => {
        const response = await app.inject({
            method: "GET",
            url: "/v1/admin/orders?limit=2",
            headers: {
                authorization: "Bearer admin-token",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toHaveLength(2);
    });

    it("returns full admin users when limit is omitted", async () => {
        const response = await app.inject({
            method: "GET",
            url: "/v1/admin/users",
            headers: {
                authorization: "Bearer admin-token",
            },
        });

        expect(response.statusCode).toBe(200);
        const body = response.json();
        expect(body).toHaveLength(3);
        expect(body.map((user: { id: string }) => user.id)).toEqual(["user_3", "user_2", "user_1"]);
    });

    it("lets workers run the catalog and home screen but not sales or pushes", async () => {
        const staffGet = (url: string) => app.inject({
            method: "GET",
            url,
            headers: { authorization: "Bearer staff-token" },
        });

        for (const url of ["/v1/admin/campaigns", "/v1/admin/home-settings", "/v1/admin/home-config"]) {
            expect((await staffGet(url)).statusCode, url).toBe(200);
        }
        expect((await staffGet("/v1/admin/dashboard")).statusCode).toBe(403);

        const push = await app.inject({
            method: "POST",
            url: "/v1/admin/notifications/send",
            headers: { authorization: "Bearer staff-token" },
            payload: { title: "Hi", body: "Hi", audience: "all" },
        });
        expect(push.statusCode).toBe(403);
    });

    it("rejects staff access to user management", async () => {
        const response = await app.inject({
            method: "GET",
            url: "/v1/admin/users",
            headers: {
                authorization: "Bearer staff-token",
            },
        });

        expect(response.statusCode).toBe(403);
    });

    it("lets full admins remove staff access by demoting staff to customer", async () => {
        setStoredDoc("adminAllowlist", "+97699110002", {
            phone: "+97699110002",
            role: "staff",
        });
        const response = await app.inject({
            method: "PATCH",
            url: "/v1/admin/users/user_2/role",
            headers: {
                authorization: "Bearer admin-token",
                "x-idempotency-key": "remove-staff-access",
            },
            payload: {
                role: "customer",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toEqual({ ok: true });
        expect(docs.get("users/user_2")).toMatchObject({
            role: "customer",
        });
        // The allowlist entry goes too, so the next session cannot re-grant staff.
        expect(docs.has("adminAllowlist/+97699110002")).toBe(false);
        expect(listCollectionDocs("auditLogs").find((entry) => entry.data.action === "user_role_updated")?.data).toMatchObject({
            payload: { role: "customer", removedAllowlistPhone: "+97699110002" },
        });
    });

    it("prevents admins from demoting their own account", async () => {
        setStoredDoc("users", "admin_user", {
            id: "admin_user",
            fullName: "Active Admin",
            phone: "+97699119999",
            role: "admin",
            createdAt: "2025-01-04T00:00:00.000Z",
            updatedAt: "2025-01-04T00:00:00.000Z",
        });

        const response = await app.inject({
            method: "PATCH",
            url: "/v1/admin/users/admin_user/role",
            headers: {
                authorization: "Bearer admin-token",
                "x-idempotency-key": "self-demote-admin",
            },
            payload: {
                role: "customer",
            },
        });

        expect(response.statusCode).toBe(400);
        expect(response.json()).toMatchObject({
            code: "self_role_change_forbidden",
        });
        expect(docs.get("users/admin_user")).toMatchObject({
            role: "admin",
        });
    });

    it("does not report allowlist success when granting an existing auth user fails", async () => {
        authUsersByPhone.set("+97699118888", {
            uid: "existing_auth_user",
            email: "existing@reflex.example",
        });
        setCustomUserClaimsShouldThrow = true;

        const response = await app.inject({
            method: "POST",
            url: "/v1/admin/allowlist",
            headers: {
                authorization: "Bearer admin-token",
                "x-idempotency-key": "allowlist-auth-failure",
            },
            payload: {
                phone: "+97699118888",
                role: "staff",
            },
        });

        expect(response.statusCode).toBe(500);
        expect(response.json()).toMatchObject({
            code: "internal_error",
        });
        expect(docs.has("adminAllowlist/+97699118888")).toBe(false);
        expect(listCollectionDocs("auditLogs").some((entry) => entry.data.action === "allowlist_entry_added")).toBe(false);
    });

    it("attributes existing-user allowlist grants to the admin actor", async () => {
        authUsersByPhone.set("+97699118888", {
            uid: "existing_auth_user",
            email: "existing@reflex.example",
        });

        const response = await app.inject({
            method: "POST",
            url: "/v1/admin/allowlist",
            headers: {
                authorization: "Bearer admin-token",
                "x-idempotency-key": "allowlist-existing-user-audit",
            },
            payload: {
                phone: "+97699118888",
                role: "staff",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(docs.get("users/existing_auth_user")).toMatchObject({
            role: "staff",
            phone: "+97699118888",
            email: "existing@reflex.example",
        });

        const grantAudit = listCollectionDocs("auditLogs")
            .map((entry) => entry.data)
            .find((entry) => entry.action === "allowlisted_staff_bootstrap");
        expect(grantAudit).toMatchObject({
            actorUid: "admin_user",
            actorRole: "admin",
            targetType: "user",
            targetId: "existing_auth_user",
        });
    });

    it("rejects staff attempts to change user roles", async () => {
        const response = await app.inject({
            method: "PATCH",
            url: "/v1/admin/users/user_2/role",
            headers: {
                authorization: "Bearer staff-token",
                "x-idempotency-key": "staff-role-change",
            },
            payload: {
                role: "customer",
            },
        });

        expect(response.statusCode).toBe(403);
    });

    it("does not overwrite canonical profile role from stale session claims", async () => {
        setStoredDoc("users", "staff_user", {
            id: "staff_user",
            fullName: "Canonical Admin",
            phone: "+97699119911",
            role: "admin",
            roleVersion: 123,
            createdAt: "2025-01-01T00:00:00.000Z",
            updatedAt: "2025-01-01T00:00:00.000Z",
        });

        const response = await app.inject({
            method: "GET",
            url: "/v1/admin/session",
            headers: {
                authorization: "Bearer stale-staff-token",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toMatchObject({
            profile: {
                id: "staff_user",
                role: "admin",
            },
        });
        expect(docs.get("users/staff_user")).toMatchObject({
            role: "admin",
            roleVersion: 123,
        });
    });

    it("reports admin push registration status for REFLEXAdmin installations", async () => {
        setStoredDoc("deviceInstallations", "admin_device", {
            id: "admin_device",
            userId: "admin_user",
            token: "admin-fcm-token",
            tokenHash: "admin-fcm-token",
            appId: "org.example.REFLEXAdmin",
            platform: "ios",
            isActive: true,
            registrationId: "reg_admin",
            createdAt: "2025-01-01T00:00:00.000Z",
            updatedAt: "2025-01-01T00:00:00.000Z",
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
            createdAt: "2025-01-01T00:00:00.000Z",
            updatedAt: "2025-01-01T00:00:00.000Z",
        });

        const response = await app.inject({
            method: "GET",
            url: "/v1/admin/push-registration",
            headers: {
                authorization: "Bearer admin-token",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toMatchObject({
            adminAppId: "org.example.REFLEXAdmin",
            customerAppId: "org.example.REFLEX",
            adminInstallationCount: 1,
            customerInstallationCount: 1,
            pushReadyInstallationCount: 2,
            activeInstallationCount: 2,
            registeredAppIds: expect.arrayContaining(["org.example.REFLEXAdmin", "org.example.REFLEX"]),
        });
    });

    it("registers REFLEXAdmin FCM token when session includes X-FCM-Device-Token", async () => {
        const { hashValue } = await import("../src/lib/utils");
        const { deviceInstallationDocId } = await import("../src/lib/notifications");
        const token = "session-header-fcm-token";

        const response = await app.inject({
            method: "GET",
            url: "/v1/admin/session",
            headers: {
                authorization: "Bearer admin-token",
                "x-fcm-device-token": token,
            },
        });

        expect(response.statusCode).toBe(200);
        expect(docs.get(docKey("deviceInstallations", deviceInstallationDocId(hashValue(token), "org.example.REFLEXAdmin")))).toMatchObject({
            userId: "admin_user",
            appId: "org.example.REFLEXAdmin",
            token,
            isActive: true,
        });
    });

    it("registers REFLEXAdmin device installation via admin route", async () => {
        const { hashValue } = await import("../src/lib/utils");
        const { deviceInstallationDocId } = await import("../src/lib/notifications");
        const token = "admin-route-fcm-token";

        const response = await app.inject({
            method: "POST",
            url: "/v1/admin/device-installation",
            headers: {
                authorization: "Bearer admin-token",
                "content-type": "application/json",
            },
            payload: {
                token,
                platform: "ios",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toMatchObject({
            adminAppId: "org.example.REFLEXAdmin",
            isActive: true,
        });
        expect(docs.get(docKey("deviceInstallations", deviceInstallationDocId(hashValue(token), "org.example.REFLEXAdmin")))).toMatchObject({
            userId: "admin_user",
            appId: "org.example.REFLEXAdmin",
            token,
            isActive: true,
        });
    });

    it("sends admin test order push to REFLEXAdmin installations", async () => {
        const { messaging } = await import("../src/firebase");
        const sendEachForMulticast = vi.mocked(messaging.sendEachForMulticast);
        sendEachForMulticast.mockClear();
        sendEachForMulticast.mockImplementation(async (request: { tokens?: string[] }) => ({
            successCount: request.tokens?.length ?? 0,
            failureCount: 0,
            responses: (request.tokens ?? []).map(() => ({ success: true })),
        }));

        setStoredDoc("deviceInstallations", "admin_device_test", {
            id: "admin_device_test",
            userId: "admin_user",
            token: "admin-fcm-token",
            tokenHash: "admin-fcm-token",
            appId: "org.example.REFLEXAdmin",
            platform: "ios",
            isActive: true,
            registrationId: "reg_admin_test",
            createdAt: "2025-01-01T00:00:00.000Z",
            updatedAt: "2025-01-01T00:00:00.000Z",
        });

        const response = await app.inject({
            method: "POST",
            url: "/v1/admin/push-registration/test",
            headers: {
                authorization: "Bearer admin-token",
                "content-type": "application/json",
            },
            payload: { send: true },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toMatchObject({
            adminAppId: "org.example.REFLEXAdmin",
            adminInstallationCount: 1,
            successCount: 1,
            delivered: true,
            usedFallbackPush: false,
            reason: "ok",
        });
        expect(sendEachForMulticast).toHaveBeenCalledWith(
            expect.objectContaining({
                tokens: ["admin-fcm-token"],
                data: expect.objectContaining({
                    type: "admin_new_order",
                    target: "admin_orders",
                }),
            }),
        );
    });

    it("returns legacy admin products even when createdAt is missing", async () => {
        const response = await app.inject({
            method: "GET",
            url: "/v1/admin/products",
            headers: {
                authorization: "Bearer staff-token",
            },
        });

        expect(response.statusCode).toBe(200);
        const body = response.json();
        expect(body).toHaveLength(3);
        expect(body.map((product: { id: string }) => product.id)).toEqual(
            expect.arrayContaining(["product_legacy", "product_new", "product_archived"]),
        );
    });

    it("falls back to the backend media upload proxy when signed URL generation fails", async () => {
        storageSignedUrlShouldThrow = true;

        const response = await app.inject({
            method: "POST",
            url: "/v1/admin/media/upload-url",
            headers: {
                authorization: "Bearer staff-token",
            },
            payload: {
                contentType: "image/jpeg",
                fileName: "product.jpg",
                folder: "products",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toMatchObject({
            objectPath: expect.stringMatching(/^products\/.+\.jpg$/),
            uploadUrl: expect.stringContaining("/v1/admin/media/upload?"),
            publicUrl: expect.stringContaining("https://firebasestorage.googleapis.com/v0/b/test-bucket/o/"),
            thumbnailUrl: expect.stringContaining("https://firebasestorage.googleapis.com/v0/b/test-bucket/o/products%2Fthumbs%2F"),
        });
    });

    it("returns production media proxy URLs with the /api prefix", async () => {
        const response = await app.inject({
            method: "POST",
            url: "/v1/admin/media/upload-url",
            headers: {
                authorization: "Bearer staff-token",
                "x-forwarded-host": "demo.cloudfunctions.net.invalid",
                "x-forwarded-proto": "https",
            },
            payload: {
                contentType: "image/jpeg",
                fileName: "product.jpg",
                folder: "products",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toMatchObject({
            uploadUrl: expect.stringContaining("https://demo.cloudfunctions.net.invalid/api/v1/admin/media/upload?"),
            publicUrl: expect.stringContaining("https://firebasestorage.googleapis.com/v0/b/test-bucket/o/"),
            thumbnailUrl: expect.stringContaining("https://firebasestorage.googleapis.com/v0/b/test-bucket/o/products%2Fthumbs%2F"),
        });
    });

    it("does not mint public media tokens for non-public storage paths", async () => {
        storageFileMetadata.set("private/secret.txt", {});

        const response = await app.inject({
            method: "GET",
            url: "/v1/media?objectPath=private%2Fsecret.txt",
        });

        expect(response.statusCode).toBe(404);
        expect(storageFileMetadata.get("private/secret.txt")).toEqual({});
    });

    it("rejects admin media uploads outside public media folders", async () => {
        const response = await app.inject({
            method: "PUT",
            url: "/v1/admin/media/upload?objectPath=private%2Fsecret.txt&contentType=text/plain",
            headers: {
                authorization: "Bearer staff-token",
                "content-type": "application/octet-stream",
            },
            payload: Buffer.from("secret"),
        });

        expect(response.statusCode).toBe(400);
        expect(response.json()).toMatchObject({
            code: "media_path_forbidden",
        });
        expect(storageFileMetadata.has("private/secret.txt")).toBe(false);
    });

    it("rejects media uploads that are not a supported image or video type", async () => {
        const response = await app.inject({
            method: "PUT",
            url: "/v1/admin/media/upload?objectPath=products%2Fclip.gif&contentType=image/gif",
            headers: {
                authorization: "Bearer staff-token",
                "content-type": "image/gif",
            },
            payload: Buffer.from("gif"),
        });

        expect(response.statusCode).toBe(415);
        expect(response.json()).toMatchObject({ code: "media_type_unsupported" });
        expect(storageFileMetadata.has("products/clip.gif")).toBe(false);
    });

    it("accepts videos over 1 MiB and audits media upload and delete", async () => {
        const upload = await app.inject({
            method: "PUT",
            url: "/v1/admin/media/upload?objectPath=products%2Fclip.mp4&contentType=video/mp4",
            headers: {
                authorization: "Bearer admin-token",
                "content-type": "video/mp4",
            },
            payload: Buffer.alloc(3 * 1024 * 1024),
        });
        expect(upload.statusCode).toBe(200);

        const remove = await app.inject({
            method: "DELETE",
            url: "/v1/admin/media?objectPath=products%2Fclip.mp4",
            headers: {
                authorization: "Bearer admin-token",
            },
        });
        expect(remove.statusCode).toBe(200);

        const audits = listCollectionDocs("auditLogs").map((entry) => entry.data);
        expect(audits).toContainEqual(expect.objectContaining({
            action: "media_uploaded",
            targetId: "products/clip.mp4",
            payload: { contentType: "video/mp4", bytes: 3 * 1024 * 1024 },
        }));
        expect(audits).toContainEqual(expect.objectContaining({ action: "media_deleted", targetId: "products/clip.mp4" }));
    });

    it("rejects admin media deletes outside public media folders", async () => {
        storageFileMetadata.set("private/secret.txt", {});

        const response = await app.inject({
            method: "DELETE",
            url: "/v1/admin/media?objectPath=private%2Fsecret.txt",
            headers: {
                authorization: "Bearer admin-token",
            },
        });

        expect(response.statusCode).toBe(400);
        expect(response.json()).toMatchObject({
            code: "media_path_forbidden",
        });
        expect(deletedStoragePaths).not.toContain("private/secret.txt");
        expect(storageFileMetadata.get("private/secret.txt")).toEqual({});
    });

    it("rejects staff attempts to delete public media", async () => {
        storageFileMetadata.set("products/product.jpg", {});

        const response = await app.inject({
            method: "DELETE",
            url: "/v1/admin/media?objectPath=products%2Fproduct.jpg",
            headers: {
                authorization: "Bearer staff-token",
            },
        });

        expect(response.statusCode).toBe(403);
        expect(deletedStoragePaths).not.toContain("products/product.jpg");
        expect(storageFileMetadata.get("products/product.jpg")).toEqual({});
    });

    it("caches public search config and invalidates it when mobile app config changes", async () => {
        setStoredDoc("appSettings", "mobile", {
            minimumAppVersion: "1.0.0",
            latestAppVersion: "1.0.1",
            forceUpdate: false,
            algoliaAppId: "APP_A",
            algoliaSearchApiKey: "KEY_A",
            createdAt: "2025-01-01T00:00:00.000Z",
            updatedAt: "2025-01-01T00:00:00.000Z",
        });

        const firstResponse = await app.inject({
            method: "GET",
            url: "/v1/search/config",
        });
        expect(firstResponse.statusCode).toBe(200);
        expect(firstResponse.headers["cache-control"]).toBe("public, max-age=60, s-maxage=300");
        expect(firstResponse.json()).toMatchObject({
            appId: "APP_A",
            searchApiKey: "KEY_A",
        });

        setStoredDoc("appSettings", "mobile", {
            minimumAppVersion: "1.0.0",
            latestAppVersion: "1.0.1",
            forceUpdate: false,
            algoliaAppId: "APP_B",
            algoliaSearchApiKey: "KEY_B",
            createdAt: "2025-01-01T00:00:00.000Z",
            updatedAt: "2025-01-01T00:00:00.000Z",
        });
        const cachedResponse = await app.inject({
            method: "GET",
            url: "/v1/search/config",
        });
        expect(cachedResponse.statusCode).toBe(200);
        expect(cachedResponse.json()).toMatchObject({
            appId: "APP_A",
            searchApiKey: "KEY_A",
        });

        const updateResponse = await app.inject({
            method: "PUT",
            url: "/v1/admin/app-config/mobile",
            headers: {
                authorization: "Bearer admin-token",
                "idempotency-key": "mobile-config-cache-invalidation",
            },
            payload: {
                minimumAppVersion: "1.0.0",
                latestAppVersion: "1.0.2",
                forceUpdate: false,
                algoliaAppId: "APP_C",
                algoliaSearchApiKey: "KEY_C",
            },
        });
        expect(updateResponse.statusCode).toBe(200);

        const refreshedResponse = await app.inject({
            method: "GET",
            url: "/v1/search/config",
        });
        expect(refreshedResponse.statusCode).toBe(200);
        expect(refreshedResponse.json()).toMatchObject({
            appId: "APP_C",
            searchApiKey: "KEY_C",
        });
    });

    it("falls back to env Algolia defaults when mobile settings store blank values", async () => {
        const previousAppId = process.env.ALGOLIA_APP_ID;
        const previousSearchKey = process.env.ALGOLIA_SEARCH_API_KEY;
        process.env.ALGOLIA_APP_ID = "ENV_APP";
        process.env.ALGOLIA_SEARCH_API_KEY = "ENV_SEARCH_KEY";

        try {
            setStoredDoc("appSettings", "mobile", {
                minimumAppVersion: "1.0.0",
                latestAppVersion: "1.0.1",
                forceUpdate: false,
                algoliaAppId: "",
                algoliaSearchApiKey: "   ",
                createdAt: "2025-01-01T00:00:00.000Z",
                updatedAt: "2025-01-01T00:00:00.000Z",
            });

            // Bust any search-config cache from prior tests by updating mobile settings
            // through the same path that clears caches.
            const updateResponse = await app.inject({
                method: "PUT",
                url: "/v1/admin/app-config/mobile",
                headers: {
                    authorization: "Bearer admin-token",
                    "idempotency-key": "mobile-config-blank-algolia-fallback",
                },
                payload: {
                    minimumAppVersion: "1.0.0",
                    latestAppVersion: "1.0.1",
                    forceUpdate: false,
                    algoliaAppId: "",
                    algoliaSearchApiKey: "",
                },
            });
            expect(updateResponse.statusCode).toBe(200);

            const response = await app.inject({
                method: "GET",
                url: "/v1/search/config",
            });
            expect(response.statusCode).toBe(200);
            expect(response.json()).toMatchObject({
                appId: "ENV_APP",
                searchApiKey: "ENV_SEARCH_KEY",
                indexName: "products",
            });
        } finally {
            if (previousAppId == null) delete process.env.ALGOLIA_APP_ID;
            else process.env.ALGOLIA_APP_ID = previousAppId;
            if (previousSearchKey == null) delete process.env.ALGOLIA_SEARCH_API_KEY;
            else process.env.ALGOLIA_SEARCH_API_KEY = previousSearchKey;
        }
    });

    it("rejects excessively long search input before reading products", async () => {
        const response = await app.inject({ method: "GET", url: "/v1/search?q=" + "a".repeat(201) });
        expect(response.statusCode).toBe(400);
        expect(queryReads.some(read => read.collection === "products")).toBe(false);
    });

    it("searches active products across English and Mongolian, with names before descriptions", async () => {
        mergeStoredDoc("products", "product_new", { name: "Урт платье", colors: ["Хар"], description: "#ZARA" });
        mergeStoredDoc("products", "product_legacy", { name: "Jumpsuit", description: "Dress" });
        mergeStoredDoc("products", "product_archived", { name: "Black Dress" });
        const search = async (query: string) => {
            const response = await app.inject({ method: "GET", url: "/v1/search?q=" + encodeURIComponent(query) });
            expect(response.statusCode).toBe(200);
            return response.json().map((product: { name: string }) => product.name);
        };
        expect(await search("комбинзон")).toEqual(["Jumpsuit"]);
        expect(await search("kombinozn")).toEqual(["Jumpsuit"]);
        expect(await search("har palja")).toEqual(["Урт платье"]);
        expect(await search("dress")).toEqual(["Урт платье", "Jumpsuit"]);
        expect(await search("black ZARA даашинз")).toEqual(["Урт платье"]);
        expect(await search("red dress")).toEqual([]);
    });

    it("searches the full public catalog instead of only the first page of products", async () => {
        for (let index = 0; index < 120; index += 1) {
            setStoredDoc("products", `product_search_filler_${index}`, {
                id: `product_search_filler_${index}`,
                name: `Filler Product ${index}`,
                description: "Plain catalog item",
                price: 2500,
                salePrice: null,
                images: [],
                sizes: ["M"],
                stock: { M: 2 },
                categoryId: null,
                featured: false,
                isNewArrival: false,
                status: "active",
                sortOrder: index,
                createdAt: "2025-01-04T00:00:00.000Z",
                updatedAt: "2025-01-04T00:00:00.000Z",
            });
        }
        setStoredDoc("products", "product_search_tail", {
            id: "product_search_tail",
            name: "Tail Product",
            description: "needle appears after the old first page",
            price: 3500,
            salePrice: null,
            images: [],
            sizes: ["M"],
            stock: { M: 2 },
            categoryId: null,
            featured: false,
            isNewArrival: false,
            status: "active",
            sortOrder: 120,
            createdAt: "2025-01-04T00:00:00.000Z",
            updatedAt: "2025-01-04T00:00:00.000Z",
        });

        const response = await app.inject({
            method: "GET",
            url: "/v1/search?q=needle",
        });

        expect(response.statusCode).toBe(200);
        expect(response.json().map((product: { id: string }) => product.id)).toEqual(["product_search_tail"]);
        const productQueryLimits = queryReads
            .filter((read) => read.collection === "products" && read.limit != null)
            .map((read) => read.limit ?? 0);
        expect(Math.max(...productQueryLimits)).toBe(500);
    });

    it("shares cached public category and campaign reads across home and list routes", async () => {
        setStoredDoc("categories", "category_cached", {
            id: "category_cached",
            name: "Cached Category",
            icon: null,
            imageUrl: null,
            sortOrder: 1,
            createdAt: "2025-01-04T00:00:00.000Z",
            updatedAt: "2025-01-04T00:00:00.000Z",
        });
        setStoredDoc("campaigns", "campaign_cached", {
            id: "campaign_cached",
            title: "Cached Campaign",
            subtitle: null,
            imageUrl: "https://example.com/campaign.jpg",
            videoUrl: null,
            ctaText: null,
            linkType: "none",
            linkId: null,
            externalUrl: null,
            isActive: true,
            sortOrder: 1,
            startsAt: null,
            endsAt: null,
            createdAt: "2025-01-04T00:00:00.000Z",
            updatedAt: "2025-01-04T00:00:00.000Z",
        });
        setStoredDoc("campaigns", "dummy-hero-cached", {
            id: "dummy-hero-cached",
            title: "Placeholder Campaign",
            subtitle: null,
            imageUrl: "https://images.unsplash.com/photo-1483985988355-763728e1935b",
            videoUrl: null,
            ctaText: null,
            linkType: "collection",
            linkId: "new-arrivals",
            externalUrl: null,
            isActive: true,
            sortOrder: 0,
            startsAt: null,
            endsAt: null,
            createdAt: "2025-01-04T00:00:00.000Z",
            updatedAt: "2025-01-04T00:00:00.000Z",
        });
        setStoredDoc("appSettings", "home", {
            featuredHeader: "Трэнд",
            featuredProductIds: [],
            featuredLinkMode: "same_as_hero",
            featuredHeroCampaignId: "dummy-hero-cached",
            featuredCustomCategoryId: null,
            showFeaturedSection: true,
            showNewArrivalsSection: true,
            showSaleSection: true,
            showRecentlyViewedSection: true,
            homeSections: [],
            createdAt: "2025-01-04T00:00:00.000Z",
            updatedAt: "2025-01-04T00:00:00.000Z",
        });

        const homeResponse = await app.inject({
            method: "GET",
            url: "/v1/catalog/home",
        });
        expect(homeResponse.statusCode).toBe(200);
        expect(homeResponse.json().campaigns.map((campaign: { id: string }) => campaign.id)).toEqual(["campaign_cached"]);
        expect(homeResponse.json().homeSettings.featuredHeroCampaignId).toBeNull();
        expect(homeResponse.json().categories.map((category: { id: string }) => category.id)).toContain("category_cached");

        queryReads.length = 0;
        const categoriesResponse = await app.inject({
            method: "GET",
            url: "/v1/catalog/categories",
        });
        const campaignsResponse = await app.inject({
            method: "GET",
            url: "/v1/catalog/campaigns",
        });

        expect(categoriesResponse.statusCode).toBe(200);
        expect(campaignsResponse.statusCode).toBe(200);
        expect(campaignsResponse.json().map((campaign: { id: string }) => campaign.id)).toEqual(["campaign_cached"]);
        expect(queryReads.filter((read) => read.collection === "categories" || read.collection === "campaigns")).toEqual([]);
    });

    it("lets workers and admins hard delete products and storage-backed images", async () => {
        setStoredDoc("products", "product_delete_me", {
            id: "product_delete_me",
            name: "Delete Me",
            description: "Should disappear instead of becoming inactive",
            price: 4500,
            salePrice: null,
            images: [
                "https://firebasestorage.googleapis.com/v0/b/test-bucket/o/products%2Fdelete-me_0.jpg?alt=media&token=abc",
                "products/delete-me_1.jpg",
                "private/secret.jpg",
            ],
            sizes: ["M"],
            stock: { M: 1 },
            status: "active",
            sortOrder: 10,
            createdAt: "2025-01-04T00:00:00.000Z",
            updatedAt: "2025-01-04T00:00:00.000Z",
        });
        setStoredDoc("appSettings", "home", {
            featuredHeader: "Трэнд",
            featuredProductIds: ["product_delete_me", "product_new"],
            featuredLinkMode: "custom_products",
            featuredHeroCampaignId: null,
            featuredCustomCategoryId: null,
            showFeaturedSection: true,
            showNewArrivalsSection: true,
            showSaleSection: true,
            showRecentlyViewedSection: true,
            homeSections: [{
                id: "manual-delete-test",
                title: "Manual",
                kind: "manual",
                productIds: ["product_delete_me", "product_new"],
                categoryId: null,
                linkMode: "all",
                linkCategoryId: null,
                layout: "horizontal",
                isVisible: true,
                sortOrder: 0,
            }],
        });

        const customerResponse = await app.inject({
            method: "DELETE",
            url: "/v1/admin/products/product_delete_me",
            headers: {
                authorization: "Bearer customer-token",
            },
        });

        expect(customerResponse.statusCode).toBe(403);
        expect(docs.has("products/product_delete_me")).toBe(true);
        expect(deletedStoragePaths).toEqual([]);

        const response = await app.inject({
            method: "DELETE",
            url: "/v1/admin/products/product_delete_me",
            headers: {
                authorization: "Bearer staff-token",
                "idempotency-key": "delete-product-media",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toEqual({ ok: true });
        expect(docs.has("products/product_delete_me")).toBe(false);
        expect(deletedStoragePaths).toEqual([
            "products/delete-me_0.jpg",
            "products/thumbs/delete-me_0.jpg",
            "products/delete-me_1.jpg",
            "products/thumbs/delete-me_1.jpg",
        ]);
        expect(docs.get("appSettings/home")).toMatchObject({
            featuredProductIds: ["product_new"],
            homeSections: [
                expect.objectContaining({
                    id: "manual-delete-test",
                    productIds: ["product_new"],
                }),
            ],
        });
    });

    it("never deletes customer avatars when a worker deletes a product", async () => {
        setStoredDoc("products", "product_avatar_trap", {
            id: "product_avatar_trap",
            name: "Avatar Trap",
            description: "Points at a customer avatar",
            price: 1000,
            salePrice: null,
            images: ["avatars/customer_1.jpg", "products/avatar-trap_0.jpg"],
            sizes: ["M"],
            stock: { M: 1 },
            status: "active",
            sortOrder: 11,
            createdAt: "2025-01-04T00:00:00.000Z",
            updatedAt: "2025-01-04T00:00:00.000Z",
        });

        const response = await app.inject({
            method: "DELETE",
            url: "/v1/admin/products/product_avatar_trap",
            headers: {
                authorization: "Bearer staff-token",
                "idempotency-key": "delete-avatar-trap",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(deletedStoragePaths).not.toContain("avatars/customer_1.jpg");
        expect(deletedStoragePaths).toContain("products/avatar-trap_0.jpg");
    });

    it("deletes duplicate-product media with thumbnails and raw storage paths", async () => {
        setStoredDoc("products", "product_duplicate_delete_me", {
            id: "product_duplicate_delete_me",
            name: "Duplicate Delete Me",
            description: "Maintenance deletion should clean media",
            price: 4500,
            salePrice: null,
            images: [
                "https://firebasestorage.googleapis.com/v0/b/test-bucket/o/products%2Fduplicate-delete_0.jpg?alt=media&token=abc",
                "products/duplicate-delete_1.jpg",
            ],
            sizes: ["M"],
            stock: { M: 1 },
            status: "active",
            sortOrder: 10,
            createdAt: "2025-01-04T00:00:00.000Z",
            updatedAt: "2025-01-04T00:00:00.000Z",
        });

        const response = await app.inject({
            method: "POST",
            url: "/v1/admin/maintenance/delete-duplicate-products",
            headers: {
                authorization: "Bearer admin-token",
                "idempotency-key": "delete-duplicate-media",
            },
            payload: {
                productIds: ["product_duplicate_delete_me"],
                deleteStorageObjects: true,
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toMatchObject({
            deleted: 1,
            storageObjectsDeleted: 2,
        });
        expect(docs.has("products/product_duplicate_delete_me")).toBe(false);
        expect(deletedStoragePaths).toEqual([
            "products/duplicate-delete_0.jpg",
            "products/thumbs/duplicate-delete_0.jpg",
            "products/duplicate-delete_1.jpg",
            "products/thumbs/duplicate-delete_1.jpg",
        ]);
    });

    it.each([
        { label: "metadata with an editor baseline", desired: { L: 3 }, expected: { L: 3 }, current: { L: 2 }, status: 200, saved: { L: 2 } },
        // A sale took L from 3 to 2 while the form was open; +3 lands on top of it.
        { label: "stale explicit stock edit", desired: { L: 6 }, expected: { L: 3 }, current: { L: 2 }, status: 200, saved: { L: 5 } },
        { label: "stale stock cut below live", desired: { L: 0 }, expected: { L: 3 }, current: { L: 2 }, status: 200, saved: { L: 0 } },
        { label: "size added elsewhere while the form was open", desired: { L: 4 }, expected: { L: 3 }, current: { L: 3, M: 1 }, status: 200, saved: { L: 4, M: 1 } },
        { label: "legacy edit from a pre-2.0 admin build", desired: { L: 3 }, expected: undefined, current: { L: 2 }, status: 200, saved: { L: 3 } },
        { label: "fresh explicit stock edit", desired: { L: 6 }, expected: { L: 3 }, current: { L: 3 }, status: 200, saved: { L: 6 } },
        { label: "size removal", desired: {}, expected: { L: 3 }, current: { L: 3 }, status: 200, saved: {} },
    ])("protects inventory during $label", async ({ desired, expected, current, status, saved }) => {
        const original = clone(docs.get("products/product_new")!);
        mergeStoredDoc("products", "product_new", { stock: current });
        const response = await app.inject({
            method: "PUT",
            url: "/v1/admin/products/product_new",
            headers: { authorization: "Bearer staff-token", "idempotency-key": "inventory-edit" },
            payload: { ...original, name: "Renamed", stock: desired, expectedStock: expected },
        });
        expect(response.statusCode).toBe(status);
        expect(docs.get("products/product_new")?.stock).toEqual(saved);
        expect(docs.get("products/product_new")).not.toHaveProperty("expectedStock");
        expect(response.json().stock).toEqual(saved);
        expect(docs.get("products/product_new")?.name).toBe("Renamed");
    });

    it("rejects stale catalog edits and never stores the editor's version", async () => {
        const original = clone(docs.get("products/product_new")!);
        const save = (key: string) => app.inject({
            method: "PUT", url: "/v1/admin/products/product_new",
            headers: { authorization: "Bearer staff-token", "idempotency-key": key },
            payload: { ...original, name: "Renamed", expectedUpdatedAt: original.updatedAt },
        });
        expect((await save("save")).statusCode).toBe(200);
        expect(docs.get("products/product_new")).not.toHaveProperty("expectedUpdatedAt");
        mergeStoredDoc("products", "product_new", { status: "archived", updatedAt: "2026-01-01T00:00:00.000Z" });
        const stale = await save("reopen");
        expect(stale.statusCode).toBe(409);
        expect(stale.json().code).toBe("editor_stale");
        expect(docs.get("products/product_new")?.status).toBe("archived");
    });

    it("does not apply a stock delta twice if post-commit work fails", async () => {
        const original = clone(docs.get("products/product_new")!);
        const request = () => app.inject({
            method: "PUT", url: "/v1/admin/products/product_new",
            headers: { authorization: "Bearer staff-token", "idempotency-key": "restock-retry" },
            payload: { ...original, stock: { L: 6 }, expectedStock: { L: 3 } },
        });
        expect((await request()).statusCode).toBe(200);
        const record = Array.from(docs.entries()).find(([key]) => key.startsWith("opsState/idempotency_"))!;
        // Simulate the failed side effect leaving the claim retryable, then an intervening sale.
        setStoredDoc("opsState", record[0].split("/")[1], { ...record[1], status: "failed" });
        mergeStoredDoc("products", "product_new", { stock: { L: 5 } });
        expect((await request()).statusCode).toBe(200);
        expect(docs.get("products/product_new")?.stock).toEqual({ L: 5 });
    });

    it("does not recreate a deleted product from a stale editor", async () => {
        const original = clone(docs.get("products/product_new")!);
        docs.delete("products/product_new");
        const response = await app.inject({
            method: "PUT",
            url: "/v1/admin/products/product_new",
            headers: { authorization: "Bearer staff-token", "idempotency-key": "deleted-edit" },
            payload: { ...original, expectedStock: original.stock },
        });
        expect(response.statusCode).toBe(404);
        expect(docs.has("products/product_new")).toBe(false);
    });

    it("stops showing expired sale prices while the full catalog is cached", async () => {
        const now = Date.now();
        const clock = vi.spyOn(Date, "now").mockReturnValue(now);
        try {
            mergeStoredDoc("products", "product_new", { salePrice: 1000, saleEndsAt: new Date(now + 10000).toISOString() });
            const load = async () => {
                const response = await app.inject({ method: "GET", url: "/v1/catalog/products?limit=500" });
                return response.json().find((product: { id: string }) => product.id === "product_new");
            };
            expect(await load()).toMatchObject({ salePrice: 1000 });
            clock.mockReturnValue(now + 11000);
            expect(await load()).toMatchObject({ salePrice: null, saleEndsAt: null });
        } finally {
            clock.mockRestore();
        }
    });

    it("preserves the independent legacy queries when the combined page fills up", async () => {
        const original = docs.get("products/product_new")!;
        for (let i = 0; i < 500; i++) {
            const id = "old_" + i;
            setStoredDoc("products", id, { ...original, id, sortOrder: i, status: "archived", active: true });
        }
        setStoredDoc("products", "product_new", { ...original, sortOrder: 501, active: false, isActive: false });
        const list = await app.inject({ method: "GET", url: "/v1/catalog/products?limit=500" });
        expect(list.statusCode).toBe(200);
        expect(list.json()).toContainEqual(expect.objectContaining({ id: "product_new" }));
    });

    it.each(["archive", "delete"])("checks product visibility after a remote %s despite a warm list", async (action) => {
        const path = "/v1/catalog/products";
        const list = await app.inject({ method: "GET", url: path + "?limit=500" });
        expect(list.json()).toContainEqual(expect.objectContaining({ id: "product_new" }));
        if (action === "archive") {
            mergeStoredDoc("products", "product_new", { status: "archived" });
        } else {
            docs.delete("products/product_new");
        }
        const detail = await app.inject({ method: "GET", url: path + "/product_new" });
        expect(detail.statusCode).toBe(404);
    });

    it("shares warmed home data across hosts while building host-specific thumbnails", async () => {
        mergeStoredDoc("products", "product_new", {
            images: [{
                url: "https://firebasestorage.googleapis.com/v0/b/test-bucket/o/products%2Fitem.jpg?alt=media&token=example",
                thumbnailUrl: null,
                isVideo: false,
                sortOrder: 0,
            }],
        });
        const url = "/v1/catalog/home";
        const warm = await app.inject({ method: "GET", url, headers: { host: "warm.example.org", "x-reflex-warm": "1" } });
        expect(warm.body).toContain("http://warm.example.org/v1/media/thumbnail?");
        const reads = vi.spyOn(docs, "get");
        try {
            const shop = await app.inject({ method: "GET", url, headers: { host: "shop.example.org" } });
            expect(shop.body).toContain("http://shop.example.org/v1/media/thumbnail?");
            expect(shop.body).not.toContain("warm.example.org");
            expect(reads).not.toHaveBeenCalledWith("appSettings/catalogHomeSnapshot");
        } finally {
            reads.mockRestore();
        }
    });

    it("invalidates public catalog cache after admin product updates", async () => {
        const firstResponse = await app.inject({
            method: "GET",
            url: "/v1/catalog/products?limit=500",
        });
        expect(firstResponse.statusCode).toBe(200);
        expect(firstResponse.json().find((product: { id: string }) => product.id === "product_new")).toMatchObject({
            name: "New Product",
        });

        const updateResponse = await app.inject({
            method: "PUT",
            url: "/v1/admin/products/product_new",
            headers: {
                authorization: "Bearer staff-token",
                "idempotency-key": "rename-product-new",
            },
            payload: {
                name: "Renamed Product",
                description: "Has timestamps",
                price: 2000,
                salePrice: null,
                images: [],
                colors: [],
                sizes: ["L"],
                stock: { L: 3 },
                categoryId: null,
                featured: false,
                isNewArrival: true,
                status: "active",
                externalUrl: null,
                sortOrder: 2,
            },
        });
        expect(updateResponse.statusCode).toBe(200);

        const secondResponse = await app.inject({
            method: "GET",
            url: "/v1/catalog/products?limit=500",
        });
        expect(secondResponse.statusCode).toBe(200);
        expect(secondResponse.json().find((product: { id: string }) => product.id === "product_new")).toMatchObject({
            name: "Renamed Product",
        });
    });

    it("persists product image colors from admin updates", async () => {
        const response = await app.inject({
            method: "PUT",
            url: "/v1/admin/products/product_new",
            headers: {
                authorization: "Bearer staff-token",
                "idempotency-key": "product-image-colors",
            },
            payload: {
                name: "Color Product",
                description: "Has color images",
                price: 2000,
                salePrice: null,
                images: [
                    {
                        url: "https://cdn.example.invalid/color-black.jpg",
                        color: "black",
                        isVideo: false,
                        sortOrder: 0,
                    },
                    {
                        url: "https://cdn.example.invalid/color-blue.jpg",
                        color: "Blue",
                        isVideo: false,
                        sortOrder: 1,
                    },
                ],
                colors: ["Black", "Red", "Black"],
                sizes: ["L"],
                stock: { L: 3 },
                categoryId: null,
                featured: false,
                isNewArrival: true,
                status: "active",
                externalUrl: null,
                sortOrder: 2,
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json().colors).toEqual(["Black", "Red"]);
        expect(response.json().images[0]).toMatchObject({ color: "Black" });
        expect(response.json().images[1]).not.toHaveProperty("color");
    });

    it("deleting a category clears product and home references", async () => {
        setStoredDoc("categories", "category_delete_me", {
            id: "category_delete_me",
            name: "Delete Category",
            icon: null,
            imageUrl: null,
            sortOrder: 1,
            createdAt: "2025-01-04T00:00:00.000Z",
            updatedAt: "2025-01-04T00:00:00.000Z",
        });
        setStoredDoc("products", "product_in_deleted_category", {
            id: "product_in_deleted_category",
            name: "Category Product",
            description: "Should become uncategorized",
            price: 2500,
            salePrice: null,
            images: [],
            sizes: ["M"],
            stock: { M: 1 },
            categoryId: "category_delete_me",
            featured: false,
            isNewArrival: false,
            status: "active",
            sortOrder: 3,
            createdAt: "2025-01-04T00:00:00.000Z",
            updatedAt: "2025-01-04T00:00:00.000Z",
        });
        setStoredDoc("appSettings", "home", {
            featuredHeader: "Трэнд",
            featuredProductIds: ["product_new"],
            featuredLinkMode: "custom_category",
            featuredHeroCampaignId: null,
            featuredCustomCategoryId: "category_delete_me",
            showFeaturedSection: true,
            showNewArrivalsSection: true,
            showSaleSection: true,
            showRecentlyViewedSection: true,
            homeSections: [
                {
                    id: "category-delete-test",
                    title: "Deleted Category",
                    kind: "category",
                    productIds: [],
                    categoryId: "category_delete_me",
                    linkMode: "category",
                    linkCategoryId: "category_delete_me",
                    layout: "horizontal",
                    isVisible: true,
                    sortOrder: 0,
                },
                {
                    id: "manual-category-link",
                    title: "Manual Link",
                    kind: "manual",
                    productIds: ["product_new"],
                    categoryId: null,
                    linkMode: "category",
                    linkCategoryId: "category_delete_me",
                    layout: "showcase",
                    isVisible: true,
                    sortOrder: 1,
                },
            ],
        });

        const response = await app.inject({
            method: "DELETE",
            url: "/v1/admin/categories/category_delete_me",
            headers: {
                authorization: "Bearer admin-token",
                "idempotency-key": "delete-category-references",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(docs.has("categories/category_delete_me")).toBe(false);
        expect(docs.get("products/product_in_deleted_category")).toMatchObject({
            categoryId: null,
        });
        expect(docs.get("appSettings/home")).toMatchObject({
            featuredCustomCategoryId: null,
            featuredLinkMode: "custom_products",
            homeSections: [
                expect.objectContaining({
                    id: "manual-category-link",
                    linkMode: "all",
                    linkCategoryId: null,
                }),
            ],
        });
    });

    it("deleting a canonical merged category clears legacy alias references", async () => {
        const canonicalCategoryId = "өсгийтэй-ардаа-задгай-сандал";
        const legacyCategoryId = "өсгийтэй-задгай-сандал";

        setStoredDoc("categories", canonicalCategoryId, {
            id: canonicalCategoryId,
            name: "Canonical Sandal",
            icon: null,
            imageUrl: null,
            sortOrder: 1,
            createdAt: "2025-01-04T00:00:00.000Z",
            updatedAt: "2025-01-04T00:00:00.000Z",
        });
        setStoredDoc("products", "product_in_legacy_alias_category", {
            id: "product_in_legacy_alias_category",
            name: "Legacy Alias Product",
            description: "Should become uncategorized",
            price: 2500,
            salePrice: null,
            images: [],
            sizes: ["M"],
            stock: { M: 1 },
            categoryId: legacyCategoryId,
            featured: false,
            isNewArrival: false,
            status: "active",
            sortOrder: 3,
            createdAt: "2025-01-04T00:00:00.000Z",
            updatedAt: "2025-01-04T00:00:00.000Z",
        });
        setStoredDoc("products", "product_in_canonical_category", {
            id: "product_in_canonical_category",
            name: "Canonical Product",
            description: "Should become uncategorized",
            price: 2500,
            salePrice: null,
            images: [],
            sizes: ["M"],
            stock: { M: 1 },
            categoryId: canonicalCategoryId,
            featured: false,
            isNewArrival: false,
            status: "active",
            sortOrder: 4,
            createdAt: "2025-01-04T00:00:00.000Z",
            updatedAt: "2025-01-04T00:00:00.000Z",
        });
        setStoredDoc("appSettings", "home", {
            featuredHeader: "Трэнд",
            featuredProductIds: [],
            featuredLinkMode: "custom_category",
            featuredHeroCampaignId: null,
            featuredCustomCategoryId: legacyCategoryId,
            showFeaturedSection: true,
            showNewArrivalsSection: true,
            showSaleSection: true,
            showRecentlyViewedSection: true,
            homeSections: [
                {
                    id: "legacy-category-section",
                    title: "Legacy Category",
                    kind: "category",
                    productIds: [],
                    categoryId: legacyCategoryId,
                    linkMode: "category",
                    linkCategoryId: legacyCategoryId,
                    layout: "horizontal",
                    isVisible: true,
                    sortOrder: 0,
                },
                {
                    id: "canonical-category-link",
                    title: "Canonical Link",
                    kind: "manual",
                    productIds: ["product_new"],
                    categoryId: null,
                    linkMode: "category",
                    linkCategoryId: canonicalCategoryId,
                    layout: "showcase",
                    isVisible: true,
                    sortOrder: 1,
                },
            ],
        });

        const response = await app.inject({
            method: "DELETE",
            url: `/v1/admin/categories/${encodeURIComponent(canonicalCategoryId)}`,
            headers: {
                authorization: "Bearer admin-token",
                "idempotency-key": "delete-merged-category-references",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(docs.get("products/product_in_legacy_alias_category")).toMatchObject({
            categoryId: null,
        });
        expect(docs.get("products/product_in_canonical_category")).toMatchObject({
            categoryId: null,
        });
        expect(docs.get("appSettings/home")).toMatchObject({
            featuredCustomCategoryId: null,
            featuredLinkMode: "same_as_hero",
            homeSections: [
                expect.objectContaining({
                    id: "canonical-category-link",
                    linkMode: "all",
                    linkCategoryId: null,
                }),
            ],
        });
    });

    it("deleting a campaign removes server media and clears the hero reference", async () => {
        setStoredDoc("campaigns", "campaign_delete_me", {
            id: "campaign_delete_me",
            title: "Delete Campaign",
            subtitle: null,
            imageUrl: "https://firebasestorage.googleapis.com/v0/b/test-bucket/o/campaigns%2Fhero.jpg?alt=media&token=abc",
            videoUrl: "campaigns/hero.mp4",
            ctaText: null,
            linkType: "none",
            linkId: null,
            externalUrl: null,
            isActive: true,
            sortOrder: 0,
            createdAt: "2025-01-04T00:00:00.000Z",
            updatedAt: "2025-01-04T00:00:00.000Z",
        });
        setStoredDoc("appSettings", "home", {
            featuredHeader: "Трэнд",
            featuredProductIds: [],
            featuredLinkMode: "same_as_hero",
            featuredHeroCampaignId: "campaign_delete_me",
            featuredCustomCategoryId: null,
            showFeaturedSection: true,
            showNewArrivalsSection: true,
            showSaleSection: true,
            showRecentlyViewedSection: true,
            homeSections: [],
        });

        const response = await app.inject({
            method: "DELETE",
            url: "/v1/admin/campaigns/campaign_delete_me",
            headers: {
                authorization: "Bearer admin-token",
                "idempotency-key": "delete-campaign-media",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(docs.has("campaigns/campaign_delete_me")).toBe(false);
        expect(deletedStoragePaths).toEqual([
            "campaigns/hero.jpg",
            "campaigns/hero.mp4",
        ]);
        expect(docs.get("appSettings/home")).toMatchObject({
            featuredHeroCampaignId: null,
        });
    });

    it("keeps legacy active-flag products visible in public catalog routes", async () => {
        setStoredDoc("products", "product_flag_only", {
            id: "product_flag_only",
            name: "Flag Only Product",
            description: "Uses the old active flag only",
            price: 2500,
            salePrice: null,
            images: [],
            sizes: ["M"],
            stock: { M: 2 },
            categoryId: null,
            featured: true,
            isNewArrival: false,
            active: true,
            sortOrder: 0,
            updatedAt: "2025-01-04T00:00:00.000Z",
        });

        const listResponse = await app.inject({
            method: "GET",
            url: "/v1/catalog/products",
        });
        const homeResponse = await app.inject({
            method: "GET",
            url: "/v1/catalog/home",
        });

        expect(listResponse.statusCode).toBe(200);
        expect(listResponse.json().map((product: { id: string }) => product.id)).toContain("product_flag_only");
        expect(homeResponse.statusCode).toBe(200);
        expect(homeResponse.json().featuredProducts.map((product: { id: string }) => product.id)).toContain("product_flag_only");
    });

    it("rewrites legacy media proxy image URLs in catalog responses to direct Firebase URLs", async () => {
        setStoredDoc("products", "product_proxy_image", {
            id: "product_proxy_image",
            name: "Proxy Image Product",
            description: "Old product image URL should be rewritten",
            price: 2500,
            salePrice: null,
            images: [{
                url: "https://demo.cloudfunctions.net.invalid/api/v1/media?objectPath=products%2Fproxy-image.jpg",
                isVideo: false,
                sortOrder: 0,
            }],
            sizes: ["M"],
            stock: { M: 2 },
            categoryId: null,
            featured: false,
            isNewArrival: false,
            status: "active",
            sortOrder: 20,
            createdAt: "2025-01-04T00:00:00.000Z",
            updatedAt: "2025-01-04T00:00:00.000Z",
        });
        storageFileMetadata.set("products/proxy-image.jpg", {
            firebaseStorageDownloadTokens: "download-token-123",
        });
        storageFileMetadata.set("products/thumbs/proxy-image.jpg", {
            firebaseStorageDownloadTokens: "download-token-123",
        });

        const listResponse = await app.inject({
            method: "GET",
            url: "/v1/catalog/products",
        });
        const detailResponse = await app.inject({
            method: "GET",
            url: "/v1/catalog/products/product_proxy_image",
        });

        expect(listResponse.statusCode).toBe(200);
        expect(detailResponse.statusCode).toBe(200);
        const listProduct = listResponse.json().find((product: { id: string }) => product.id === "product_proxy_image");
        expect(listProduct.images[0].url).toBe(
            "https://firebasestorage.googleapis.com/v0/b/test-bucket/o/products%2Fproxy-image.jpg?alt=media&token=download-token-123",
        );
        expect(listProduct.images[0].thumbnailUrl).toBe(
            "https://firebasestorage.googleapis.com/v0/b/test-bucket/o/products%2Fthumbs%2Fproxy-image.jpg?alt=media&token=download-token-123",
        );
        expect(detailResponse.json().images[0].url).toBe(
            "https://firebasestorage.googleapis.com/v0/b/test-bucket/o/products%2Fproxy-image.jpg?alt=media&token=download-token-123",
        );
        expect(detailResponse.json().images[0].thumbnailUrl).toBe(
            "https://firebasestorage.googleapis.com/v0/b/test-bucket/o/products%2Fthumbs%2Fproxy-image.jpg?alt=media&token=download-token-123",
        );
    });

    it("adds lazy thumbnail proxy URLs for direct catalog image URLs without probing Storage", async () => {
        setStoredDoc("products", "product_direct_image", {
            id: "product_direct_image",
            name: "Direct Image Product",
            description: "Direct image URL should stay synchronous",
            price: 2500,
            salePrice: null,
            images: [{
                url: "https://firebasestorage.googleapis.com/v0/b/test-bucket/o/products%2Fdirect-image.jpg?alt=media&token=direct-token",
                thumbnailUrl: null,
                isVideo: false,
                sortOrder: 0,
            }],
            sizes: ["M"],
            stock: { M: 2 },
            categoryId: null,
            featured: false,
            isNewArrival: false,
            status: "active",
            sortOrder: 20,
            createdAt: "2025-01-04T00:00:00.000Z",
            updatedAt: "2025-01-04T00:00:00.000Z",
        });

        const response = await app.inject({
            method: "GET",
            url: "/v1/catalog/products",
        });

        expect(response.statusCode).toBe(200);
        const product = response.json().find((entry: { id: string }) => entry.id === "product_direct_image");
        expect(product.images[0]).toMatchObject({
            url: "https://firebasestorage.googleapis.com/v0/b/test-bucket/o/products%2Fdirect-image.jpg?alt=media&token=direct-token",
            thumbnailUrl: "http://localhost:80/v1/media/thumbnail?objectPath=products%2Fdirect-image.jpg",
        });
        const anotherHost = await app.inject({
            method: "GET",
            url: "/v1/catalog/products?limit=500",
            headers: { host: "shop.example.org" },
        });
        expect(anotherHost.body).toContain("http://shop.example.org/v1/media/thumbnail?");
        expect(anotherHost.body).not.toContain("http://localhost:80/");
        expect(storageMetadataReads).toBe(0);
    });

    it("redirects public thumbnail requests to the product thumbnail object", async () => {
        storageFileMetadata.set("products/direct-image.jpg", {
            firebaseStorageDownloadTokens: "source-token",
        });
        storageFileMetadata.set("products/thumbs/direct-image.jpg", {
            firebaseStorageDownloadTokens: "thumb-token",
        });

        const response = await app.inject({
            method: "GET",
            url: "/v1/media/thumbnail?objectPath=products%2Fdirect-image.jpg",
        });

        expect(response.statusCode).toBe(302);
        expect(response.headers.location).toBe(
            "https://firebasestorage.googleapis.com/v0/b/test-bucket/o/products%2Fthumbs%2Fdirect-image.jpg?alt=media&token=thumb-token",
        );
        expect(response.headers["cache-control"]).toBe("public, max-age=86400, s-maxage=86400");
    });

    it("decodes and resizes real image bytes through the public thumbnail route", async () => {
        const source = await sharp({ create: { width: 1000, height: 800, channels: 3, background: "#fff" } }).png().toBuffer();
        storageFileMetadata.set("products/real-image.png", { firebaseStorageDownloadTokens: "source-token" });
        storageFileContents.set("products/real-image.png", source);
        const response = await app.inject({ method: "GET", url: "/v1/media/thumbnail?objectPath=products%2Freal-image.png" });
        expect(response.statusCode).toBe(302);
        const output = [...storageFileContents.entries()].find(([path]) => path.startsWith("products/thumbs/"))?.[1];
        expect(output).toBeDefined();
        const metadata = await sharp(output!).metadata();
        expect(metadata.format).toBe("jpeg");
        expect(metadata.width).toBeLessThan(1000);
        expect(metadata.height).toBeLessThan(800);
    });

    it("does not persist a thumbnail when image decoding fails", async () => {
        storageFileMetadata.set("products/invalid-image.png", { firebaseStorageDownloadTokens: "source-token" });
        storageFileContents.set("products/invalid-image.png", Buffer.from("not an image"));
        const response = await app.inject({ method: "GET", url: "/v1/media/thumbnail?objectPath=products%2Finvalid-image.png" });
        expect(response.statusCode).toBe(500);
        expect([...storageFileContents.keys()].some((path) => path.startsWith("products/thumbs/"))).toBe(false);
    });

    it("sorts legacy admin products after timestamped products when limiting", async () => {
        const response = await app.inject({
            method: "GET",
            url: "/v1/admin/products?limit=2",
            headers: {
                authorization: "Bearer admin-token",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json().map((product: { id: string }) => product.id)).toEqual(["product_archived", "product_new"]);
        expect(queryReads.filter((read) => read.collection === "products")).toEqual([
            {
                collection: "products",
                filters: [],
                limit: 2,
                orderBy: {
                    field: "createdAt",
                    direction: "desc",
                },
            },
        ]);
    });

    it("uses one indexed query for all three active flags and dedupes results", async () => {
        setStoredDoc("products", "product_is_active_only", {
            id: "product_is_active_only",
            name: "IsActive Product",
            description: "Uses the oldest boolean alias",
            price: 1800,
            salePrice: null,
            images: [],
            sizes: ["S"],
            stock: { S: 1 },
            categoryId: null,
            featured: false,
            isNewArrival: false,
            isActive: true,
            sortOrder: 4,
            updatedAt: "2025-01-04T00:00:00.000Z",
        });

        const response = await app.inject({
            method: "GET",
            url: "/v1/catalog/products",
        });

        expect(response.statusCode).toBe(200);
        // Sorted by sortOrder: legacy (1), new (2), is_active_only (4)
        expect(response.json().map((product: { id: string }) => product.id)).toEqual([
            "product_legacy",
            "product_new",
            "product_is_active_only",
        ]);

        const productReads = queryReads.filter((read) => read.collection === "products");
        expect(productReads).toHaveLength(1);
        expect(productReads[0].filters).toEqual([{ type: "or", filters: [
            { type: "field", field: "status", value: "active" },
            { type: "field", field: "active", value: true },
            { type: "field", field: "isActive", value: true },
        ] }]);
        for (const read of productReads) {
            expect(read.orderBy).toEqual({ field: "sortOrder", direction: "asc" });
            expect(read.limit).toBe(500);
        }
    });

    it("skips malformed catalog products without triggering a full collection scan", async () => {
        const validProduct = docs.get(docKey("products", "product_new"))!;
        setStoredDoc("products", "product_invalid", {
            ...validProduct,
            images: [null],
        });

        const response = await app.inject({
            method: "GET",
            url: "/v1/catalog/products",
        });

        expect(response.statusCode).toBe(200);
        expect(response.json().map((product: { id: string }) => product.id)).toEqual([
            "product_legacy",
            "product_new",
        ]);
        const productReads = queryReads.filter((read) => read.collection === "products");
        expect(productReads).toHaveLength(1);
        expect(productReads.every((read) => read.filters.length > 0)).toBe(true);
    });

    it("keeps merged category aliases visible in category-filtered catalog routes", async () => {
        const canonicalCategoryId = "өсгийтэй-ардаа-задгай-сандал";
        const legacyCategoryId = "өсгийтэй-задгай-сандал";
        setStoredDoc("products", "product_legacy_sandal_category", {
            id: "product_legacy_sandal_category",
            name: "Legacy Category Sandal",
            description: "Stored with the old category id",
            price: 1800,
            salePrice: null,
            images: [],
            sizes: ["S"],
            stock: { S: 1 },
            categoryId: legacyCategoryId,
            featured: false,
            isNewArrival: false,
            status: "active",
            sortOrder: 0,
            createdAt: "2025-01-04T00:00:00.000Z",
            updatedAt: "2025-01-04T00:00:00.000Z",
        });
        setStoredDoc("products", "product_canonical_sandal_category", {
            id: "product_canonical_sandal_category",
            name: "Canonical Category Sandal",
            description: "Stored with the current category id",
            price: 1900,
            salePrice: null,
            images: [],
            sizes: ["M"],
            stock: { M: 1 },
            categoryId: canonicalCategoryId,
            featured: false,
            isNewArrival: false,
            status: "active",
            sortOrder: 1,
            createdAt: "2025-01-04T00:00:00.000Z",
            updatedAt: "2025-01-04T00:00:00.000Z",
        });
        setStoredDoc("appSettings", "home", {
            featuredHeader: "Трэнд",
            featuredProductIds: [],
            featuredLinkMode: "same_as_hero",
            featuredHeroCampaignId: null,
            featuredCustomCategoryId: null,
            showFeaturedSection: true,
            showNewArrivalsSection: true,
            showSaleSection: true,
            showRecentlyViewedSection: true,
            homeSections: [{
                id: "legacy-category-section",
                title: "Legacy Category Section",
                kind: "category",
                productIds: [],
                categoryId: legacyCategoryId,
                linkMode: "category",
                linkCategoryId: legacyCategoryId,
                layout: "horizontal",
                isVisible: true,
                sortOrder: 0,
            }],
        });

        const currentResponse = await app.inject({
            method: "GET",
            url: `/v1/catalog/products?categoryId=${encodeURIComponent(canonicalCategoryId)}&limit=20`,
        });
        const legacyResponse = await app.inject({
            method: "GET",
            url: `/v1/catalog/products?categoryId=${encodeURIComponent(legacyCategoryId)}&limit=20`,
        });
        expect(queryReads.filter((read) => read.collection === "products")).toHaveLength(6);
        const homeResponse = await app.inject({
            method: "GET",
            url: "/v1/catalog/home",
        });

        expect(currentResponse.statusCode).toBe(200);
        expect(legacyResponse.statusCode).toBe(200);
        expect(homeResponse.statusCode).toBe(200);
        for (const body of [currentResponse.json(), legacyResponse.json()]) {
            expect(body.map((product: { id: string }) => product.id)).toEqual([
                "product_legacy_sandal_category",
                "product_canonical_sandal_category",
            ]);
            expect(body.map((product: { categoryId: string }) => product.categoryId)).toEqual([
                canonicalCategoryId,
                canonicalCategoryId,
            ]);
        }
        const section = homeResponse.json().homeSections.find((entry: { id: string }) => entry.id === "legacy-category-section");
        expect(section.products.map((product: { id: string }) => product.id)).toEqual([
            "product_legacy_sandal_category",
            "product_canonical_sandal_category",
        ]);
    });

    it("honors public catalog limits after deduping and sorting products", async () => {
        setStoredDoc("products", "product_is_active_only", {
            id: "product_is_active_only",
            name: "IsActive Product",
            description: "Uses the oldest boolean alias",
            price: 1800,
            salePrice: null,
            images: [],
            sizes: ["S"],
            stock: { S: 1 },
            categoryId: null,
            featured: false,
            isNewArrival: false,
            isActive: true,
            sortOrder: 4,
            updatedAt: "2025-01-04T00:00:00.000Z",
        });

        const response = await app.inject({
            method: "GET",
            url: "/v1/catalog/products?limit=2",
        });

        expect(response.statusCode).toBe(200);
        expect(response.json().map((product: { id: string }) => product.id)).toEqual([
            "product_legacy",
            "product_new",
        ]);
    });

    it("expands old public catalog limits so distributed app builds see the full catalog", async () => {
        for (let index = 0; index < 90; index += 1) {
            setStoredDoc("products", `bulk_product_${index}`, {
                id: `bulk_product_${index}`,
                name: `Bulk Product ${index}`,
                description: "Default public catalog cap fixture",
                price: 1000 + index,
                salePrice: null,
                images: [],
                sizes: ["M"],
                stock: { M: 1 },
                categoryId: null,
                featured: false,
                isNewArrival: false,
                status: "active",
                sortOrder: 10 + index,
                createdAt: "2025-01-04T00:00:00.000Z",
                updatedAt: "2025-01-04T00:00:00.000Z",
            });
        }

        const response = await app.inject({
            method: "GET",
            url: "/v1/catalog/products?limit=80",
        });

        expect(response.statusCode).toBe(200);
        expect(response.json().length).toBeGreaterThan(80);
    });

    it("keeps catalog home compact while batch-loading pins and skipping invalid products", async () => {
        setStoredDoc("products", "product_pinned_home", {
            id: "product_pinned_home",
            name: "Pinned Home Product",
            description: "Editorial product outside the default catalog window",
            price: 3500,
            salePrice: null,
            images: [],
            sizes: ["M"],
            stock: { M: 1 },
            categoryId: null,
            featured: false,
            isNewArrival: false,
            status: "active",
            sortOrder: 999,
            createdAt: "2025-01-04T00:00:00.000Z",
            updatedAt: "2025-01-04T00:00:00.000Z",
        });
        const pinnedProduct = docs.get(docKey("products", "product_pinned_home"))!;
        setStoredDoc("products", "product_pinned_invalid", { ...pinnedProduct, images: [null] });
        setStoredDoc("products", "product_pinned_archived", { ...pinnedProduct, status: "archived" });
        setStoredDoc("products", "product_pinned_second", { ...pinnedProduct, name: "Second Pin" });
        for (let index = 0; index < 90; index += 1) {
            setStoredDoc("products", `home_window_product_${index}`, {
                id: `home_window_product_${index}`,
                name: `Home Window Product ${index}`,
                description: "Default home window fixture",
                price: 1000 + index,
                salePrice: null,
                images: [],
                sizes: ["M"],
                stock: { M: 1 },
                categoryId: null,
                featured: false,
                isNewArrival: false,
                status: "active",
                sortOrder: 10 + index,
                createdAt: "2025-01-04T00:00:00.000Z",
                updatedAt: "2025-01-04T00:00:00.000Z",
            });
        }
        setStoredDoc("appSettings", "home", {
            featuredHeader: "Трэнд",
            featuredProductIds: [
                "product_pinned_invalid",
                "product_pinned_missing",
                "product_pinned_archived",
                "product_pinned_home",
                "product_pinned_second",
            ],
            featuredLinkMode: "custom_products",
            featuredHeroCampaignId: null,
            featuredCustomCategoryId: null,
            showFeaturedSection: true,
            showNewArrivalsSection: true,
            showSaleSection: true,
            showRecentlyViewedSection: true,
            homeSections: [],
        });

        const response = await app.inject({
            method: "GET",
            url: "/v1/catalog/home",
        });

        expect(response.statusCode).toBe(200);
        const featuredProductIds = response.json().featuredProducts.map((product: { id: string }) => product.id);
        expect(featuredProductIds[0]).toBe("product_pinned_home");
        expect(featuredProductIds[1]).toBe("product_pinned_second");
        expect(featuredProductIds).not.toContain("product_pinned_invalid");
        expect(featuredProductIds).not.toContain("product_pinned_archived");
        expect(featuredProductIds).not.toContain("product_pinned_missing");
        expect(featuredProductIds).toHaveLength(48);
        expect(featuredProductIds).toContain("home_window_product_0");
        expect(featuredProductIds).not.toContain("home_window_product_89");
        const productQueryLimits = queryReads
            .filter((read) => read.collection === "products" && read.limit != null)
            .map((read) => read.limit ?? 0);
        expect(productQueryLimits.length).toBeGreaterThan(0);
        expect(Math.max(...productQueryLimits)).toBe(48);
        expect(batchDocumentReads).toEqual([[
            "products/product_pinned_invalid",
            "products/product_pinned_missing",
            "products/product_pinned_archived",
            "products/product_pinned_home",
            "products/product_pinned_second",
        ]]);
    });

    it("keeps default catalog home recommendations distinct from new arrivals", async () => {
        const response = await app.inject({
            method: "GET",
            url: "/v1/catalog/home",
        });

        expect(response.statusCode).toBe(200);
        const body = response.json();
        const featuredIds = new Set(body.featuredProducts.map((product: { id: string }) => product.id));
        const newArrivalIds = new Set(body.newArrivals.map((product: { id: string }) => product.id));
        const saleIds = new Set(body.saleProducts.map((product: { id: string }) => product.id));
        const recommendedSection = body.homeSections.find((section: { id: string }) => section.id === "recommended");
        const recommendedIds = recommendedSection.products.map((product: { id: string }) => product.id);

        expect(recommendedIds).toContain("product_legacy");
        expect(recommendedIds).not.toContain("product_new");
        expect(Array.from(newArrivalIds).filter((id) => featuredIds.has(id))).toEqual([]);
        expect(Array.from(saleIds).filter((id) => featuredIds.has(id) || newArrivalIds.has(id))).toEqual([]);
        expect(recommendedIds.filter((id: string) => newArrivalIds.has(id))).toEqual([]);
    });

    it("filters out archived products from public catalog responses even if legacy active flags remain true", async () => {
        setStoredDoc("products", "product_archived_stale_flag", {
            id: "product_archived_stale_flag",
            name: "Archived With Stale Flag",
            description: "Should stay hidden from public catalog",
            price: 2200,
            salePrice: null,
            images: [],
            sizes: ["M"],
            stock: { M: 1 },
            categoryId: null,
            featured: true,
            isNewArrival: true,
            status: "archived",
            active: true,
            isActive: true,
            sortOrder: 0,
            createdAt: "2025-01-05T00:00:00.000Z",
            updatedAt: "2025-01-05T00:00:00.000Z",
        });

        const listResponse = await app.inject({
            method: "GET",
            url: "/v1/catalog/products",
        });
        const homeResponse = await app.inject({
            method: "GET",
            url: "/v1/catalog/home",
        });

        expect(listResponse.statusCode).toBe(200);
        expect(listResponse.json().map((product: { id: string }) => product.id)).not.toContain("product_archived_stale_flag");
        expect(homeResponse.statusCode).toBe(200);
        expect(homeResponse.json().featuredProducts.map((product: { id: string }) => product.id)).not.toContain("product_archived_stale_flag");
        expect(homeResponse.json().newArrivals.map((product: { id: string }) => product.id)).not.toContain("product_archived_stale_flag");
    });

    it("counts legacy boolean-only products correctly on the admin dashboard", async () => {
        setStoredDoc("products", "product_legacy_draft", {
            id: "product_legacy_draft",
            name: "Legacy Draft Product",
            description: "Missing status and inactive flags",
            price: 1200,
            salePrice: null,
            images: [],
            sizes: ["M"],
            stock: { M: 4 },
            categoryId: null,
            featured: false,
            isNewArrival: false,
            sortOrder: 4,
            updatedAt: "2025-01-05T00:00:00.000Z",
        });

        const response = await app.inject({
            method: "GET",
            url: "/v1/admin/dashboard",
            headers: {
                authorization: "Bearer admin-token",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toMatchObject({
            activeProducts: 2,
            draftProducts: 1,
            archivedProducts: 1,
        });
    });

    it("computes product insights from recent paid orders, stock, and reviews", async () => {
        const recentIso = new Date().toISOString();
        setStoredDoc("orders", "order_recent_paid", {
            id: "order_recent_paid",
            userId: "user_1",
            phone: "+97699112236",
            items: [
                {
                    productId: "product_legacy",
                    productName: "Legacy Product",
                    productImageUrl: "https://cdn.example.com/legacy.jpg",
                    size: "M",
                    unitPrice: 1000,
                    quantity: 2,
                },
                {
                    productId: "product_new",
                    productName: "New Product",
                    size: "L",
                    unitPrice: 2000,
                    quantity: 1,
                },
            ],
            subtotal: 4000,
            // The delivery fee is a pass-through cost: revenue metrics must
            // report 4000, not 4500.
            deliveryFee: 500,
            total: 4500,
            status: "confirmed",
            paymentMethod: "qpay",
            paymentStatus: "paid",
            createdAt: recentIso,
            updatedAt: recentIso,
        });
        setStoredDoc("orders", "order_recent_cancelled_paid", {
            id: "order_recent_cancelled_paid",
            userId: "user_4",
            phone: "+97699112239",
            items: [
                {
                    productId: "product_legacy",
                    productName: "Legacy Product",
                    size: "M",
                    unitPrice: 1000,
                    quantity: 10,
                },
            ],
            subtotal: 10000,
            deliveryFee: 0,
            total: 10000,
            status: "cancelled",
            paymentMethod: "qpay",
            paymentStatus: "paid",
            createdAt: recentIso,
            updatedAt: recentIso,
        });
        setStoredDoc("orders", "order_recent_unpaid", {
            id: "order_recent_unpaid",
            userId: "user_2",
            phone: "+97699112237",
            items: [
                {
                    productId: "product_legacy",
                    productName: "Legacy Product",
                    size: "M",
                    unitPrice: 1000,
                    quantity: 5,
                },
            ],
            subtotal: 5000,
            deliveryFee: 0,
            total: 5000,
            status: "pending",
            paymentMethod: "qpay",
            paymentStatus: "pending",
            createdAt: recentIso,
            updatedAt: recentIso,
        });
        const previousWeekIso = new Date(Date.now() - 10 * 24 * 60 * 60 * 1000).toISOString();
        setStoredDoc("orders", "order_previous_week_paid", {
            id: "order_previous_week_paid",
            userId: "user_3",
            phone: "+97699112238",
            items: [],
            subtotal: 3000,
            deliveryFee: 0,
            total: 3000,
            status: "delivered",
            paymentMethod: "qpay",
            paymentStatus: "paid",
            createdAt: previousWeekIso,
            updatedAt: previousWeekIso,
        });
        setStoredDoc("products", "product_out", {
            id: "product_out",
            name: "Sold Out Product",
            description: "All sizes gone",
            price: 5000,
            salePrice: null,
            images: [{ url: "https://cdn.example.com/out.jpg", sortOrder: 0 }],
            sizes: ["S", "M"],
            stock: { S: 0, M: 0 },
            categoryId: null,
            featured: false,
            isNewArrival: false,
            status: "active",
            sortOrder: 5,
            createdAt: "2025-01-04T00:00:00.000Z",
            updatedAt: "2025-01-04T00:00:00.000Z",
        });
        setStoredDoc("reviews", "review_best_1", {
            productId: "product_legacy",
            userId: "user_1",
            userName: "First User",
            rating: 5,
            status: "approved",
            createdAt: "2025-01-05T00:00:00.000Z",
        });
        setStoredDoc("reviews", "review_best_2", {
            productId: "product_legacy",
            userId: "user_2",
            userName: "Second User",
            rating: 4,
            status: "approved",
            createdAt: "2025-01-05T00:00:00.000Z",
        });
        setStoredDoc("reviews", "review_worst", {
            productId: "product_out",
            userId: "user_3",
            userName: "Third User",
            rating: 2,
            status: "approved",
            createdAt: "2025-01-05T00:00:00.000Z",
        });
        setStoredDoc("reviews", "review_pending_ignored", {
            productId: "product_new",
            userId: "user_1",
            userName: "First User",
            rating: 1,
            status: "pending",
            createdAt: "2025-01-05T00:00:00.000Z",
        });
        setStoredDoc("reviews", "review_deleted_product_ignored", {
            productId: "product_ghost",
            userId: "user_4",
            userName: "Fourth User",
            rating: 5,
            status: "approved",
            createdAt: "2025-01-05T00:00:00.000Z",
        });

        const response = await app.inject({
            method: "GET",
            url: "/v1/admin/dashboard",
            headers: {
                authorization: "Bearer admin-token",
            },
        });

        expect(response.statusCode).toBe(200);
        const insights = response.json().productInsights;
        expect(insights).toMatchObject({
            windowDays: 30,
            // order_recent_paid plus the itemless order_previous_week_paid;
            // the cancelled-but-paid order must not count.
            paidOrders: 2,
            unitsSold: 3,
            revenue: 4000,
        });
        expect(insights.topProducts).toEqual([
            {
                productId: "product_legacy",
                name: "Legacy Product",
                imageUrl: "https://cdn.example.com/legacy.jpg",
                quantitySold: 2,
                revenue: 2000,
            },
            {
                productId: "product_new",
                name: "New Product",
                imageUrl: null,
                quantitySold: 1,
                revenue: 2000,
            },
        ]);
        expect(insights.outOfStock).toEqual([
            {
                productId: "product_out",
                name: "Sold Out Product",
                imageUrl: "https://cdn.example.com/out.jpg",
                totalStock: 0,
                outOfStockSizes: ["S", "M"],
            },
        ]);
        // product_new has 3 left, product_legacy has 5 left — both at or
        // below the low-stock threshold.
        expect(insights.lowStock.map((entry: { productId: string }) => entry.productId))
            .toEqual(["product_new", "product_legacy"]);
        expect(insights.staleProductCount).toBe(1);
        expect(insights.staleProducts).toEqual([
            { productId: "product_out", name: "Sold Out Product" },
        ]);
        // Only products rated >= 4 qualify; product_out (2.0) must not pad
        // out bestRated, and the ghost-product 5-star review is skipped.
        expect(insights.bestRated).toHaveLength(1);
        expect(insights.bestRated[0]).toMatchObject({
            productId: "product_legacy",
            averageRating: 4.5,
            reviewCount: 2,
        });
        expect(insights.worstRated).toEqual([
            {
                productId: "product_out",
                name: "Sold Out Product",
                averageRating: 2,
                reviewCount: 1,
            },
        ]);

        const market = response.json().marketInsights;
        expect(market).toMatchObject({
            storeTrend: {
                windowDays: 7,
                currentRevenue: 4000,
                currentOrders: 1,
                currentAverageOrderValue: 4000,
                previousRevenue: 3000,
                previousOrders: 1,
                previousAverageOrderValue: 3000,
            },
            ratesSource: "Хаан банк",
            macroSource: "ОУВС (IMF)",
        });
        expect(market.exchangeRates.map((rate: { currency: string }) => rate.currency))
            .toEqual(["USD", "CNY"]);
        expect(market.macro[0]).toMatchObject({
            code: "inflation",
            year: 2026,
            value: 7.4,
            previousValue: 8.6,
        });
    });

    it("counts coupon orders at the amount paid, spread over the lines", async () => {
        const recentIso = new Date().toISOString();
        setStoredDoc("orders", "order_with_coupon", {
            id: "order_with_coupon",
            userId: "user_1",
            phone: "+97699112236",
            items: [
                { productId: "product_a", productName: "A", size: "M", unitPrice: 40000, quantity: 1 },
                { productId: "product_b", productName: "B", size: "M", unitPrice: 20000, quantity: 1 },
            ],
            subtotal: 60000,
            discount: 5000,
            deliveryFee: 0,
            total: 55000,
            status: "confirmed",
            paymentMethod: "qpay",
            paymentStatus: "paid",
            createdAt: recentIso,
            updatedAt: recentIso,
        });

        const response = await app.inject({
            method: "GET",
            url: "/v1/admin/dashboard",
            headers: { authorization: "Bearer admin-token" },
        });

        expect(response.statusCode).toBe(200);
        const { productInsights, marketInsights } = response.json();
        expect(productInsights.revenue).toBe(55000);
        expect(marketInsights.storeTrend.currentRevenue).toBe(55000);
        // 5,000 split 2:1 by line value: 3,333 and the 1,667 remainder.
        expect(productInsights.topProducts.map(({ productId, revenue }: { productId: string; revenue: number }) => ({ productId, revenue })))
            .toEqual([{ productId: "product_a", revenue: 36667 }, { productId: "product_b", revenue: 18333 }]);
    });

    it("short-caches admin dashboard refreshes instead of rescanning every collection", async () => {
        const firstResponse = await app.inject({
            method: "GET",
            url: "/v1/admin/dashboard",
            headers: {
                authorization: "Bearer admin-token",
            },
        });
        expect(firstResponse.statusCode).toBe(200);

        queryReads.length = 0;
        const secondResponse = await app.inject({
            method: "GET",
            url: "/v1/admin/dashboard",
            headers: {
                authorization: "Bearer admin-token",
            },
        });

        expect(secondResponse.statusCode).toBe(200);
        expect(secondResponse.json()).toEqual(firstResponse.json());
        expect(queryReads.filter((read) => [
            "products",
            "orders",
            "payments",
            "deliveryJobs",
            "reviews",
            "feedback",
        ].includes(read.collection))).toEqual([]);
    });

    it("hides archived products from public product detail routes", async () => {
        const archivedResponse = await app.inject({
            method: "GET",
            url: "/v1/catalog/products/product_archived",
        });
        const activeResponse = await app.inject({
            method: "GET",
            url: "/v1/catalog/products/product_new",
        });

        expect(archivedResponse.statusCode).toBe(404);
        expect(activeResponse.statusCode).toBe(200);
        expect(activeResponse.json()).toMatchObject({
            id: "product_new",
            status: "active",
        });
    });

    it("rejects customer access to admin list routes", async () => {
        const response = await app.inject({
            method: "GET",
            url: "/v1/admin/orders",
            headers: {
                authorization: "Bearer customer-token",
            },
        });

        expect(response.statusCode).toBe(403);
    });

    it("keeps feedback summary counts global when a type filter is active", async () => {
        const response = await app.inject({
            method: "GET",
            url: "/v1/admin/feedback?type=bug&limit=10",
            headers: {
                authorization: "Bearer admin-token",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toMatchObject({
            items: [
                {
                    id: "feedback_1",
                    type: "bug",
                },
            ],
            summary: {
                total: 3,
                bugs: 1,
                featureRequests: 1,
                general: 0,
                npsResponses: 1,
                npsScore: 100,
            },
        });
    });

    it("rejects staff access to feedback operations", async () => {
        const response = await app.inject({
            method: "GET",
            url: "/v1/admin/feedback?type=bug&limit=10",
            headers: {
                authorization: "Bearer staff-token",
            },
        });

        expect(response.statusCode).toBe(403);
    });

    it("does not create ghost reviews when moderating a missing review", async () => {
        const response = await app.inject({
            method: "PATCH",
            url: "/v1/admin/reviews/review_missing",
            headers: {
                authorization: "Bearer admin-token",
                "content-type": "application/json",
                "x-idempotency-key": "missing-review-moderation",
            },
            payload: {
                status: "approved",
            },
        });

        expect(response.statusCode).toBe(404);
        expect(response.json()).toMatchObject({
            code: "not_found",
        });
        expect(docs.has("reviews/review_missing")).toBe(false);
        expect(listCollectionDocs("auditLogs").filter((log) => log.data.action === "review_moderated")).toHaveLength(0);
    });

    it("rejects admin notifications with single audience and no userId", async () => {
        const response = await app.inject({
            method: "POST",
            url: "/v1/admin/notifications/send",
            headers: {
                authorization: "Bearer admin-token",
                "x-idempotency-key": "notif-missing-user",
            },
            payload: {
                audience: "single",
                type: "system",
                title: "Title",
                body: "Body",
                payload: {
                    type: "system",
                    notification_type: "system",
                },
            },
        });

        expect(response.statusCode).toBe(400);
        expect(response.json()).toMatchObject({
            code: "FST_ERR_VALIDATION",
        });
    });

    it("returns a stable error code when broadcast notifications have no recipients", async () => {
        for (const key of Array.from(docs.keys())) {
            if (key.startsWith("users/")) {
                docs.delete(key);
            }
        }

        const response = await app.inject({
            method: "POST",
            url: "/v1/admin/notifications/send",
            headers: {
                authorization: "Bearer admin-token",
                "idempotency-key": "notify-empty-audience",
            },
            payload: {
                audience: "all",
                type: "promotion",
                title: "Broadcast",
                body: "No one should receive this",
                payload: {
                    type: "promotion",
                    notification_type: "promotion",
                },
            },
        });

        expect(response.statusCode).toBe(400);
        expect(response.json()).toMatchObject({
            code: "no_notification_recipients",
            error: "No notification recipients found",
        });
    });

    it("broadcasts admin notifications to all users when audience is all", async () => {
        const { messaging } = await import("../src/firebase");
        const sendEachForMulticast = vi.mocked(messaging.sendEachForMulticast);
        sendEachForMulticast.mockClear();
        sendEachForMulticast.mockImplementation(async (request: { tokens?: string[] }) => ({
            successCount: request.tokens?.length ?? 0,
            failureCount: 0,
            responses: (request.tokens ?? []).map(() => ({ success: true })),
        }));

        setStoredDoc("deviceInstallations", "device_user_1", {
            id: "device_user_1",
            userId: "user_1",
            token: "token-user-1",
            isActive: true,
            updatedAt: "2025-01-01T00:00:00.000Z",
            createdAt: "2025-01-01T00:00:00.000Z",
        });
        setStoredDoc("deviceInstallations", "device_user_2", {
            id: "device_user_2",
            userId: "user_2",
            token: "token-user-2",
            isActive: true,
            updatedAt: "2025-01-01T00:00:00.000Z",
            createdAt: "2025-01-01T00:00:00.000Z",
        });
        setStoredDoc("deviceInstallations", "device_user_3", {
            id: "device_user_3",
            userId: "user_3",
            token: "token-user-3",
            isActive: true,
            updatedAt: "2025-01-01T00:00:00.000Z",
            createdAt: "2025-01-01T00:00:00.000Z",
        });
        setStoredDoc("notificationPreferences", "user_2", {
            userId: "user_2",
            orderUpdates: true,
            promotions: false,
            newArrivals: true,
            updatedAt: "2025-01-01T00:00:00.000Z",
        });

        const response = await app.inject({
            method: "POST",
            url: "/v1/admin/notifications/send",
            headers: {
                authorization: "Bearer admin-token",
                "x-idempotency-key": "notif-all-users",
            },
            payload: {
                audience: "all",
                type: "promotion",
                title: "Broadcast",
                body: "Hello everyone",
                payload: {
                    type: "promotion",
                    notification_type: "promotion",
                },
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toMatchObject({
            recipientCount: 3,
            successCount: 2,
            failureCount: 0,
            skippedByPreference: true,
            skippedByPreferenceCount: 1,
            notification: {
                type: "promotion",
                title: "Broadcast",
            },
        });
        expect(sendEachForMulticast).toHaveBeenCalledTimes(2);
        expect(listCollectionDocs("notifications")).toHaveLength(3);
    });

    it("treats x-idempotency-key as an alias for admin idempotency", async () => {
        const { messaging } = await import("../src/firebase");
        const sendEachForMulticast = vi.mocked(messaging.sendEachForMulticast);
        sendEachForMulticast.mockClear();
        sendEachForMulticast.mockImplementation(async (request: { tokens?: string[] }) => ({
            successCount: request.tokens?.length ?? 0,
            failureCount: 0,
            responses: (request.tokens ?? []).map(() => ({ success: true })),
        }));

        setStoredDoc("deviceInstallations", "device_user_1", {
            id: "device_user_1",
            userId: "user_1",
            token: "token-user-1",
            isActive: true,
            updatedAt: "2025-01-01T00:00:00.000Z",
            createdAt: "2025-01-01T00:00:00.000Z",
        });
        const payload = {
            audience: "single",
            userId: "user_1",
            type: "system",
            title: "Retry-safe",
            body: "Only one copy",
            payload: {
                type: "system",
                notification_type: "system",
            },
        };

        const firstResponse = await app.inject({
            method: "POST",
            url: "/v1/admin/notifications/send",
            headers: {
                authorization: "Bearer admin-token",
                "x-idempotency-key": "notif-alias-key",
            },
            payload,
        });
        const secondResponse = await app.inject({
            method: "POST",
            url: "/v1/admin/notifications/send",
            headers: {
                authorization: "Bearer admin-token",
                "x-idempotency-key": "notif-alias-key",
            },
            payload,
        });

        expect(firstResponse.statusCode).toBe(200);
        expect(secondResponse.statusCode).toBe(200);
        expect(secondResponse.json()).toEqual(firstResponse.json());
        expect(sendEachForMulticast).toHaveBeenCalledTimes(1);
        expect(listCollectionDocs("notifications")).toHaveLength(1);
    });

    it("rejects staff notification sends", async () => {
        const response = await app.inject({
            method: "POST",
            url: "/v1/admin/notifications/send",
            headers: {
                authorization: "Bearer staff-token",
                "x-idempotency-key": "staff-notification-send",
            },
            payload: {
                audience: "single",
                userId: "user_1",
                type: "system",
                title: "Title",
                body: "Body",
                payload: {
                    type: "system",
                    notification_type: "system",
                },
            },
        });

        expect(response.statusCode).toBe(403);
    });
});
