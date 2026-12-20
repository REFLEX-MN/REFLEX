import { randomUUID } from "crypto";
import { db } from "../firebase";
import { COLLECTIONS, serverTimestamp } from "./firestore";

// A held lease. renew() pushes the expiry out again and returns false when
// someone else took the lease after it expired (use it as a fencing check
// right before an irreversible step). release() frees it if still ours.
export type JobLease = {
    renew: () => Promise<boolean>;
    release: (payload?: Record<string, unknown>) => Promise<void>;
};

// Takes the opsState/job_<jobName> lease in a transaction, so it works across
// instances. Returns null while another holder's lease has not expired.
export async function acquireJobLease(jobName: string, leaseMs: number): Promise<JobLease | null> {
    const ref = db.collection(COLLECTIONS.opsState).doc(`job_${jobName}`);
    const leaseId = randomUUID();

    const acquired = await db.runTransaction(async (transaction) => {
        const snapshot = await transaction.get(ref);
        const now = Date.now();
        const activeLeaseUntil = typeof snapshot.get("leaseUntil") === "string"
            ? Date.parse(snapshot.get("leaseUntil") as string)
            : 0;

        if (snapshot.exists && activeLeaseUntil > now) {
            return false;
        }

        transaction.set(ref, {
            kind: "job_lease",
            jobName,
            leaseId,
            leaseUntil: new Date(now + leaseMs).toISOString(),
            acquiredAt: serverTimestamp(),
            updatedAt: serverTimestamp(),
        }, { merge: true });

        return true;
    });

    if (!acquired) {
        return null;
    }

    return {
        renew: () => db.runTransaction(async (transaction) => {
            const snapshot = await transaction.get(ref);
            if (snapshot.get("leaseId") !== leaseId) return false;
            transaction.set(ref, {
                leaseUntil: new Date(Date.now() + leaseMs).toISOString(),
                updatedAt: serverTimestamp(),
            }, { merge: true });
            return true;
        }),
        release: (payload = {}) => db.runTransaction(async (transaction) => {
            const snapshot = await transaction.get(ref);
            if (snapshot.get("leaseId") !== leaseId) return;
            transaction.set(ref, {
                ...payload,
                leaseId: null,
                leaseUntil: null,
                updatedAt: serverTimestamp(),
            }, { merge: true });
        }),
    };
}

export async function withJobLease<T>(
    jobName: string,
    leaseMs: number,
    handler: () => Promise<T>,
): Promise<{ skipped: true; result: null } | { skipped: false; result: T }> {
    const lease = await acquireJobLease(jobName, leaseMs);
    if (!lease) {
        return { skipped: true as const, result: null };
    }

    let result: T;
    try {
        result = await handler();
    } catch (error) {
        // A failed release must not hide the job's own error; the lease
        // still expires on its own.
        await lease.release({
            lastError: error instanceof Error ? error.message : String(error),
            lastFailedAt: serverTimestamp(),
        }).catch((releaseError) => console.error("job lease release failed", releaseError));
        throw error;
    }
    await lease.release({
        lastCompletedAt: serverTimestamp(),
        lastError: null,
    });
    return { skipped: false as const, result };
}
