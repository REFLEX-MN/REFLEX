import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { withJobLease } from "../src/lib/job-lock";

type StoredDoc = Record<string, unknown>;
const docs = new Map<string, StoredDoc>();
let transactionLock = Promise.resolve();
let transactionDelayMs = 0;

function makeRef(id: string) {
    return {
        id,
        async set(payload: StoredDoc) {
            docs.set(id, { ...docs.get(id), ...payload });
        },
    };
}

vi.mock("../src/lib/firestore", () => ({
    COLLECTIONS: { opsState: "opsState" },
    serverTimestamp: () => Date.now(),
}));

vi.mock("../src/firebase", () => ({
    db: {
        collection: () => ({ doc: makeRef }),
        async runTransaction<T>(handler: (transaction: {
            get: (ref: ReturnType<typeof makeRef>) => { exists: boolean; get: (field: string) => unknown };
            set: (ref: ReturnType<typeof makeRef>, payload: StoredDoc, options?: { merge?: boolean }) => void;
        }) => Promise<T>) {
            const previousLock = transactionLock;
            let release!: () => void;
            transactionLock = new Promise<void>((resolve) => { release = resolve; });
            await previousLock;
            vi.setSystemTime(Date.now() + transactionDelayMs);
            transactionDelayMs = 0;
            try {
                return await handler({
                    get: (ref) => {
                        const data = docs.get(ref.id);
                        return { exists: data !== undefined, get: (field) => data?.[field] };
                    },
                    set: (ref, payload) => { docs.set(ref.id, { ...docs.get(ref.id), ...payload }); },
                });
            } finally {
                release();
            }
        },
    },
}));

function deferred<T>() {
    let resolve!: (value: T) => void;
    let reject!: (error: Error) => void;
    const promise = new Promise<T>((resolvePromise, rejectPromise) => {
        resolve = resolvePromise;
        reject = rejectPromise;
    });
    return { promise, resolve, reject };
}

describe("job leases", () => {
    beforeEach(() => {
        docs.clear();
        transactionLock = Promise.resolve();
        transactionDelayMs = 0;
        vi.useFakeTimers();
        vi.setSystemTime(0);
    });

    afterEach(() => vi.useRealTimers());

    it.each(["success", "failure"])("does not release a replacement lease on stale %s", async (outcome) => {
        const firstStarted = deferred<void>();
        const firstPending = deferred<string>();
        const first = withJobLease("reconcile", 100, () => {
            firstStarted.resolve();
            return firstPending.promise;
        });
        await firstStarted.promise;
        vi.setSystemTime(101);
        const secondStarted = deferred<void>();
        const secondPending = deferred<string>();
        const second = withJobLease("reconcile", 100, () => {
            secondStarted.resolve();
            return secondPending.promise;
        });
        await secondStarted.promise;
        const replacement = { ...docs.get("job_reconcile") };

        if (outcome === "success") {
            firstPending.resolve("old");
            await expect(first).resolves.toEqual({ skipped: false, result: "old" });
        } else {
            const rejected = expect(first).rejects.toThrow("old failure");
            firstPending.reject(new Error("old failure"));
            await rejected;
        }

        expect(docs.get("job_reconcile")).toEqual(replacement);
        const thirdHandler = vi.fn(async () => "third");
        await expect(withJobLease("reconcile", 100, thirdHandler)).resolves.toEqual({ skipped: true, result: null });
        expect(thirdHandler).not.toHaveBeenCalled();
        secondPending.resolve("new");
        await expect(second).resolves.toEqual({ skipped: false, result: "new" });
        expect(docs.get("job_reconcile")).toMatchObject({ leaseUntil: null, lastError: null });
    });

    it("starts the lease from acquisition after waiting for a transaction", async () => {
        docs.set("job_reconcile", { leaseUntil: new Date(50).toISOString() });
        transactionDelayMs = 100;
        const handler = vi.fn(async () => {
            expect(docs.get("job_reconcile")?.leaseUntil).toBe(new Date(200).toISOString());
            return "done";
        });

        await expect(withJobLease("reconcile", 100, handler)).resolves.toEqual({ skipped: false, result: "done" });
        expect(handler).toHaveBeenCalledTimes(1);
    });

    it("records the owning handler failure and permits a retry", async () => {
        await expect(withJobLease("reconcile", 100, async () => { throw new Error("failed"); })).rejects.toThrow("failed");
        expect(docs.get("job_reconcile")).toMatchObject({ leaseUntil: null, lastError: "failed" });
        await expect(withJobLease("reconcile", 100, async () => "retry")).resolves.toEqual({ skipped: false, result: "retry" });
    });
});
