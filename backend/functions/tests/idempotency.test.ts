import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

type StoredDoc = Record<string, unknown>;

const docs = new Map<string, StoredDoc>();
let concurrentGetGate: {
    count: number;
    release?: () => void;
    promise: Promise<void>;
} | null = null;
let transactionLock: Promise<void> = Promise.resolve();
let rejectCompletionWrite = false;

function clone<T>(value: T): T {
    return JSON.parse(JSON.stringify(value)) as T;
}

function writeDoc(id: string, payload: StoredDoc, options?: { merge?: boolean }) {
    if (payload.status === "completed" && rejectCompletionWrite) {
        rejectCompletionWrite = false;
        throw new Error("completion write failed");
    }
    docs.set(id, options?.merge ? { ...docs.get(id), ...clone(payload) } : clone(payload));
}

function deferred<T>() {
    let resolve!: (value: T) => void;
    let reject!: (error: Error) => void;
    const promise = new Promise<T>((resolvePromise, rejectPromise) => {
        resolve = resolvePromise;
        reject = rejectPromise;
    });
    return { promise, resolve, reject };
}

function makeSnapshot(id: string) {
    const data = docs.get(id);
    return {
        exists: data != null,
        data: () => (data ? clone(data) : undefined),
        get: (field: string) => data?.[field],
    };
}

function makeDocRef(id: string) {
    return {
        id,
        async get() {
            if (concurrentGetGate) {
                concurrentGetGate.count += 1;
                if (concurrentGetGate.count >= 2) {
                    concurrentGetGate.release?.();
                }
                await concurrentGetGate.promise;
            }
            return makeSnapshot(id);
        },
        async set(payload: StoredDoc, options?: { merge?: boolean }) {
            writeDoc(id, payload, options);
        },
        async create(payload: StoredDoc) {
            concurrentGetGate?.release?.();
            concurrentGetGate = null;
            if (docs.has(id)) {
                throw { code: "already-exists" };
            }
            docs.set(id, clone(payload));
        },
    };
}

vi.mock("../src/firebase", () => ({
    db: {
        collection() {
            return {
                doc(id: string) {
                    return makeDocRef(id);
                },
            };
        },
        async runTransaction<T>(handler: (transaction: {
            get: (ref: ReturnType<typeof makeDocRef>) => ReturnType<typeof makeSnapshot>;
            set: (ref: ReturnType<typeof makeDocRef>, payload: StoredDoc, options?: { merge?: boolean }) => void;
        }) => Promise<T>) {
            const previousLock = transactionLock;
            let releaseLock!: () => void;
            transactionLock = new Promise<void>((resolve) => {
                releaseLock = resolve;
            });
            await previousLock;
            const transaction = {
                get: (ref: ReturnType<typeof makeDocRef>) => makeSnapshot(ref.id),
                set: (ref: ReturnType<typeof makeDocRef>, payload: StoredDoc, options?: { merge?: boolean }) => {
                    writeDoc(ref.id, payload, options);
                },
            };
            try {
                return await handler(transaction);
            } finally {
                releaseLock();
            }
        },
    },
}));

describe("withIdempotency", () => {
    beforeEach(() => {
        docs.clear();
        concurrentGetGate = null;
        transactionLock = Promise.resolve();
        rejectCompletionWrite = false;
    });

    afterEach(() => vi.useRealTimers());

    it("rejects a missing idempotency key before running the handler", async () => {
        const { withIdempotency } = await import("../src/lib/idempotency");
        const handler = vi.fn(async () => ({ ok: true }));

        await expect(withIdempotency("  ", "checkout:qpay", "user_1", handler)).rejects.toMatchObject({
            statusCode: 400,
            code: "idempotency_key_required",
        });
        expect(handler).not.toHaveBeenCalled();
    });

    it("stores the request hash before execution and replays the same body without another handler call", async () => {
        const { withIdempotency } = await import("../src/lib/idempotency");
        const { hashValue } = await import("../src/lib/utils");
        const id = `idempotency_${hashValue("checkout:qpay:user_1:same-key")}`;
        const options = { requestHash: "original-hash", operationIdFactory: () => "order_1" };
        const handler = vi.fn(async () => {
            expect(docs.get(id)).toMatchObject({
                status: "processing",
                requestHash: "original-hash",
                operationId: "order_1",
            });
            return { orderId: "order_1" };
        });

        await expect(withIdempotency("same-key", "checkout:qpay", "user_1", handler, options))
            .resolves.toEqual({ orderId: "order_1" });
        const completed = clone(docs.get(id));
        await expect(withIdempotency("same-key", "checkout:qpay", "user_1", handler, options))
            .resolves.toEqual({ orderId: "order_1" });

        expect(handler).toHaveBeenCalledTimes(1);
        expect(docs.get(id)).toEqual(completed);
        expect(docs.get(id)).toMatchObject({ status: "completed", requestHash: "original-hash" });
    });

    it.each([
        { status: "completed", expired: false },
        { status: "failed", expired: false },
        { status: "processing", expired: false },
        { status: "processing", expired: true },
    ])("rejects a different body before replay or reclaim ($status, expired=$expired)", async ({ status, expired }) => {
        const { withIdempotency } = await import("../src/lib/idempotency");
        const { hashValue } = await import("../src/lib/utils");
        const id = `idempotency_${hashValue("checkout:qpay:user_1:same-key")}`;
        vi.useFakeTimers();
        vi.setSystemTime(0);
        const original = {
            status,
            requestHash: "original-hash",
            operationId: "order_1",
            claimId: "original-claim",
            processingLeaseExpiresAt: new Date(expired ? -1 : 120_000).toISOString(),
            ...(status === "completed" ? { response: { orderId: "order_1" } } : {}),
        };
        docs.set(id, original);
        const handler = vi.fn(async () => ({ orderId: "order_2" }));
        const validateCachedResponse = vi.fn(async () => {});

        await expect(withIdempotency("same-key", "checkout:qpay", "user_1", handler, {
            requestHash: "changed-hash",
            operationIdFactory: () => "order_2",
            validateCachedResponse,
        })).rejects.toMatchObject({ statusCode: 409, code: "idempotency_payload_mismatch" });

        expect(handler).not.toHaveBeenCalled();
        expect(validateCachedResponse).not.toHaveBeenCalled();
        expect(docs.get(id)).toEqual(original);
    });

    it.each(["new", "failed", "expired"])("executes only one same-body retry for a %s key", async (state) => {
        const { withIdempotency } = await import("../src/lib/idempotency");
        const { hashValue } = await import("../src/lib/utils");
        const id = `idempotency_${hashValue("checkout:qpay:user_1:same-key")}`;
        if (state !== "new") {
            docs.set(id, {
                status: state === "failed" ? "failed" : "processing",
                requestHash: "original-hash",
                operationId: "original-operation",
                claimId: "previous-claim",
                processingLeaseExpiresAt: "2000-01-01T00:00:00.000Z",
            });
        }
        const pending = deferred<{ orderId: string }>();
        const started = deferred<void>();
        const handler = vi.fn(({ operationId }: { operationId?: string }) => {
            started.resolve();
            expect(operationId).toBe(state === "new" ? "new-operation" : "original-operation");
            return pending.promise;
        });
        const options = { requestHash: "original-hash", operationIdFactory: () => "new-operation" };
        const first = withIdempotency("same-key", "checkout:qpay", "user_1", handler, options);
        await started.promise;
        try {
            await expect(withIdempotency("same-key", "checkout:qpay", "user_1", handler, options))
                .rejects.toMatchObject({ statusCode: 409, code: "idempotency_in_progress" });
            expect(docs.get(id)).toMatchObject({ status: "processing", requestHash: "original-hash" });
            expect(docs.get(id)?.claimId).not.toBe("previous-claim");
        } finally {
            pending.resolve({ orderId: "order_1" });
            await first;
        }
        await expect(withIdempotency("same-key", "checkout:qpay", "user_1", handler, options))
            .resolves.toEqual({ orderId: "order_1" });
        expect(handler).toHaveBeenCalledTimes(1);
    });

    it.each(["original-hash", "changed-hash"])("validates a legacy cached order against %s", async (requestHash) => {
        const { withIdempotency } = await import("../src/lib/idempotency");
        const { hashValue } = await import("../src/lib/utils");
        const { conflict } = await import("../src/lib/errors");
        const id = `idempotency_${hashValue("checkout:qpay:user_1:same-key")}`;
        const original = { status: "completed", response: { orderId: "order_1" } };
        docs.set(id, original);
        const persistedOrder = { id: "order_1", checkoutRequestHash: "original-hash" };
        const handler = vi.fn(async () => ({ orderId: "order_2" }));
        const validateCachedResponse = vi.fn(async (response: { orderId: string }) => {
            expect(response.orderId).toBe(persistedOrder.id);
            if (persistedOrder.checkoutRequestHash !== requestHash) {
                conflict("idempotency_payload_mismatch", "Idempotency-Key was already used for a different checkout");
            }
        });

        const replay = withIdempotency("same-key", "checkout:qpay", "user_1", handler, {
            requestHash,
            validateCachedResponse,
        });
        if (requestHash === persistedOrder.checkoutRequestHash) {
            await expect(replay).resolves.toEqual(original.response);
        } else {
            await expect(replay).rejects.toMatchObject({ statusCode: 409, code: "idempotency_payload_mismatch" });
        }

        expect(validateCachedResponse).toHaveBeenCalledExactlyOnceWith(original.response);
        expect(handler).not.toHaveBeenCalled();
        expect(docs.get(id)).toEqual(original);
    });

    it("waits for cached response validation outside the claim transaction", async () => {
        const { withIdempotency } = await import("../src/lib/idempotency");
        const { hashValue } = await import("../src/lib/utils");
        const id = `idempotency_${hashValue("checkout:qpay:user_1:same-key")}`;
        docs.set(id, { status: "completed", requestHash: "original-hash", response: { orderId: "order_1" } });
        const pending = deferred<void>();
        const handler = vi.fn(async () => ({ orderId: "order_2" }));
        const validateCachedResponse = vi.fn(async () => {
            await transactionLock;
            await pending.promise;
        });
        let returned = false;
        const replay = withIdempotency("same-key", "checkout:qpay", "user_1", handler, {
            requestHash: "original-hash",
            validateCachedResponse,
        }).then((response) => {
            returned = true;
            return response;
        });

        try {
            await vi.waitFor(() => expect(validateCachedResponse).toHaveBeenCalledTimes(1));
            expect(returned).toBe(false);
        } finally {
            pending.resolve();
        }
        await expect(replay).resolves.toEqual({ orderId: "order_1" });
        expect(handler).not.toHaveBeenCalled();
    });

    it("propagates cached validation failures without executing a handler or changing the completed claim", async () => {
        const { withIdempotency } = await import("../src/lib/idempotency");
        const { hashValue } = await import("../src/lib/utils");
        const id = `idempotency_${hashValue("checkout:qpay:user_1:same-key")}`;
        const original = { status: "completed", requestHash: "original-hash", response: { orderId: "order_1" } };
        docs.set(id, original);
        const failure = new Error("order lookup unavailable");
        const handler = vi.fn(async () => ({ orderId: "order_2" }));

        await expect(withIdempotency("same-key", "checkout:qpay", "user_1", handler, {
            requestHash: "original-hash",
            validateCachedResponse: async () => { throw failure; },
        })).rejects.toBe(failure);
        expect(handler).not.toHaveBeenCalled();
        expect(docs.get(id)).toEqual(original);
    });

    it("keeps cached replay compatible with callers that do not supply a hash", async () => {
        const { withIdempotency } = await import("../src/lib/idempotency");
        const { hashValue } = await import("../src/lib/utils");
        const id = `idempotency_${hashValue("checkout:qpay:user_1:same-key")}`;
        const original = { status: "completed", requestHash: "original-hash", response: { orderId: "order_1" } };
        docs.set(id, original);
        const handler = vi.fn(async () => ({ orderId: "order_2" }));

        await expect(withIdempotency("same-key", "checkout:qpay", "user_1", handler)).resolves.toEqual(original.response);
        expect(handler).not.toHaveBeenCalled();
        expect(docs.get(id)).toEqual(original);
    });

    it("allows only one concurrent request to claim a new idempotency key", async () => {
        const { withIdempotency } = await import("../src/lib/idempotency");
        let releaseHandler!: () => void;
        const handlerPromise = new Promise<void>((resolve) => {
            releaseHandler = resolve;
        });
        const handler = vi.fn(async () => {
            await handlerPromise;
            return { ok: true };
        });

        const firstPromise = withIdempotency("same-key", "checkout:qpay", "user_1", handler);
        await vi.waitFor(() => expect(handler).toHaveBeenCalledTimes(1));
        const secondPromise = withIdempotency("same-key", "checkout:qpay", "user_1", handler);
        let secondStatus: "fulfilled" | "rejected" | null = null;
        secondPromise.then(
            () => {
                secondStatus = "fulfilled";
            },
            () => {
                secondStatus = "rejected";
            },
        );
        await vi.waitFor(() => expect(secondStatus).toBe("rejected"));
        releaseHandler();

        const [first, second] = await Promise.allSettled([
            firstPromise,
            secondPromise,
        ]);

        const fulfilled = [first, second].filter((result) => result.status === "fulfilled");
        const rejected = [first, second].filter((result) => result.status === "rejected");
        expect(fulfilled).toHaveLength(1);
        expect(rejected).toHaveLength(1);
        expect(handler).toHaveBeenCalledTimes(1);
        expect((rejected[0] as PromiseRejectedResult).reason).toMatchObject({
            statusCode: 409,
            code: "idempotency_in_progress",
        });
    });

    it("allows only one concurrent retry to reclaim a failed idempotency key", async () => {
        const { withIdempotency } = await import("../src/lib/idempotency");
        const { hashValue } = await import("../src/lib/utils");
        const id = `idempotency_${hashValue("checkout:qpay:user_1:same-key")}`;
        docs.set(id, {
            kind: "idempotency",
            scope: "checkout:qpay",
            userId: "user_1",
            keyHash: id,
            status: "failed",
        });
        let releaseGate!: () => void;
        const gatePromise = new Promise<void>((resolve) => {
            releaseGate = resolve;
        });
        concurrentGetGate = {
            count: 0,
            release: releaseGate,
            promise: gatePromise,
        };
        const handler = vi.fn(async () => ({ ok: true }));

        const [first, second] = await Promise.allSettled([
            withIdempotency("same-key", "checkout:qpay", "user_1", handler),
            withIdempotency("same-key", "checkout:qpay", "user_1", handler),
        ]);

        const fulfilled = [first, second].filter((result) => result.status === "fulfilled");
        const rejected = [first, second].filter((result) => result.status === "rejected");
        expect(fulfilled).toHaveLength(1);
        expect(rejected).toHaveLength(1);
        expect(handler).toHaveBeenCalledTimes(1);
        expect((rejected[0] as PromiseRejectedResult).reason).toMatchObject({
            statusCode: 409,
            code: "idempotency_in_progress",
        });
    });

    it("reclaims an expired processing idempotency key after an interrupted request", async () => {
        const { withIdempotency } = await import("../src/lib/idempotency");
        const { hashValue } = await import("../src/lib/utils");
        const id = `idempotency_${hashValue("checkout:qpay:user_1:same-key")}`;
        docs.set(id, {
            kind: "idempotency",
            scope: "checkout:qpay",
            userId: "user_1",
            keyHash: id,
            status: "processing",
            processingLeaseExpiresAt: "2025-01-01T00:00:00.000Z",
        });
        const handler = vi.fn(async () => ({ ok: true }));

        const response = await withIdempotency("same-key", "checkout:qpay", "user_1", handler);

        expect(response).toEqual({ ok: true });
        expect(handler).toHaveBeenCalledTimes(1);
        expect(docs.get(id)).toMatchObject({
            status: "completed",
            response: { ok: true },
        });
    });

    it.each(["success", "failure"])("does not overwrite a completed retry with a stale %s", async (outcome) => {
        const { withIdempotency } = await import("../src/lib/idempotency");
        vi.useFakeTimers();
        vi.setSystemTime(0);
        const started = deferred<void>();
        const pending = deferred<string>();
        const first = withIdempotency("same-key", "checkout:qpay", "user_1", () => {
            started.resolve();
            return pending.promise;
        }, { operationIdFactory: () => "original-operation" });
        await started.promise;
        vi.setSystemTime(120_001);
        await expect(withIdempotency("same-key", "checkout:qpay", "user_1", async ({ operationId }) => {
            expect(operationId).toBe("original-operation");
            return "new response";
        }, { operationIdFactory: () => "unused-operation" })).resolves.toBe("new response");

        if (outcome === "success") {
            pending.resolve("old response");
            await expect(first).resolves.toBe("old response");
        } else {
            const rejected = expect(first).rejects.toThrow("old failure");
            pending.reject(new Error("old failure"));
            await rejected;
        }

        const handler = vi.fn(async () => "must not run");
        await expect(withIdempotency("same-key", "checkout:qpay", "user_1", handler)).resolves.toBe("new response");
        expect(handler).not.toHaveBeenCalled();
    });

    it("does not mark a successful handler failed when its completion write fails", async () => {
        const { withIdempotency } = await import("../src/lib/idempotency");
        rejectCompletionWrite = true;
        const handler = vi.fn(async () => "payment created");
        await expect(withIdempotency("same-key", "checkout:qpay", "user_1", handler)).rejects.toThrow("completion write failed");

        await expect(withIdempotency("same-key", "checkout:qpay", "user_1", handler)).rejects.toMatchObject({
            code: "idempotency_in_progress",
        });
        expect(handler).toHaveBeenCalledTimes(1);
    });

    it("refreshes the lease timestamp when reclaiming after a delayed create", async () => {
        const { withIdempotency } = await import("../src/lib/idempotency");
        const { hashValue } = await import("../src/lib/utils");
        const id = `idempotency_${hashValue("checkout:qpay:user_1:same-key")}`;
        docs.set(id, { status: "failed" });
        vi.useFakeTimers();
        vi.setSystemTime(0);

        const request = withIdempotency("same-key", "checkout:qpay", "user_1", async () => {
            expect(docs.get(id)?.processingLeaseExpiresAt).toBe(new Date(210_000).toISOString());
            return "done";
        });
        vi.setSystemTime(90_000);
        await expect(request).resolves.toBe("done");
    });
});

describe("reserveWebhookFingerprint", () => {
    beforeEach(() => {
        docs.clear();
        concurrentGetGate = null;
        transactionLock = Promise.resolve();
    });

    it.each([
        ["complete", "processing"],
        ["fail", "processing"],
        ["complete", "processed"],
        ["fail", "processed"],
    ])("does not let a stale attempt %s a replacement that is %s", async (outcome, replacementStatus) => {
        const { reserveWebhookFingerprint, completeWebhookFingerprint, failWebhookFingerprint } = await import("../src/lib/idempotency");
        const payload = { sender_invoice_no: "order_1", paid_amount: 50000 };
        const first = await reserveWebhookFingerprint("qpay", payload);
        writeDoc(first.refId, { processingLeaseExpiresAt: "2000-01-01T00:00:00.000Z" }, { merge: true });
        const second = await reserveWebhookFingerprint("qpay", payload);
        expect(first.duplicate).toBe(false);
        expect(second.duplicate).toBe(false);
        if (first.duplicate || second.duplicate) throw new Error("Expected two owned attempts");
        expect(first.claimId).not.toBe(second.claimId);

        if (replacementStatus === "processed") {
            await completeWebhookFingerprint(second, { orderId: "order_1" });
        }
        const replacement = clone(docs.get(second.refId));
        if (outcome === "complete") {
            await completeWebhookFingerprint(first, { status: "received" });
        } else {
            await failWebhookFingerprint(first, { errorMessage: "stale failure" });
        }

        expect(docs.get(second.refId)).toEqual(replacement);
        expect((await reserveWebhookFingerprint("qpay", payload)).duplicate).toBe(true);
    });

    it("allows the owning attempt to fail and a fresh retry to complete", async () => {
        const { reserveWebhookFingerprint, completeWebhookFingerprint, failWebhookFingerprint } = await import("../src/lib/idempotency");
        const payload = { sender_invoice_no: "order_1", paid_amount: 50000 };
        const first = await reserveWebhookFingerprint("qpay", payload);
        if (first.duplicate) throw new Error("Expected an owned attempt");
        await failWebhookFingerprint(first, { errorMessage: "provider unavailable" });
        expect(docs.get(first.refId)?.status).toBe("failed");
        const retry = await reserveWebhookFingerprint("qpay", payload);
        expect(retry.duplicate).toBe(false);
        if (retry.duplicate) throw new Error("Expected an owned retry");
        expect(retry.claimId).not.toBe(first.claimId);
        await completeWebhookFingerprint(retry, { orderId: "order_1" });
        expect(docs.get(retry.refId)).toMatchObject({ status: "processed", orderId: "order_1" });
        await failWebhookFingerprint(retry, { errorMessage: "late response failure" });
        expect(docs.get(retry.refId)?.status).toBe("processed");
    });

    it("claims and completes failed legacy fingerprints without an existing claim token", async () => {
        const { reserveWebhookFingerprint, completeWebhookFingerprint } = await import("../src/lib/idempotency");
        const { hashValue } = await import("../src/lib/utils");
        const payload = { sender_invoice_no: "order_1", paid_amount: 50000 };
        const legacyRefId = `webhook_qpay_${hashValue(`qpay:${JSON.stringify(payload)}`)}`;
        docs.set(legacyRefId, { status: "failed" });

        const claim = await reserveWebhookFingerprint("qpay", payload);
        expect(claim.refId).toBe(legacyRefId);
        if (claim.duplicate) throw new Error("Expected an owned legacy retry");
        expect(docs.get(legacyRefId)?.claimId).toBe(claim.claimId);
        await completeWebhookFingerprint(claim, { orderId: "order_1" });
        expect(docs.get(legacyRefId)).toMatchObject({ status: "processed", orderId: "order_1" });
        expect(docs.size).toBe(1);
    });

    it("allows only one concurrent retry to reclaim a failed webhook fingerprint", async () => {
        const { reserveWebhookFingerprint } = await import("../src/lib/idempotency");
        const { canonicalJsonStringify, hashValue } = await import("../src/lib/utils");
        const payload = {
            sender_invoice_no: "order_1",
            paid_amount: 50000,
        };
        const fingerprint = hashValue(`qpay:${canonicalJsonStringify(payload)}`);
        const id = `webhook_qpay_${fingerprint}`;
        docs.set(id, {
            kind: "webhook",
            source: "qpay",
            fingerprint,
            payloadHash: fingerprint,
            status: "failed",
        });
        let releaseGate!: () => void;
        const gatePromise = new Promise<void>((resolve) => {
            releaseGate = resolve;
        });
        concurrentGetGate = {
            count: 0,
            release: releaseGate,
            promise: gatePromise,
        };

        const [first, second] = await Promise.all([
            reserveWebhookFingerprint("qpay", payload),
            reserveWebhookFingerprint("qpay", payload),
        ]);

        expect([first, second].filter((result) => !result.duplicate)).toHaveLength(1);
        expect([first, second].filter((result) => result.duplicate)).toHaveLength(1);
    });

    it("treats reordered webhook payload keys as the same fingerprint", async () => {
        const { reserveWebhookFingerprint } = await import("../src/lib/idempotency");

        const first = await reserveWebhookFingerprint("qpay", {
            sender_invoice_no: "order_1",
            paid_amount: 50000,
            nested: {
                invoice_id: "invoice_1",
                amount: 50000,
            },
        });
        const second = await reserveWebhookFingerprint("qpay", {
            nested: {
                amount: 50000,
                invoice_id: "invoice_1",
            },
            paid_amount: 50000,
            sender_invoice_no: "order_1",
        });

        expect(first.duplicate).toBe(false);
        expect(second).toEqual({
            duplicate: true,
            refId: first.refId,
        });
    });

    it("recognizes already processed legacy JSON-stringified webhook fingerprints", async () => {
        const { reserveWebhookFingerprint } = await import("../src/lib/idempotency");
        const { hashValue } = await import("../src/lib/utils");
        const payload = {
            sender_invoice_no: "order_1",
            paid_amount: 50000,
        };
        const legacyFingerprint = hashValue(`qpay:${JSON.stringify(payload)}`);
        const legacyRefId = `webhook_qpay_${legacyFingerprint}`;
        docs.set(legacyRefId, {
            kind: "webhook",
            source: "qpay",
            fingerprint: legacyFingerprint,
            payloadHash: legacyFingerprint,
            status: "processed",
            orderId: "order_1",
        });

        const result = await reserveWebhookFingerprint("qpay", payload);

        expect(result).toEqual({
            duplicate: true,
            refId: legacyRefId,
        });
        expect(Array.from(docs.keys()).filter((id) => id.startsWith("webhook_qpay_"))).toEqual([legacyRefId]);
    });
});
