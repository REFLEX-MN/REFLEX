import {
    SeedManifestSchema,
    SeedJobResultSchema,
} from "@reflex/contracts";
import type { SeedJobResult } from "@reflex/contracts";
import { auth, db } from "../firebase";
import { upsertAlgoliaProduct } from "./search";
import {
    COLLECTIONS,
    boxfoxMetadataRef,
    homeSettingsRef,
    mapProduct,
    mobileSettingsRef,
    serverTimestamp,
} from "./firestore";

async function setWithTimestamps(ref: FirebaseFirestore.DocumentReference, payload: Record<string, unknown>) {
    const snapshot = await ref.get();
    await ref.set({
        ...payload,
        createdAt: snapshot.exists ? snapshot.get("createdAt") || serverTimestamp() : serverTimestamp(),
        updatedAt: serverTimestamp(),
    }, { merge: true });
}

export async function applySeedManifest(input: unknown): Promise<SeedJobResult> {
    const manifest = SeedManifestSchema.parse(input);
    const startedAt = new Date().toISOString();
    let reindexedProducts = 0;

    for (const category of manifest.categories) {
        const { id, ...payload } = category;
        await setWithTimestamps(db.collection(COLLECTIONS.categories).doc(id), payload);
    }

    for (const product of manifest.products) {
        const { id, ...payload } = product;
        const ref = db.collection(COLLECTIONS.products).doc(id);
        await setWithTimestamps(ref, payload);
        const snapshot = await ref.get();
        await upsertAlgoliaProduct(mapProduct(snapshot.id, snapshot.data() || {}));
        reindexedProducts += 1;
    }

    for (const campaign of manifest.campaigns) {
        const { id, ...payload } = campaign;
        await setWithTimestamps(db.collection(COLLECTIONS.campaigns).doc(id), payload);
    }

    if (manifest.homeSettings) {
        await setWithTimestamps(homeSettingsRef(), manifest.homeSettings);
    }

    if (manifest.mobileAppConfig) {
        await setWithTimestamps(mobileSettingsRef(), manifest.mobileAppConfig);
    }

    if (manifest.deliveryMetadata?.boxfox) {
        await setWithTimestamps(boxfoxMetadataRef(), manifest.deliveryMetadata.boxfox);
    }

    let bootstrapAdminsUpdated = 0;
    for (const adminBinding of manifest.bootstrapAdmins) {
        const roleVersion = Date.now();
        const userRecord = await auth.getUser(adminBinding.uid);
        await auth.setCustomUserClaims(adminBinding.uid, {
            ...(userRecord.customClaims || {}),
            role: adminBinding.role,
            roleVersion,
        });
        await db.collection(COLLECTIONS.users).doc(adminBinding.uid).set({
            role: adminBinding.role,
            roleVersion,
            updatedAt: serverTimestamp(),
        }, { merge: true });
        bootstrapAdminsUpdated += 1;
    }

    return SeedJobResultSchema.parse({
        categoriesUpserted: manifest.categories.length,
        productsUpserted: manifest.products.length,
        campaignsUpserted: manifest.campaigns.length,
        deliveryMetadataSynced: manifest.deliveryMetadata?.boxfox ? 1 : 0,
        bootstrapAdminsUpdated,
        reindexedProducts,
        startedAt,
        completedAt: new Date().toISOString(),
    });
}
