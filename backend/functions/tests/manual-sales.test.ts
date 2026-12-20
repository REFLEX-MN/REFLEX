import { afterAll, beforeAll, beforeEach, describe, expect, it, vi } from "vitest";
import type { FastifyInstance } from "fastify";
import { FieldValue } from "firebase-admin/firestore";

// Manual sales (shop, Instagram, other sites) end to end through the routes.
// Firestore is the same in-memory fake with optimistic transactions as
// coupons.test.ts.

type StoredDoc = Record<string, unknown>;
type StoredEntry = { data: StoredDoc; version: number };

const docs = new Map<string, StoredEntry>();
const verifiedTokens = new Map<string, { uid: string; role?: string; phone_number?: string }>();
let timestampCounter = 0;
// Runs once, inside a transaction read of `path` after `skip` earlier such
// reads (to change a doc between two steps of a flow).
let onTransactionRead: { path: string; skip?: number; run: () => void } | null = null;
// Makes the next audit-log writes throw, to fail a request after its sale committed.
let failAuditWrites = 0;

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
            if (collection === "auditLogs" && failAuditWrites > 0) {
                failAuditWrites -= 1;
                throw new Error("audit write failed");
            }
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

vi.mock("../src/firebase", () => ({
    auth: {
        verifyIdToken: vi.fn(async (token: string) => {
            const decoded = verifiedTokens.get(token);
            if (!decoded) throw Object.assign(new Error("invalid token"), { code: "auth/invalid-id-token" });
            return decoded;
        }),
        // Used by the role route.
        getUser: vi.fn(async () => ({ customClaims: {}, phoneNumber: null })),
        setCustomUserClaims: vi.fn(async () => undefined),
        revokeRefreshTokens: vi.fn(async () => undefined),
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
    upsertAlgoliaProduct: vi.fn(async () => undefined),
    deleteAlgoliaProduct: vi.fn(async () => undefined),
}));

vi.mock("firebase-functions/logger", async (importOriginal) => ({
    ...(await importOriginal<typeof import("firebase-functions/logger")>()),
    error: vi.fn(),
}));


function seedProduct(id: string, overrides: StoredDoc = {}) {
    setDoc("products", id, {
        name: `Product ${id}`,
        price: 89000,
        images: [{ url: "https://cdn.test/p.jpg" }],
        colors: ["Хар", "Бор"],
        sizes: ["S", "M"],
        stock: { S: 3, M: 1 },
        soldCount: 5,
        status: "active",
        createdAt: "2026-01-01T00:00:00.000Z",
        updatedAt: "2026-01-01T00:00:00.000Z",
        ...overrides,
    });
}

describe("manual sales", () => {
    let app: FastifyInstance;
    let keyCounter = 0;

    const as = (token: string) => ({ authorization: `Bearer ${token}`, "idempotency-key": `key_${++keyCounter}` });
    const saleBody = {
        items: [{ productId: "p1", size: "S", color: "Хар", quantity: 2, unitPrice: 80000 }],
        channel: "store",
        paymentMethod: "cash",
    };
    const recordSale = (token: string, payload: StoredDoc = saleBody) => app.inject({
        method: "POST",
        url: "/v1/admin/manual-sales",
        headers: as(token),
        payload,
    });
    const voidSale = (token: string, saleId: string) => app.inject({
        method: "POST",
        url: `/v1/admin/manual-sales/${saleId}/void`,
        headers: as(token),
    });

    beforeAll(async () => {
        const { buildApp } = await import("../src/app");
        app = await buildApp({ skipBootstrapping: true });
        await app.ready();
    });

    beforeEach(async () => {
        docs.clear();
        verifiedTokens.clear();
        onTransactionRead = null;
        failAuditWrites = 0;
        const { invalidateCatalogCache } = await import("../src/routes");
        invalidateCatalogCache();
        const { resetRateLimits } = await import("../src/lib/rate-limit");
        resetRateLimits();
        verifiedTokens.set("admin-token", { uid: "admin_user", role: "admin" });
        verifiedTokens.set("staff-token", { uid: "staff_user", role: "staff" });
        verifiedTokens.set("customer-token", { uid: "customer_one", role: "customer", phone_number: "+97699112233" });
        setDoc("users", "admin_user", { role: "admin", fullName: "Админ", createdAt: "2026-01-01T00:00:00.000Z" });
        setDoc("users", "staff_user", { role: "staff", fullName: "Номин", createdAt: "2026-01-01T00:00:00.000Z" });
        seedProduct("p1");
    });

    afterAll(async () => {
        await app.close();
    });

    it("lets a worker record sales only after an admin allows it", async () => {
        expect((await recordSale("customer-token")).statusCode).toBe(403);
        expect((await recordSale("staff-token")).statusCode).toBe(403);

        const session = await app.inject({ method: "GET", url: "/v1/admin/session", headers: as("staff-token") });
        expect(session.json()).toMatchObject({ canRecordSales: false });

        const allow = await app.inject({
            method: "PATCH",
            url: "/v1/admin/users/staff_user/sales-access",
            headers: as("admin-token"),
            payload: { canRecordSales: true },
        });
        expect(allow.statusCode).toBe(200);
        const users = await app.inject({ method: "GET", url: "/v1/admin/users", headers: as("admin-token") });
        expect(users.json()).toEqual(expect.arrayContaining([expect.objectContaining({ id: "staff_user", canRecordSales: true })]));

        const created = await recordSale("staff-token");
        expect(created.statusCode).toBe(200);
        expect(created.json()).toMatchObject({
            items: [{ productId: "p1", productName: "Product p1", productImageUrl: "https://cdn.test/p.jpg", size: "S", color: "Хар", quantity: 2, unitPrice: 80000 }],
            channel: "store",
            paymentMethod: "cash",
            total: 160000,
            soldByUid: "staff_user",
            soldByName: "Номин",
            voidedAt: null,
        });
        expect(getDoc("products", "p1")).toMatchObject({ stock: { S: 1, M: 1 }, soldCount: 7 });

        // Demoting the worker drops the switch, so a later promotion starts without it.
        const demoted = await app.inject({ method: "PATCH", url: "/v1/admin/users/staff_user/role", headers: as("admin-token"), payload: { role: "customer" } });
        expect(demoted.statusCode).toBe(200);
        expect(getDoc("users", "staff_user")).toMatchObject({ canRecordSales: false });
    });

    it("records a sale once when a retry follows a failure after the stock was taken", async () => {
        const headers = as("admin-token");
        failAuditWrites = 1;
        const failed = await app.inject({ method: "POST", url: "/v1/admin/manual-sales", headers, payload: saleBody });
        expect(failed.statusCode).toBe(500);
        expect(getDoc("products", "p1")).toMatchObject({ stock: { S: 1 } });

        const retried = await app.inject({ method: "POST", url: "/v1/admin/manual-sales", headers, payload: saleBody });
        expect(retried.statusCode).toBe(200);
        expect(listDocs("manualSales")).toHaveLength(1);
        expect(retried.json().id).toBe(listDocs("manualSales")[0].id);
        expect(getDoc("products", "p1")).toMatchObject({ stock: { S: 1, M: 1 }, soldCount: 7 });
    });

    it("rejects a blank size before touching stock", async () => {
        const response = await recordSale("admin-token", { ...saleBody, items: [{ ...saleBody.items[0], size: "   " }] });
        expect(response.statusCode).toBe(400);
        expect(listDocs("manualSales")).toHaveLength(0);
        expect(getDoc("products", "p1")).toMatchObject({ soldCount: 5 });
    });

    it("refuses a sale bigger than the stock and changes nothing", async () => {
        const response = await recordSale("admin-token", { ...saleBody, items: [{ productId: "p1", size: "M", quantity: 2, unitPrice: 89000 }] });
        expect(response.statusCode).toBe(409);
        expect(response.json()).toMatchObject({ code: "product_out_of_stock" });
        expect(getDoc("products", "p1")).toMatchObject({ stock: { S: 3, M: 1 }, soldCount: 5 });
        expect(listDocs("manualSales")).toHaveLength(0);
    });

    it("asks for the site name on an \"other\" sale and checks the color", async () => {
        const noName = await recordSale("admin-token", { ...saleBody, channel: "other" });
        expect(noName.json()).toMatchObject({ code: "manual_sale_channel_name_required" });
        const badColor = await recordSale("admin-token", { ...saleBody, items: [{ ...saleBody.items[0], color: "Ногоон" }] });
        expect(badColor.json()).toMatchObject({ code: "manual_sale_unknown_color" });

        const named = await recordSale("admin-token", { ...saleBody, channel: "other", channelName: "Zary.mn" });
        expect(named.json()).toMatchObject({ channel: "other", channelName: "Zary.mn", soldByName: "Админ" });
    });

    it("lets only admins undo a sale, which puts the stock back once", async () => {
        const sale = (await recordSale("admin-token")).json();
        expect(getDoc("products", "p1")).toMatchObject({ stock: { S: 1 }, soldCount: 7 });

        setDoc("users", "staff_user", { canRecordSales: true }, { merge: true });
        expect((await voidSale("staff-token", sale.id)).statusCode).toBe(403);

        const voided = await voidSale("admin-token", sale.id);
        expect(voided.statusCode).toBe(200);
        expect(voided.json()).toMatchObject({ id: sale.id, voidedByUid: "admin_user" });
        expect(voided.json().voidedAt).toEqual(expect.any(String));
        expect(getDoc("products", "p1")).toMatchObject({ stock: { S: 3, M: 1 }, soldCount: 5 });

        const again = await voidSale("admin-token", sale.id);
        expect(again.json()).toMatchObject({ code: "manual_sale_already_voided" });
        expect(getDoc("products", "p1")).toMatchObject({ stock: { S: 3, M: 1 } });

        const list = await app.inject({ method: "GET", url: "/v1/admin/manual-sales", headers: as("staff-token") });
        expect(list.json()).toEqual([expect.objectContaining({ id: sale.id, voidedByUid: "admin_user" })]);
    });
});
