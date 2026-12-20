import { getApp, getApps, initializeApp } from "firebase-admin/app";
import { getAppCheck } from "firebase-admin/app-check";
import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";
import { getMessaging } from "firebase-admin/messaging";
import { getRemoteConfig } from "firebase-admin/remote-config";
import { getStorage } from "firebase-admin/storage";

function resolveStorageBucket() {
    const explicitBucket = process.env.STORAGE_BUCKET?.trim();
    if (explicitBucket) {
        return explicitBucket;
    }

    try {
        const firebaseConfig = JSON.parse(process.env.FIREBASE_CONFIG || "{}") as {
            storageBucket?: string;
            projectId?: string;
        };
        if (typeof firebaseConfig.storageBucket === "string" && firebaseConfig.storageBucket.trim()) {
            return firebaseConfig.storageBucket.trim();
        }
        if (typeof firebaseConfig.projectId === "string" && firebaseConfig.projectId.trim()) {
            return `${firebaseConfig.projectId.trim()}.firebasestorage.app`;
        }
    } catch {
        // Ignore malformed FIREBASE_CONFIG and fall back to GCLOUD_PROJECT.
    }

    const projectId = process.env.GCLOUD_PROJECT?.trim();
    if (projectId) {
        return `${projectId}.firebasestorage.app`;
    }

    return undefined;
}

const app = getApps().length
    ? getApp()
    : initializeApp({
        storageBucket: resolveStorageBucket(),
    });

export const adminApp = app;
export const appCheck = getAppCheck(app);
export const auth = getAuth(app);
export const db = getFirestore(app);
export const messaging = getMessaging(app);
export const remoteConfig = getRemoteConfig(app);
export const storage = getStorage(app);

db.settings({
    ignoreUndefinedProperties: true,
});
