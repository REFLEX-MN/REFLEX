import { ADMIN_IOS_APP_ID } from "../config";
import { messaging } from "../firebase";
import { db } from "../firebase";
import { COLLECTIONS, mapNotificationRecord, mapNotificationPreferences, serverTimestamp } from "./firestore";
import { hashValue, newId, normalizePhone } from "./utils";

function isAlreadyExistsError(error: unknown) {
    const code = typeof error === "object" && error && "code" in error
        ? String((error as { code?: unknown }).code)
        : "";
    return code === "6" || code === "already-exists";
}

function readString(value: unknown) {
    return typeof value === "string" ? value.trim() : "";
}

export function deviceInstallationDocId(tokenHash: string, appId: string) {
    const safeAppId = appId.trim().replace(/\./g, "_").replace(/\//g, "_");
    return `${tokenHash}__${safeAppId}`;
}

async function deactivateLegacyDeviceInstallation(tokenHash: string, userId: string, appId: string) {
    const legacyRef = db.collection(COLLECTIONS.deviceInstallations).doc(tokenHash);
    const legacySnapshot = await legacyRef.get();
    if (!legacySnapshot.exists) {
        return;
    }
    if (legacySnapshot.get("userId") !== userId || readString(legacySnapshot.get("appId")) !== appId) {
        return;
    }
    await legacyRef.set({ isActive: false, updatedAt: serverTimestamp() }, { merge: true });
}

export async function expandUserIdsBySharedPhone(userId: string) {
    const profile = await db.collection(COLLECTIONS.users).doc(userId).get();
    const phone = readString(profile.get("phone"));
    if (!phone) {
        return [userId];
    }

    const normalizedPhone = normalizePhone(phone);
    const matches = await db.collection(COLLECTIONS.users)
        .where("phone", "==", normalizedPhone)
        .get();
    const relatedUserIds = matches.docs.map((doc) => doc.id);
    return [...new Set([userId, ...relatedUserIds])];
}

async function listActiveInstallationsForUsers(userIds: string[]) {
    const installations: Array<{
        ref: FirebaseFirestore.DocumentReference;
        appId: string;
        token: string;
    }> = [];

    for (const scopedUserId of [...new Set(userIds)]) {
        const snapshot = await db.collection(COLLECTIONS.deviceInstallations)
            .where("userId", "==", scopedUserId)
            .where("isActive", "==", true)
            .get();
        snapshot.docs.forEach((doc) => {
            installations.push({
                ref: doc.ref,
                appId: readString(doc.get("appId")),
                token: typeof doc.get("token") === "string" ? String(doc.get("token")).trim() : "",
            });
        });
    }

    return installations.filter((entry) => entry.token.length > 0);
}

export async function countActiveDeviceInstallations(userId: string, appIds: string[] = [], userIds?: string[]) {
    const scopeUserIds = userIds?.length ? [...new Set(userIds)] : await expandUserIdsBySharedPhone(userId);
    const installations = await listActiveInstallationsForUsers(scopeUserIds);
    const allowedAppIds = appIds.map((value) => value.trim()).filter(Boolean);
    const matched = allowedAppIds.length === 0
        ? installations
        : installations.filter((entry) => allowedAppIds.includes(entry.appId));

    return {
        activeInstallationCount: installations.length,
        matchedInstallationCount: matched.length,
        appIds: [...new Set(installations.map((entry) => entry.appId))],
        scopeUserIds,
    };
}

export async function registerDeviceInstallation(input: {
    userId: string;
    token: string;
    platform: "ios" | "android";
    appId: string;
}) {
    const tokenHash = hashValue(input.token);
    const installationId = deviceInstallationDocId(tokenHash, input.appId);
    const registrationId = `${Date.now().toString(36)}_${tokenHash}`;
    const ref = db.collection(COLLECTIONS.deviceInstallations).doc(installationId);
    await ref.set({
        id: installationId,
        userId: input.userId,
        token: input.token,
        tokenHash,
        platform: input.platform,
        appId: input.appId,
        isActive: true,
        registrationId,
        updatedAt: serverTimestamp(),
        createdAt: serverTimestamp(),
    }, { merge: true });
    await deactivateLegacyDeviceInstallation(tokenHash, input.userId, input.appId);

    const snapshot = await db.collection(COLLECTIONS.deviceInstallations)
        .where("userId", "==", input.userId)
        .where("platform", "==", input.platform)
        .where("appId", "==", input.appId)
        .where("isActive", "==", true)
        .get();

    const batch = db.batch();
    snapshot.docs
        .filter((doc) => doc.id !== installationId)
        .filter((doc) => readString(doc.get("registrationId")) < registrationId)
        .forEach((doc) => batch.set(doc.ref, { isActive: false, updatedAt: serverTimestamp() }, { merge: true }));
    if (!snapshot.empty) {
        await batch.commit();
    }

    return {
        id: installationId,
        tokenHash,
        isActive: true,
    };
}

export async function mirrorAdminDeviceInstallationForStaff(input: {
    userId: string;
    role: "customer" | "staff" | "admin";
    token: string;
    platform: "ios" | "android";
    sourceAppId: string;
}) {
    if (input.role !== "admin" && input.role !== "staff") {
        return null;
    }
    if (input.sourceAppId === ADMIN_IOS_APP_ID) {
        return null;
    }

    const registration = await registerDeviceInstallation({
        userId: input.userId,
        token: input.token,
        platform: input.platform,
        appId: ADMIN_IOS_APP_ID,
    });
    return registration;
}

export async function deactivateDeviceInstallation(userId: string, installationId: string) {
    const ref = db.collection(COLLECTIONS.deviceInstallations).doc(installationId);
    const snapshot = await ref.get();
    if (!snapshot.exists) return { deactivated: false };
    if (snapshot.get("userId") !== userId) return { deactivated: false };
    await ref.set({ isActive: false, updatedAt: serverTimestamp() }, { merge: true });
    return { deactivated: true };
}

export async function getNotificationPreferences(userId: string) {
    const ref = db.collection(COLLECTIONS.notificationPreferences).doc(userId);
    const snapshot = await ref.get();
    if (!snapshot.exists) {
        const defaultData = {
            userId,
            orderUpdates: true,
            promotions: true,
            newArrivals: false,
            updatedAt: serverTimestamp(),
        };
        try {
            await ref.create(defaultData);
        } catch (error) {
            if (!isAlreadyExistsError(error)) {
                throw error;
            }
            const refreshed = await ref.get();
            return mapNotificationPreferences(userId, refreshed.data() || {});
        }
        return mapNotificationPreferences(userId, { ...defaultData, updatedAt: new Date().toISOString() });
    }
    return mapNotificationPreferences(userId, snapshot.data() || {});
}

export async function updateNotificationPreferences(
    userId: string,
    payload: { orderUpdates: boolean; promotions: boolean; newArrivals: boolean },
) {
    const ref = db.collection(COLLECTIONS.notificationPreferences).doc(userId);
    await ref.set({
        userId,
        ...payload,
        updatedAt: serverTimestamp(),
    }, { merge: true });
    return getNotificationPreferences(userId);
}

export async function createNotification(input: {
    id?: string;
    userId: string;
    type: "order_update" | "promotion" | "new_arrival" | "system";
    title: string;
    body: string;
    payload?: Record<string, string>;
}) {
    const id = input.id || newId();
    const ref = db.collection(COLLECTIONS.notifications).doc(id);
    const updatePayload = {
        id,
        userId: input.userId,
        type: input.type,
        title: input.title,
        body: input.body,
        payload: input.payload || {},
    };
    try {
        await ref.create({
            ...updatePayload,
            isRead: false,
            createdAt: serverTimestamp(),
        });
    } catch (error) {
        if (!isAlreadyExistsError(error)) {
            throw error;
        }
        await ref.set(updatePayload, { merge: true });
    }
    const snapshot = await ref.get();
    return mapNotificationRecord(snapshot.id, snapshot.data() || {});
}

export async function listNotifications(userId: string) {
    const snapshot = await db.collection(COLLECTIONS.notifications)
        .where("userId", "==", userId)
        .orderBy("createdAt", "desc")
        .limit(50)
        .get();
    return snapshot.docs.map((doc) => mapNotificationRecord(doc.id, doc.data() || {}));
}

export async function markNotificationRead(userId: string, notificationId: string) {
    const ref = db.collection(COLLECTIONS.notifications).doc(notificationId);
    const snapshot = await ref.get();
    if (!snapshot.exists || snapshot.get("userId") !== userId) {
        return null;
    }
    await ref.set({ isRead: true }, { merge: true });
    const updated = await ref.get();
    return mapNotificationRecord(updated.id, updated.data() || {});
}

export async function sendPushNotification(input: {
    userId: string;
    title: string;
    body: string;
    type: "order_update" | "promotion" | "new_arrival" | "system";
    payload: Record<string, string>;
    appIds?: string[];
    userIds?: string[];
}) {
    const preferences = await getNotificationPreferences(input.userId);
    const disabled = (
        (input.type === "order_update" && !preferences.orderUpdates) ||
        (input.type === "promotion" && !preferences.promotions) ||
        (input.type === "new_arrival" && !preferences.newArrivals)
    );
    if (disabled) {
        return { successCount: 0, failureCount: 0, skippedByPreference: true };
    }

    const scopeUserIds = input.userIds?.length ? [...new Set(input.userIds)] : [input.userId];
    const allowedAppIds = input.appIds?.map((value) => value.trim()).filter(Boolean) ?? [];
    let activeInstallations = await listActiveInstallationsForUsers(scopeUserIds);
    if (allowedAppIds.length > 0) {
        activeInstallations = activeInstallations.filter((entry) => allowedAppIds.includes(entry.appId));
    }
    const tokens = [...new Set(activeInstallations.map((entry) => entry.token.trim()).filter(Boolean))];

    if (tokens.length === 0) {
        return { successCount: 0, failureCount: 0 };
    }

    const notificationType = input.payload.type ?? input.payload.notification_type ?? input.type;
    const payload = { ...input.payload, type: notificationType, notification_type: notificationType };
    const response = await messaging.sendEachForMulticast({
        tokens,
        notification: {
            title: input.title,
            body: input.body,
        },
        data: payload,
        apns: {
            headers: {
                "apns-priority": "10",
                "apns-push-type": "alert",
            },
            payload: {
                aps: {
                    alert: {
                        title: input.title,
                        body: input.body,
                    },
                    sound: "default",
                },
                ...payload,
            },
        },
    });

    const invalidRefs = response.responses.flatMap((entry, index) => {
        if (entry.success) {
            return [];
        }
        if (!["messaging/invalid-registration-token", "messaging/registration-token-not-registered"].includes(entry.error?.code || "")) {
            return [];
        }
        const failedToken = tokens[index];
        return activeInstallations
            .filter((installation) => installation.token === failedToken)
            .map((installation) => installation.ref);
    });

    if (invalidRefs.length > 0) {
        const batch = db.batch();
        invalidRefs.forEach((ref) => {
            if (!ref) return;
            batch.set(ref, { isActive: false, updatedAt: serverTimestamp() }, { merge: true });
        });
        await batch.commit();
    }

    return response;
}
