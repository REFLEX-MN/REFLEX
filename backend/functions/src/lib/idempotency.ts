import { randomUUID } from "crypto";
import { db } from "../firebase";
import { COLLECTIONS, serverTimestamp } from "./firestore";
import { canonicalJsonStringify, hashValue, isoTimestamp } from "./utils";
import { badRequest, conflict } from "./errors";

type StoredResponse<T> = {
    status: "processing" | "completed" | "failed";
    requestHash?: string;
    response?: T;
    updatedAt?: unknown;
};
type IdempotencyClaim<T> =
    | { status: "claimed"; operationId?: string }
    | { status: "completed"; response: T }
    | { status: "conflict" };
type WebhookClaim = { duplicate: true } | { duplicate: false; claimId: string };
type WebhookReservation = WebhookClaim & { refId: string };
type OwnedWebhookReservation = Extract<WebhookReservation, { duplicate: false }>;
type WebhookFingerprintPayload = {
    kind: "webhook";
    source: string;
    fingerprint: string;
    payloadHash: string;
    claimId: string;
    status: "processing";
    processingLeaseExpiresAt: string;
    createdAt: ReturnType<typeof serverTimestamp>;
    updatedAt: ReturnType<typeof serverTimestamp>;
};

const IDEMPOTENCY_PROCESSING_LEASE_MS = 2 * 60 * 1000;
const WEBHOOK_PROCESSING_LEASE_MS = 2 * 60 * 1000;

function idempotencyLeaseExpiresAt() {
    return new Date(Date.now() + IDEMPOTENCY_PROCESSING_LEASE_MS).toISOString();
}

function webhookLeaseExpiresAt() {
    return new Date(Date.now() + WEBHOOK_PROCESSING_LEASE_MS).toISOString();
}

function isExpiredLease(value: unknown) {
    const parsed = Date.parse(isoTimestamp(value, "1970-01-01T00:00:00.000Z"));
    return parsed <= Date.now();
}

function isAlreadyExistsError(error: unknown) {
    const code = typeof error === "object" && error && "code" in error
        ? String((error as { code?: unknown }).code)
        : "";
    return code === "6" || code === "already-exists";
}

export async function withIdempotency<T>(
    key: string | undefined,
    scope: string,
    userId: string,
    handler: (context: { operationId?: string }) => Promise<T>,
    options: {
        operationIdFactory?: () => string;
        requestHash?: string;
        validateCachedResponse?: (response: T) => Promise<void>;
    } = {},
): Promise<T> {
    const normalizedKey = key?.trim();
    if (!normalizedKey) {
        badRequest("idempotency_key_required", "Idempotency-Key header is required");
    }

    const ref = db.collection(COLLECTIONS.opsState).doc(`idempotency_${hashValue(`${scope}:${userId}:${normalizedKey}`)}`);
    const candidateOperationId = options.operationIdFactory?.();
    const claimId = randomUUID();
    let claimedOperationId = candidateOperationId;
    const processingPayload = {
        kind: "idempotency",
        scope,
        userId,
        keyHash: ref.id,
        claimId,
        ...(options.requestHash !== undefined ? { requestHash: options.requestHash } : {}),
        ...(candidateOperationId ? { operationId: candidateOperationId } : {}),
        status: "processing",
        processingLeaseExpiresAt: idempotencyLeaseExpiresAt(),
        updatedAt: serverTimestamp(),
    };

    try {
        await ref.create(processingPayload);
    } catch (error) {
        if (!isAlreadyExistsError(error)) {
            throw error;
        }

        const claim = await db.runTransaction(async (transaction): Promise<IdempotencyClaim<T>> => {
            const existing = await transaction.get(ref);
            if (existing.exists) {
                const data = existing.data() as StoredResponse<T>;
                if (
                    options.requestHash !== undefined
                    && data.requestHash !== undefined
                    && data.requestHash !== options.requestHash
                ) {
                    conflict("idempotency_payload_mismatch", "Idempotency-Key was already used for a different request");
                }
                if (data.status === "completed" && "response" in data) {
                    return { status: "completed", response: data.response as T };
                }
                if (data.status === "processing" && !isExpiredLease(existing.get("processingLeaseExpiresAt"))) {
                    return { status: "conflict" };
                }
            }

            const operationId = typeof existing.get("operationId") === "string"
                ? existing.get("operationId") as string
                : candidateOperationId;
            transaction.set(ref, {
                ...processingPayload,
                processingLeaseExpiresAt: idempotencyLeaseExpiresAt(),
                ...(operationId ? { operationId } : {}),
            }, { merge: true });
            return { status: "claimed", operationId };
        });
        if (claim.status === "completed") {
            await options.validateCachedResponse?.(claim.response);
            return claim.response;
        }
        if (claim.status === "conflict") {
            conflict("idempotency_in_progress", "A matching request is already in progress");
        }
        claimedOperationId = claim.operationId;
    }

    async function settleClaim(payload: Record<string, unknown>) {
        await db.runTransaction(async (transaction) => {
            const snapshot = await transaction.get(ref);
            if (snapshot.get("claimId") !== claimId || snapshot.get("status") !== "processing") return;
            transaction.set(ref, {
                ...payload,
                updatedAt: serverTimestamp(),
            }, { merge: true });
        });
    }

    let response: T;
    try {
        response = await handler({ operationId: claimedOperationId });
    } catch (error) {
        await settleClaim({
            status: "failed",
            errorMessage: error instanceof Error ? error.message : String(error),
            failedAt: serverTimestamp(),
        });
        throw error;
    }
    await settleClaim({
        status: "completed",
        response,
        completedAt: serverTimestamp(),
    });
    return response;
}

export function idempotencyMeta(snapshotData: Record<string, unknown> | undefined) {
    return {
        status: typeof snapshotData?.status === "string" ? snapshotData.status : "unknown",
        updatedAt: isoTimestamp(snapshotData?.updatedAt),
    };
}

async function claimWebhookFingerprintRef(
    ref: FirebaseFirestore.DocumentReference,
    payload: WebhookFingerprintPayload,
): Promise<WebhookClaim> {
    return db.runTransaction(async (transaction): Promise<WebhookClaim> => {
        const snapshot = await transaction.get(ref);
        if (!snapshot.exists) {
            transaction.set(ref, { ...payload, processingLeaseExpiresAt: webhookLeaseExpiresAt() });
            return { duplicate: false, claimId: payload.claimId };
        }

        const status = snapshot.get("status");
        if (
            status === "failed"
            || status === "received"
            || (status === "processing" && isExpiredLease(snapshot.get("processingLeaseExpiresAt")))
        ) {
            transaction.set(ref, {
                status: "processing",
                claimId: payload.claimId,
                processingLeaseExpiresAt: webhookLeaseExpiresAt(),
                retriedAt: serverTimestamp(),
                updatedAt: serverTimestamp(),
            }, { merge: true });
            return { duplicate: false, claimId: payload.claimId };
        }

        return { duplicate: true };
    });
}

export async function reserveWebhookFingerprint(
    source: string,
    payload: Record<string, unknown>,
): Promise<WebhookReservation> {
    const fingerprint = hashValue(`${source}:${canonicalJsonStringify(payload)}`);
    const refId = `webhook_${source}_${fingerprint}`;
    const ref = db.collection(COLLECTIONS.opsState).doc(refId);
    const legacyFingerprint = hashValue(`${source}:${JSON.stringify(payload)}`);
    const legacyRefId = `webhook_${source}_${legacyFingerprint}`;
    const legacyRef = legacyRefId !== refId
        ? db.collection(COLLECTIONS.opsState).doc(legacyRefId)
        : null;
    const processingPayload: WebhookFingerprintPayload = {
        kind: "webhook",
        source,
        fingerprint,
        payloadHash: fingerprint,
        claimId: randomUUID(),
        status: "processing",
        processingLeaseExpiresAt: webhookLeaseExpiresAt(),
        createdAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
    };

    if (legacyRef) {
        const legacySnapshot = await legacyRef.get();
        if (legacySnapshot.exists) {
            const claim = await claimWebhookFingerprintRef(legacyRef, {
                ...processingPayload,
                fingerprint: legacyFingerprint,
                payloadHash: legacyFingerprint,
            });
            return { ...claim, refId: legacyRefId };
        }
    }

    try {
        await ref.create(processingPayload);
        return { duplicate: false, refId, claimId: processingPayload.claimId };
    } catch (error) {
        if (!isAlreadyExistsError(error)) {
            throw error;
        }

        const claim = await claimWebhookFingerprintRef(ref, processingPayload);
        return { ...claim, refId };
    }
}

async function settleWebhookFingerprint(claim: OwnedWebhookReservation, payload: Record<string, unknown>) {
    const ref = db.collection(COLLECTIONS.opsState).doc(claim.refId);
    await db.runTransaction(async (transaction) => {
        const snapshot = await transaction.get(ref);
        if (snapshot.get("claimId") !== claim.claimId || snapshot.get("status") !== "processing") return;
        transaction.set(ref, { ...payload, updatedAt: serverTimestamp() }, { merge: true });
    });
}

export async function completeWebhookFingerprint(claim: OwnedWebhookReservation, payload: {
    orderId?: string | null;
    duplicate?: boolean;
    status?: string;
}) {
    await settleWebhookFingerprint(claim, {
        status: payload.status || "processed",
        orderId: payload.orderId || null,
        duplicate: payload.duplicate || false,
        processedAt: serverTimestamp(),
    });
}

export async function failWebhookFingerprint(claim: OwnedWebhookReservation, payload: {
    orderId?: string | null;
    errorMessage: string;
}) {
    await settleWebhookFingerprint(claim, {
        status: "failed",
        orderId: payload.orderId || null,
        errorMessage: payload.errorMessage,
        failedAt: serverTimestamp(),
    });
}
