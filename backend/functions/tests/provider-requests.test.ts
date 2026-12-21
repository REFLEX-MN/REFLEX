import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("../src/config", () => ({
    getQPayConfig: () => ({
        baseUrl: "https://qpay.invalid",
        username: "test-user",
        password: "test-password",
        invoiceCode: "TEST",
    }),
    getBoxfoxConfig: () => ({
        baseUrl: "https://boxfox.invalid",
        username: "test-user",
        password: "test-password",
    }),
}));

function deferred() {
    let resolve!: () => void;
    const promise = new Promise<void>((resolvePromise) => { resolve = resolvePromise; });
    return { promise, resolve };
}

function waitForAbort(signal: AbortSignal | null | undefined): Promise<never> {
    if (!signal) return Promise.reject(new Error("Missing request deadline"));
    return new Promise((_, reject) => {
        if (signal.aborted) reject(signal.reason);
        else signal.addEventListener("abort", () => reject(signal.reason), { once: true });
    });
}

const providers = [
    {
        name: "QPay",
        authPath: "/auth/token",
        authBody: { access_token: "test-token", expires_in: 3600 },
        expiresAfterMs: 3_600_000,
        authError: "qpay_auth_failed",
        invalidAuthError: "qpay_auth_invalid",
        resourceBody: { invoice_id: "invoice-1", qr_text: "qr", count: 0 },
        load: async () => {
            const provider = await import("../src/lib/providers/qpay");
            return {
                read: () => provider.checkQPayInvoice("invoice-1"),
                create: () => provider.createQPayInvoice({ orderId: "order-1", amount: 100, description: "Test" }),
                remove: () => provider.cancelQPayInvoice("invoice-1"),
            };
        },
    },
    {
        name: "Boxfox",
        authPath: "/token",
        authBody: { token: "test-token" },
        expiresAfterMs: 55 * 60_000,
        authError: "boxfox_auth_failed",
        invalidAuthError: "boxfox_auth_invalid",
        resourceBody: { id: 1, sid: "order-1", list: [] },
        load: async () => {
            const provider = await import("../src/lib/providers/boxfox");
            return {
                read: () => provider.listBoxfoxOrders(),
                create: () => provider.createBoxfoxOrder({
                    phone: "99000000", horooId: 1, address: "Test", memo: "Test",
                    remoteId: "order-1", products: [{ code: "sku-1", qty: 1 }],
                }),
                remove: () => provider.deleteBoxfoxOrder("order-1"),
            };
        },
    },
];

describe.each(providers)("$name provider requests", (definition) => {
    const fetchMock = vi.fn<typeof fetch>();
    let provider: Awaited<ReturnType<typeof definition.load>>;

    function authCalls() {
        return fetchMock.mock.calls.filter(([url]) => String(url).endsWith(definition.authPath));
    }

    function respond(url: Parameters<typeof fetch>[0]) {
        return Response.json(String(url).endsWith(definition.authPath)
            ? definition.authBody : definition.resourceBody);
    }

    beforeEach(async () => {
        vi.resetModules();
        vi.useFakeTimers();
        vi.setSystemTime(0);
        fetchMock.mockReset().mockImplementation(async (url) => respond(url));
        vi.stubGlobal("fetch", fetchMock);
        vi.spyOn(AbortSignal, "timeout").mockImplementation((delay) => {
            const controller = new AbortController();
            setTimeout(() => controller.abort(new DOMException("Request timed out", "TimeoutError")), delay);
            return controller.signal;
        });
        provider = await definition.load();
    });

    afterEach(() => {
        vi.clearAllTimers();
        vi.useRealTimers();
        vi.restoreAllMocks();
        vi.unstubAllGlobals();
    });

    it("shares a cold login across concurrent requests and reuses the token", async () => {
        const pending = deferred();
        fetchMock.mockImplementation(async (url) => {
            if (String(url).endsWith(definition.authPath)) await pending.promise;
            return respond(url);
        });
        const requests = Array.from({ length: 12 }, () => provider.read());
        const concurrentLogins = authCalls().length;
        pending.resolve();
        await Promise.all(requests);
        await provider.create();
        expect(concurrentLogins).toBe(1);
        expect(authCalls()).toHaveLength(1);
        expect(fetchMock).toHaveBeenCalledTimes(14);
    });

    it("shares a refresh when the cached token enters its expiry margin", async () => {
        await provider.read();
        vi.setSystemTime(definition.expiresAfterMs - 60_001);
        await provider.read();
        expect(authCalls()).toHaveLength(1);
        vi.setSystemTime(definition.expiresAfterMs - 60_000);
        await Promise.all([provider.read(), provider.read(), provider.read()]);
        expect(authCalls()).toHaveLength(2);
    });

    it.each(["http", "invalid", "network"])("shares %s login failure and allows a later attempt", async (failure) => {
        const pending = deferred();
        fetchMock.mockImplementation(async () => {
            await pending.promise;
            if (failure === "network") throw new TypeError("Connection failed");
            return Response.json({}, { status: failure === "http" ? 503 : 200 });
        });
        const resultsPromise = Promise.allSettled([provider.read(), provider.read()]);
        pending.resolve();
        const results = await resultsPromise;
        expect(results.every((result) => result.status === "rejected")).toBe(true);
        if (failure !== "network") {
            expect(results[0]).toMatchObject({
                reason: { code: failure === "http" ? definition.authError : definition.invalidAuthError },
            });
        }
        expect(authCalls()).toHaveLength(1);
        fetchMock.mockImplementation(async (url) => respond(url));
        await provider.read();
        expect(authCalls()).toHaveLength(2);
    });

    it.each(["headers", "body"])("times out stalled auth %s and releases the shared login", async (phase) => {
        fetchMock.mockImplementation(async (_, init) => {
            if (phase === "headers") return waitForAbort(init?.signal);
            const response = Response.json({});
            vi.spyOn(response, "json").mockImplementation(() => waitForAbort(init?.signal));
            return response;
        });
        const resultsPromise = Promise.allSettled([provider.read(), provider.read()]);
        await vi.advanceTimersByTimeAsync(30_000);
        const results = await resultsPromise;
        expect(results).toMatchObject([
            { status: "rejected", reason: { name: "TimeoutError" } },
            { status: "rejected", reason: { name: "TimeoutError" } },
        ]);
        expect(authCalls()).toHaveLength(1);
        expect(AbortSignal.timeout).toHaveBeenCalledWith(30_000);
        fetchMock.mockImplementation(async (url) => respond(url));
        await provider.read();
        expect(authCalls()).toHaveLength(2);
    });

    it.each(["read", "create", "remove"] as const)("times out stalled %s requests without replaying them", async (operation) => {
        await provider.read();
        fetchMock.mockClear().mockImplementation(async (_, init) => waitForAbort(init?.signal));
        const result = Promise.allSettled([provider[operation]()]);
        await vi.advanceTimersByTimeAsync(30_000);
        expect(await result).toMatchObject([{ status: "rejected", reason: { name: "TimeoutError" } }]);
        expect(fetchMock).toHaveBeenCalledTimes(1);
    });

    it("keeps the deadline active while reading a created resource body", async () => {
        await provider.read();
        fetchMock.mockClear().mockImplementation(async (_, init) => {
            const response = Response.json({});
            vi.spyOn(response, "json").mockImplementation(() => waitForAbort(init?.signal));
            return response;
        });
        const result = Promise.allSettled([provider.create()]);
        await vi.advanceTimersByTimeAsync(29_999);
        expect(fetchMock.mock.calls[0][1]?.signal?.aborted).toBe(false);
        await vi.advanceTimersByTimeAsync(1);
        expect(await result).toMatchObject([{ status: "rejected", reason: { name: "TimeoutError" } }]);
        expect(fetchMock).toHaveBeenCalledTimes(1);
    });

    it.each([401, 503])("does not replay a create request after HTTP %s", async (status) => {
        await provider.read();
        fetchMock.mockClear().mockResolvedValue(Response.json({}, { status }));
        await expect(provider.create()).rejects.toThrow();
        expect(fetchMock).toHaveBeenCalledTimes(1);
    });
});

describe("Boxfox login responses", () => {
    afterEach(() => {
        vi.unstubAllGlobals();
    });

    it("uses a valid token when the login error contains only whitespace", async () => {
        vi.resetModules();
        const fetchMock = vi.fn<typeof fetch>()
            .mockResolvedValueOnce(Response.json({ error: "  \t ", token: "valid-token" }))
            .mockResolvedValueOnce(Response.json({ list: [] }));
        vi.stubGlobal("fetch", fetchMock);
        const { listBoxfoxOrders } = await import("../src/lib/providers/boxfox");

        await expect(listBoxfoxOrders()).resolves.toEqual({ list: [] });
        expect(fetchMock.mock.calls[1][1]?.headers).toMatchObject({ token: "valid-token" });
    });

    it.each([
        { body: "Хэрэгэлэгчийн нэр, нууц үг буруу байна.", code: "boxfox_auth_failed" },
        { body: { error: "Хэрэгэлэгчийн нэр, нууц үг буруу байна." }, code: "boxfox_auth_failed" },
        { body: { error: "Хэрэглэгчийн нэр, нууц үг буруу байна" }, code: "boxfox_auth_failed" },
        { body: { error: "unexpected provider details", token: "ignore-this" }, code: "boxfox_auth_failed", generic: true },
        { body: { token: "   " }, code: "boxfox_auth_invalid" },
        { body: { token: { value: "unexpected" } }, code: "boxfox_auth_invalid" },
        { body: null, code: "boxfox_auth_invalid" },
    ])("rejects login case %# without listing orders or poisoning the next login", async ({ body, code, generic }) => {
        vi.resetModules();
        const fetchMock = vi.fn<typeof fetch>()
            .mockResolvedValueOnce(Response.json(body))
            .mockResolvedValueOnce(Response.json({ error: null, token: "valid-token" }))
            .mockResolvedValueOnce(Response.json({ list: [] }));
        vi.stubGlobal("fetch", fetchMock);
        const { listBoxfoxOrders } = await import("../src/lib/providers/boxfox");

        await expect(listBoxfoxOrders()).rejects.toMatchObject({
            code,
            message: generic ? "Boxfox rejected the login request" : code === "boxfox_auth_failed"
                ? "Boxfox rejected the configured credentials"
                : "Boxfox auth response is invalid",
        });
        expect(fetchMock).toHaveBeenCalledTimes(1);
        await expect(listBoxfoxOrders()).resolves.toEqual({ list: [] });
        expect(fetchMock.mock.calls[2][1]?.headers).toMatchObject({ token: "valid-token" });
    });
});

describe("Boxfox unauthenticated geo deadline", () => {
    afterEach(() => {
        vi.restoreAllMocks();
        vi.unstubAllGlobals();
    });

    it("passes a deadline signal and propagates cancellation without retry", async () => {
        const controller = new AbortController();
        const timeout = vi.spyOn(AbortSignal, "timeout").mockReturnValue(controller.signal);
        const fetchMock = vi.fn<typeof fetch>().mockImplementation(async (_, init) => waitForAbort(init?.signal));
        vi.stubGlobal("fetch", fetchMock);
        const { fetchBoxfoxGeoMetadata } = await import("../src/lib/providers/boxfox");
        const result = Promise.allSettled([fetchBoxfoxGeoMetadata()]);
        controller.abort(new DOMException("Request timed out", "TimeoutError"));
        expect(await result).toMatchObject([{ status: "rejected", reason: { name: "TimeoutError" } }]);
        expect(timeout).toHaveBeenCalledWith(30_000);
        expect(fetchMock).toHaveBeenCalledTimes(1);
    });
});
