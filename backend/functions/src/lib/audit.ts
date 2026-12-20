import { db } from "../firebase";
import { COLLECTIONS, serverTimestamp } from "./firestore";

export async function writeAuditLog(input: {
    actorUid: string;
    actorRole: string;
    action: string;
    targetType: string;
    targetId: string;
    payload?: Record<string, unknown>;
}) {
    await db.collection(COLLECTIONS.auditLogs).add({
        actorUid: input.actorUid,
        actorRole: input.actorRole,
        action: input.action,
        targetType: input.targetType,
        targetId: input.targetId,
        payload: input.payload || {},
        createdAt: serverTimestamp(),
    });
}
