import { afterAll, beforeAll, beforeEach, describe, expect, it, vi } from "vitest";
import type { FastifyInstance } from "fastify";

type StoredDoc = Record<string, unknown>;

const docs = new Map<string, StoredDoc>();
const verifiedTokens = new Map<string, {
    uid: string;
    role?: string;
    phone_number?: string;
    email?: string;
}>();
const customClaims = new Map<string, Record<string, unknown>>();

const TIMESTAMP = "2025-01-01T00:00:00.000Z";

function clone<T>(value: T): T {
    return JSON.parse(JSON.stringify(value)) as T;
}

function docKey(collection: string, id: string) {
    return `${collection}/${id}`;
}

function normalizeWrite(data: StoredDoc) {
    return Object.entries(data).reduce<StoredDoc>((acc, [key, value]) => {
        if ((key === "createdAt" || key === "updatedAt") && typeof value === "object" && value != null) {
            acc[key] = TIMESTAMP;
            return acc;
        }
        acc[key] = value;
        return acc;
    }, {});
}

vi.mock("../src/firebase", () => ({
    auth: {
        verifyIdToken: vi.fn(async (token: string) => {
            const decoded = verifiedTokens.get(token);
            if (!decoded) {
                // Real firebase-admin rejections carry an auth/* code; auth.ts
                // maps code-less (transient) failures to 503 instead of 401.
                const error = new Error("invalid token") as Error & { code: string };
                error.code = "auth/invalid-id-token";
                throw error;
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
            const ops: Array<() => void> = [];
            return {
                set(ref: { __collection: string; __id: string }, payload: StoredDoc, options?: { merge?: boolean }) {
                    ops.push(() => {
                        const key = docKey(ref.__collection, ref.__id);
                        const existing = docs.get(key) || {};
                        const next = options?.merge
                            ? { ...existing, ...normalizeWrite(payload) }
                            : normalizeWrite(payload);
                        docs.set(key, clone(next));
                    });
                    return this;
                },
                async commit() {
                    for (const op of ops) op();
                },
            };
        },
        collection(name: string) {
            const collectionDocs = () => Array.from(docs.entries())
                .filter(([key]) => key.startsWith(`${name}/`))
                .map(([key, value]) => {
                    const id = key.slice(name.length + 1);
                    return {
                        id,
                        exists: true,
                        data: () => clone(value),
                        get: (field: string) => value?.[field],
                    };
                });
            const collection = {
                async add(payload: StoredDoc) {
                    const id = `${name}-${docs.size + 1}`;
                    docs.set(docKey(name, id), clone(normalizeWrite(payload)));
                    return { id };
                },
                async get() {
                    const all = collectionDocs();
                    return { empty: all.length === 0, docs: all, size: all.length };
                },
                limit(_count: number) {
                    return {
                        async get() {
                            const all = collectionDocs().slice(0, _count);
                            return { empty: all.length === 0, docs: all, size: all.length };
                        },
                    };
                },
                doc(id: string) {
                    return {
                        __collection: name,
                        __id: id,
                        async get() {
                            const data = docs.get(docKey(name, id));
                            return {
                                id,
                                exists: Boolean(data),
                                data: () => data ? clone(data) : undefined,
                                get: (field: string) => data?.[field],
                            };
                        },
                        async set(payload: StoredDoc, options?: { merge?: boolean }) {
                            const existing = docs.get(docKey(name, id)) || {};
                            const next = options?.merge
                                ? { ...existing, ...normalizeWrite(payload) }
                                : normalizeWrite(payload);
                            docs.set(docKey(name, id), clone(next));
                        },
                        async delete() {
                            docs.delete(docKey(name, id));
                        },
                    };
                },
            };
            return collection;
        },
    },
}));

describe("admin session route", () => {
    let app: FastifyInstance;

    beforeAll(async () => {
        const { buildApp } = await import("../src/app");
        app = await buildApp({ skipBootstrapping: true });
        await app.ready();
    });

    beforeEach(async () => {
        process.env.BOOTSTRAP_ADMIN_PHONES = "+97699117190";
        const { resetRevocationCheckCache } = await import("../src/lib/auth");
        resetRevocationCheckCache();
        docs.clear();
        verifiedTokens.clear();
        customClaims.clear();
        verifiedTokens.set("staff-token", {
            uid: "staff-user",
            role: "staff",
            phone_number: "+97699112233",
            email: "staff@reflex.example",
        });
        verifiedTokens.set("customer-token", {
            uid: "customer-user",
            role: "customer",
        });
    });

    afterAll(async () => {
        await app.close();
    });

    it("allows the configured admin site, disables caching and rejects other browser origins", async () => {
        const request = (origin: string) => app.inject({
            method: "GET", url: "/v1/admin/session",
            headers: { authorization: "Bearer staff-token", origin },
        });
        const allowed = await request("https://reflexshop.mn");
        expect(allowed.statusCode).toBe(200);
        expect(allowed.headers["access-control-allow-origin"]).toBe("https://reflexshop.mn");
        expect(allowed.headers["cache-control"]).toContain("no-store");
        expect((await request("https://unrelated.invalid")).statusCode).toBe(403);
        const preflight = await app.inject({
            method: "OPTIONS", url: "/v1/admin/orders/example/status",
            headers: { origin: "https://reflexshop.mn", "access-control-request-method": "PATCH" },
        });
        expect(preflight.headers["access-control-allow-methods"]).toContain("PATCH");
    });

    it("returns a minimal admin profile without depending on customer bootstrap data", async () => {
        const response = await app.inject({
            method: "GET",
            url: "/v1/admin/session",
            headers: {
                authorization: "Bearer staff-token",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toMatchObject({
            profile: {
                id: "staff-user",
                phone: "+97699112233",
                email: "staff@reflex.example",
                role: "staff",
                addresses: [],
                createdAt: TIMESTAMP,
                updatedAt: TIMESTAMP,
            },
        });
        expect(docs.get("users/staff-user")).toMatchObject({
            role: "staff",
            phone: "+97699112233",
            email: "staff@reflex.example",
        });
    });

    it("rejects non-admin users", async () => {
        const response = await app.inject({
            method: "GET",
            url: "/v1/admin/session",
            headers: {
                authorization: "Bearer customer-token",
            },
        });

        expect(response.statusCode).toBe(403);
    });

    it("re-verifies privileged tokens with the revocation check", async () => {
        const { auth } = await import("../src/firebase");
        const verifyIdToken = vi.mocked(auth.verifyIdToken);
        verifyIdToken.mockClear();

        const staffResponse = await app.inject({
            method: "GET",
            url: "/v1/admin/session",
            headers: {
                authorization: "Bearer staff-token",
            },
        });
        expect(staffResponse.statusCode).toBe(200);
        expect(verifyIdToken).toHaveBeenCalledWith("staff-token", true);

        // Within the TTL the successful revocation check is cached, so a
        // second request skips the Auth-server round-trip.
        verifyIdToken.mockClear();
        const cachedResponse = await app.inject({
            method: "GET",
            url: "/v1/admin/session",
            headers: {
                authorization: "Bearer staff-token",
            },
        });
        expect(cachedResponse.statusCode).toBe(200);
        expect(verifyIdToken).toHaveBeenCalledWith("staff-token");
        expect(verifyIdToken).not.toHaveBeenCalledWith("staff-token", true);

        verifyIdToken.mockClear();
        await app.inject({
            method: "GET",
            url: "/v1/me",
            headers: {
                authorization: "Bearer customer-token",
            },
        });
        expect(verifyIdToken).toHaveBeenCalledWith("customer-token");
        expect(verifyIdToken).toHaveBeenCalledWith("customer-token", true);
    });

    it("maps definitive auth rejections to 401 and transient auth failures to 503", async () => {
        const { auth } = await import("../src/firebase");
        const verifyIdToken = vi.mocked(auth.verifyIdToken);

        verifyIdToken.mockImplementationOnce(async () => {
            const error = new Error("expired") as Error & { code: string };
            error.code = "auth/id-token-expired";
            throw error;
        });
        const expired = await app.inject({
            method: "GET",
            url: "/v1/admin/session",
            headers: { authorization: "Bearer expired-token" },
        });
        expect(expired.statusCode).toBe(401);

        // An Auth-server outage during verification must not read as an
        // invalid token — clients would sign the user out.
        verifyIdToken.mockImplementationOnce(async () => {
            throw new Error("ECONNRESET");
        });
        const transient = await app.inject({
            method: "GET",
            url: "/v1/admin/session",
            headers: { authorization: "Bearer staff-token" },
        });
        expect(transient.statusCode).toBe(503);
        expect(transient.json()).toMatchObject({ code: "auth_unavailable" });
    });

    it("bootstraps allowlisted phone numbers into admin access", async () => {
        verifiedTokens.set("allowlisted-token", {
            uid: "allowlisted-user",
            phone_number: "+97699117190",
            email: "allowlisted@reflex.example",
        });

        const response = await app.inject({
            method: "POST",
            url: "/v1/admin/bootstrap-allowlisted",
            headers: {
                authorization: "Bearer allowlisted-token",
            },
        });

        expect(response.statusCode).toBe(200);
        expect(response.json()).toEqual({ ok: true });
        expect(customClaims.get("allowlisted-user")).toMatchObject({
            role: "admin",
        });
        expect(docs.get("users/allowlisted-user")).toMatchObject({
            role: "admin",
            phone: "+97699117190",
            email: "allowlisted@reflex.example",
        });
    });

    it("does not re-seed bootstrap phones once every allowlist entry was removed", async () => {
        verifiedTokens.set("allowlisted-token", {
            uid: "allowlisted-user",
            phone_number: "+97699117190",
            email: "allowlisted@reflex.example",
        });
        // Seeded earlier, then the last operator was removed.
        docs.set("appSettings/adminAllowlistSeed", { seededAt: "2026-09-01T00:00:00.000Z" });

        const response = await app.inject({
            method: "POST",
            url: "/v1/admin/bootstrap-allowlisted",
            headers: {
                authorization: "Bearer allowlisted-token",
            },
        });

        expect(response.statusCode).not.toBe(200);
        expect(customClaims.get("allowlisted-user")?.role).not.toBe("admin");
        expect(docs.has("adminAllowlist/+97699117190")).toBe(false);
    });

    it("accepts empty post bodies for allowlisted admin bootstrap over real http", async () => {
        verifiedTokens.set("allowlisted-token", {
            uid: "allowlisted-user",
            phone_number: "+97699117190",
            email: "allowlisted@reflex.example",
        });

        await app.listen({ host: "127.0.0.1", port: 0 });

        try {
            const address = app.server.address();
            if (!address || typeof address === "string") {
                throw new Error("Unable to resolve test server address");
            }

            const response = await fetch(`http://127.0.0.1:${address.port}/v1/admin/bootstrap-allowlisted`, {
                method: "POST",
                headers: {
                    authorization: "Bearer allowlisted-token",
                },
            });

            expect(response.status).toBe(200);
            await expect(response.json()).resolves.toEqual({ ok: true });
        } finally {
            await app.close();
            app = await (await import("../src/app")).buildApp({ skipBootstrapping: true });
            await app.ready();
        }
    });
});
