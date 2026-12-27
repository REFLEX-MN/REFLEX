import { assertRateLimit } from "./lib/rate-limit";
import {
    assertFreshSupplierStock,
    verifyMarketObservation,
    marketObservationCurrent,
    importMarketProduct,
    MarketImportSchema,
    refreshBeforePublication,
    directSourceIds,
    scheduledSourceIds,
    setSupplierSync,
    SupplierInventorySchema,
    syncSupplierProduct,
    type SupplierProduct,
} from "./lib/markets/import";
import { LeadBatch } from "./lib/markets/offer";
import { saveLeads } from "./lib/markets/leads";
import { Feed, Search, search, ingest, getEntry, indexPhotos, enabled as requireCatalog } from "./lib/markets/catalog";
import { listingIdentity } from "./lib/markets/links";
import {
    AdminAllowlistEntrySchema,
    AdminAllowlistListResponseSchema,
    AdminAllowlistMutationSchema,
    AdminCouponSchema,
    AdminSessionResponseSchema,
    AdminUserProfileSchema,
    AdminDashboardSchema,
    AdminFeedbackListResponseSchema,
    AdminNotificationRequestSchema,
    AppFeedbackSchema,
    AppFeedbackSubmissionSchema,
    AuditLogRecordSchema,
    BoxfoxGeoMetadataSchema,
    BootstrapResponseSchema,
    CampaignMutationSchema,
    CampaignSchema,
    CatalogHomeResponseSchema,
    CatalogHomeSectionSchema,
    CategoryMutationSchema,
    CategorySchema,
    CouponMutationSchema,
    CouponSchema,
    DeleteDuplicateProductsRequestSchema,
    DeviceInstallationRequestSchema,
    DuplicateProductReportSchema,
    FeedbackSummarySchema,
    HomeSettingsMutationSchema,
    HomeSettingsSchema,
    MobileAppConfigMutationSchema,
    MobileAppConfigSchema,
    NotificationPreferenceSchema,
    NotificationPreferenceUpdateSchema,
    NotificationRecordSchema,
    OrderQuoteRequestSchema,
    OrderQuoteResponseSchema,
    OrderSchema,
    OrderStatusMutationSchema,
    OrderStatusSchema,
    PickupOrderRequestSchema,
    ProductMutationSchema,
    ProductReviewSchema,
    QPayCheckoutRequestSchema,
    RefundRequestMutationSchema,
    RefundRequestSchema,
    ReviewModerationSchema,
    ReviewSubmissionSchema,
    searchCatalog,
    SearchConfigResponseSchema,
    SeedJobResultSchema,
    SeedManifestSchema,
    SignedUploadRequestSchema,
    SignedUploadResponseSchema,
    UpsertProfileRequestSchema,
    UpdateAddressesRequestSchema,
    UserProfileSchema,
    UserRoleMutationSchema,
    ManualSaleListQuerySchema,
    ManualSaleMutationSchema,
    ManualSaleSchema,
    SalesAccessMutationSchema,
    SalesSheetSyncResultSchema,
} from "@reflex/contracts";
import type { Campaign, Category, HomeSectionSettings, HomeSettings, Order, Product } from "@reflex/contracts";
import { FieldValue, Filter } from "firebase-admin/firestore";
import * as logger from "firebase-functions/logger";
import type { FastifyInstance, FastifyReply, FastifyRequest } from "fastify";
import { z } from "zod";
import {
    ADMIN_IOS_APP_ID,
    CUSTOMER_IOS_APP_ID,
    REGION,
    getAppConfigDefaults,
    getBootstrapAdminPhones,
    getBootstrapStaffPhones,
    getBoxfoxConfig,
    getBoxfoxWebhookSecret,
    getImageCdnBaseUrl,
    getQPayWebhookSecret,
    getSalesSheetId,
    getSearchIndexName,
} from "./config";
import { auth, db, remoteConfig, storage } from "./firebase";
import sharp from "sharp";
import { createHash, timingSafeEqual } from "node:crypto";
import { isDeepStrictEqual } from "node:util";
import { requireRole, requireViewer } from "./lib/auth";
import { writeAuditLog } from "./lib/audit";
import { acquireJobLease } from "./lib/job-lock";
import { extractImageUrls, findDuplicateProductGroups, findPrimaryImageConflict, primaryImageUrl } from "./lib/catalog-hygiene";
import { HttpError, badRequest, conflict, forbidden, notFound, serviceUnavailable, unauthorized } from "./lib/errors";
import {
    COLLECTIONS,
    CatalogProductSchema,
    OrderItemSnapshotSchema,
    ProductPreorderSchema,
    type CatalogProduct,
    type OrderRecord,
    boxfoxMetadataRef,
    ensureDefaultHomeSettings,
    ensureDefaultMobileSettings,
    homeSettingsRef,
    mapAppFeedback,
    mapAuditLogRecord,
    mapCampaign,
    mapCategory,
    mapHomeSettings,
    mapMobileAppConfig,
    mapNotificationPreferences,
    mapOrder,
    mapProduct,
    mapProductPreorder,
    mapReview,
    mapUserProfile,
    mobileSettingsRef,
    resolveProductStatus,
    sortProductsForAdminList,
    sortProductsForCatalog,
    serverTimestamp,
} from "./lib/firestore";
import { cachedAsync, type AsyncCacheEntry } from "./lib/async-cache";
import {
    couponClaimRef,
    couponRef,
    isCouponLive,
    isCouponSoldOut,
    listCustomerClaims,
    listCustomerCoupons,
    loadRequestedCoupons,
    mapCoupon,
    mapCouponClaim,
    pickBestCoupons,
    couponError,
    couponProblem,
    prepareCouponReservation,
    prepareOrderCouponSettlement,
    priceWithCoupons,
    toPublicCoupon,
} from "./lib/coupons";
import { canRecordSales, manualSaleRef, manualSaleTotal, mapManualSale } from "./lib/manual-sales";
import { syncSalesSheet } from "./lib/sales-sheet";
import { buildFirebaseMediaDownloadUrl, IMAGE_CDN_WIDTHS, imageCdnUrl, type ImageCdnWidth } from "./lib/image-cdn";
import { completeWebhookFingerprint, failWebhookFingerprint, reserveWebhookFingerprint, withIdempotency } from "./lib/idempotency";
import {
    buildBoxfoxHandoffCode,
    buildBoxfoxProductCode,
    buildStructuredBoxfoxOrderMemo,
    canProcessBoxfoxDeliveryJob,
    calcDeliveryRetryAt,
    extractOrderIdFromBoxfoxRow,
    getOrderStatusMessage,
    handoffStatusFromDeliveryStatus,
    nextOrderStatusFromDelivery,
    nextDeliveryFailureState,
    normalizeBoxfoxDeliveryStatus,
    shouldQueueBoxfoxDeliveryJob,
} from "./lib/order-workflows";

function readRequestHeader(headers: Record<string, unknown>, name: string) {
    const value = headers[name];
    if (typeof value === "string") return value.trim();
    if (Array.isArray(value) && typeof value[0] === "string") return value[0].trim();
    return "";
}
import {
    countActiveDeviceInstallations,
    expandUserIdsBySharedPhone,
    createNotification,
    deactivateDeviceInstallation,
    getNotificationPreferences,
    listNotifications,
    markNotificationRead,
    mirrorAdminDeviceInstallationForStaff,
    registerDeviceInstallation,
    sendPushNotification,
    updateNotificationPreferences,
} from "./lib/notifications";
import { createBoxfoxOrder, deleteBoxfoxOrder, fetchBoxfoxGeoMetadata, listBoxfoxOrders } from "./lib/providers/boxfox";
import { QPAY_INVOICE_NOT_FOUND, cancelQPayInvoice, checkQPayInvoice, createQPayInvoice } from "./lib/providers/qpay";
import { getMacroIndicators, getMarketExchangeRates } from "./lib/market-insights";
import { deleteAlgoliaProduct, upsertAlgoliaProduct } from "./lib/search";
import { applySeedManifest } from "./lib/seed";
import { CATALOG_PRODUCTS_FRESH_MS, CATALOG_WARM_HEADER } from "./lib/catalog-warm";
import {
    asBoolean,
    asNumber,
    asString,
    calculateOrderTotals,
    canonicalJsonStringify,
    chargedLineAmounts,
    chooseUnitPrice,
    formatAddress,
    formatBoxfoxAddress,
    hashValue,
    isoTimestamp,
    isEmulatorRuntime,
    isPaymentExpired,
    isSaleLive,
    localPhoneDigits,
    newId,
    normalizeListLimit,
    normalizePhone,
    paymentExpiresAt,
    storageObjectPathFromUrl,
} from "./lib/utils";

const ErrorResponseSchema = z.object({
    error: z.string(),
    code: z.string(),
});

const SuccessResponseSchema = z.object({
    ok: z.literal(true),
});

function isAlreadyExistsError(error: unknown) {
    const code = typeof error === "object" && error && "code" in error
        ? String((error as { code?: unknown }).code)
        : "";
    return code === "6" || code === "already-exists";
}

function isAuthUserNotFoundError(error: unknown) {
    const code = typeof error === "object" && error && "code" in error
        ? String((error as { code?: unknown }).code)
        : "";
    return code === "auth/user-not-found" || code === "user-not-found";
}

async function getAuthUserByPhoneOrNull(normalizedPhone: string) {
    try {
        return await auth.getUserByPhoneNumber(normalizedPhone);
    } catch (error) {
        if (isAuthUserNotFoundError(error)) {
            return null;
        }
        throw error;
    }
}

function customerProductReviewId(userId: string, productId: string) {
    return `review_${hashValue(`${userId}:${productId}`)}`;
}

async function deleteDocumentRefs(refs: FirebaseFirestore.DocumentReference[]) {
    const chunkSize = 450;
    for (let start = 0; start < refs.length; start += chunkSize) {
        const batch = db.batch();
        refs.slice(start, start + chunkSize).forEach((ref) => batch.delete(ref));
        await batch.commit();
    }
}

const DELETED_CUSTOMER_PHONE = "00000000";

function deletedCustomerOrderDataPatch(userId: unknown, status: unknown) {
    const isDeletedCustomer = asString(userId).startsWith("deleted:");
    const isTerminalOrder = status === "delivered" || status === "cancelled";
    if (!isDeletedCustomer || !isTerminalOrder) {
        return {};
    }
    return {
        phone: DELETED_CUSTOMER_PHONE,
        deliveryAddress: null,
        notes: null,
        customerDataDeleted: true,
        customerDataDeletionPending: false,
    };
}

async function anonymizeOrderDocs(docs: FirebaseFirestore.QueryDocumentSnapshot[], userId: string) {
    const deletedUserId = `deleted:${hashValue(userId).slice(0, 16)}`;
    const chunkSize = 450;
    for (let start = 0; start < docs.length; start += chunkSize) {
        const batch = db.batch();
        docs.slice(start, start + chunkSize).forEach((doc) => {
            const status = asString(doc.get("status"), "pending");
            const terminalDataPatch = deletedCustomerOrderDataPatch(deletedUserId, status);
            batch.set(doc.ref, {
                userId: deletedUserId,
                accountDeletedAt: serverTimestamp(),
                customerDataDeletionPending: status !== "delivered" && status !== "cancelled",
                ...terminalDataPatch,
                updatedAt: serverTimestamp(),
            }, { merge: true });
        });
        await batch.commit();
    }
}

// Settle every non-terminal order before anonymization. Paid orders keep
// flowing (they are scrubbed by deletedCustomerOrderDataPatch once they reach
// a terminal status); everything unpaid is cancelled — regardless of payment
// provider or an already-expired paymentStatus — because the account is going
// away and nobody can ever pay it. Only terminal orders get their phone and
// address scrubbed, so any order left non-terminal here would keep PII
// forever.
function needsSettlementBeforeDeletion(doc: FirebaseFirestore.QueryDocumentSnapshot) {
    const { status, paymentStatus } = doc.data();
    return status !== "delivered" && status !== "cancelled"
        && paymentStatus !== "paid" && paymentStatus !== "refunded";
}

async function settleOrdersBeforeAccountDeletion(docs: FirebaseFirestore.QueryDocumentSnapshot[]) {
    for (const doc of docs) {
        if (!needsSettlementBeforeDeletion(doc)) continue;
        const data = doc.data();

        const session = data.paymentSession as Record<string, unknown> | undefined;
        if (asString(data.paymentMethod) === "qpay" && asString(session?.invoiceId)) {
            await closeUnpaidQPayOrder(doc.id, {
                actorUid: asString(data.userId),
                reason: "account_deleted",
                missingInvoiceIsClosed: true,
            });
        } else {
            await expireUnpaidOrder(doc.id);
        }
    }
}

async function deleteCustomerAccountData(userId: string) {
    const [
        deviceInstallationsSnapshot,
        notificationPreferencesRef,
        feedbackSnapshot,
        reviewsSnapshot,
        ordersSnapshot,
        stockAlertsSnapshot,
        couponClaimsSnapshot,
    ] = await Promise.all([
        db.collection(COLLECTIONS.deviceInstallations).where("userId", "==", userId).get(),
        Promise.resolve(db.collection(COLLECTIONS.notificationPreferences).doc(userId)),
        db.collection(COLLECTIONS.feedback).where("userId", "==", userId).get(),
        db.collection(COLLECTIONS.reviews).where("userId", "==", userId).get(),
        db.collection(COLLECTIONS.orders).where("userId", "==", userId).get(),
        db.collection(COLLECTIONS.stockAlerts).where("userId", "==", userId).get(),
        db.collection(COLLECTIONS.couponClaims).where("userId", "==", userId).get(),
    ]);

    await settleOrdersBeforeAccountDeletion(ordersSnapshot.docs);
    // Re-read after settling: expiring/cancelling above changes order status,
    // and anonymization scrubs contact data only from terminal orders. The
    // stale pre-settle docs would keep phone/address on just-cancelled orders.
    const settledOrdersSnapshot = await db.collection(COLLECTIONS.orders).where("userId", "==", userId).get();
    // QPay can report a payment below the order total. In that case the
    // order stays open and must remain linked to the customer for resolution.
    if (settledOrdersSnapshot.docs.some(needsSettlementBeforeDeletion)) {
        conflict("order_settlement_pending", "An unpaid order still needs to be settled before account deletion");
    }
    await anonymizeOrderDocs(settledOrdersSnapshot.docs, userId);
    // Stop both sources before sweeping the inbox. Concurrent writers re-read
    // the order or alert transactionally and cannot recreate notices afterwards.
    await deleteDocumentRefs(stockAlertsSnapshot.docs.map(doc => doc.ref));
    const notificationsSnapshot = await db.collection(COLLECTIONS.notifications).where("userId", "==", userId).get();
    await deleteDocumentRefs([
        db.collection(COLLECTIONS.users).doc(userId),
        notificationPreferencesRef,
        ...deviceInstallationsSnapshot.docs.map((doc) => doc.ref),
        ...notificationsSnapshot.docs.map((doc) => doc.ref),
        ...feedbackSnapshot.docs.map((doc) => doc.ref),
        ...reviewsSnapshot.docs.map((doc) => doc.ref),
        ...couponClaimsSnapshot.docs.map((doc) => doc.ref),
    ]);

    // Deleted reviews change the aggregates; recompute so product docs don't
    // keep ratings that no longer have visible reviews behind them.
    const reviewedProductIds = new Set(
        reviewsSnapshot.docs
            .map((doc) => asString(doc.get("productId")))
            .filter((productId) => productId.length > 0),
    );
    for (const productId of reviewedProductIds) {
        await recomputeProductRatingAggregate(productId);
    }
}

const SearchConfigSchema = SearchConfigResponseSchema;
// v2 home config: the two-state home screen's hero campaign card and the
// full-screen takeover. Stored on the appSettings/home doc (as homeCampaign /
// homeTakeover) and served on the customer home payload as campaign/takeover.
// Kept local (not in @reflex/contracts) so the backend can ship first.
// v2.2: videoUrl is key-optional on the way in (defaults to null) but always
// serialized in responses, and configs stored before the field existed still
// parse. Same URL validation as imageUrl.
const HomeCampaignConfigSchema = z.object({
    title: z.string().min(1),
    kicker: z.string().min(1).nullable(),
    imageUrl: z.string().url(),
    videoUrl: z.string().url().nullable().default(null),
    deepLink: z.string().min(1).nullable(),
});
const HomeTakeoverConfigSchema = z.object({
    active: z.boolean(),
    title: z.string().min(1),
    subtitle: z.string().min(1).nullable(),
    imageUrl: z.string().url(),
    videoUrl: z.string().url().nullable().default(null),
    deepLink: z.string().min(1).nullable(),
    endsAt: z.string().datetime({ offset: true }).nullable(),
});
// v2.3 live announcement: a backend switch that points customers at a
// Facebook Live stream (small home button, not a takeover). The url may stay
// stored while the switch is off, but it must be a valid https link whenever
// the announcement is active.
const HomeLiveConfigSchema = z.object({
    active: z.boolean(),
    url: z.string(),
    title: z.string().min(1).nullable().default(null),
}).superRefine((value, ctx) => {
    if (!value.active) {
        return;
    }
    if (!z.string().url().safeParse(value.url).success || !value.url.startsWith("https://")) {
        ctx.addIssue({
            code: z.ZodIssueCode.custom,
            path: ["url"],
            message: "url must be a valid https URL while live is active",
        });
    }
});
type HomeLiveConfig = z.infer<typeof HomeLiveConfigSchema>;
const HomeConfigSchema = z.object({
    campaign: HomeCampaignConfigSchema.nullable(),
    takeover: HomeTakeoverConfigSchema.nullable(),
    // Default null so responses always carry the key even for configs saved
    // before the field existed.
    live: HomeLiveConfigSchema.nullable().default(null),
});
// PUT body: `live` is key-optional so admin apps shipped before the field
// existed don't wipe a stored live config by omitting the key.
const HomeConfigMutationSchema = HomeConfigSchema.extend({
    live: HomeLiveConfigSchema.nullable().optional(),
});
type HomeTakeoverConfig = z.infer<typeof HomeTakeoverConfigSchema>;

// v2.3: the admin product routes accept the preorder ETA window on top of the
// shared mutation schema. Key absent on update = unchanged (merge write),
// explicit null = cleared, mirroring videoUrl. The same rule holds for
// salePrice (null ends the sale), categoryId and externalUrl, and for the
// category `icon`.
const AdminProductMutationSchema = ProductMutationSchema.extend({
    preorder: ProductPreorderSchema.nullable().optional(),
});

// `expectedStock` (update only, never stored) is the stock the admin form
// loaded. When sent, the save applies the form's change on top of live stock
// (see rebaseStockOnLive); without it the stock map is written as sent.
const editorVersion = { expectedUpdatedAt: z.string().datetime().optional() };
const AdminProductUpdateSchema = AdminProductMutationSchema.extend({
    ...editorVersion,
    expectedStock: ProductMutationSchema.shape.stock.removeDefault().optional(),
});

// v2.3: orders serialize the per-item preorder snapshot on every order read.
const OrderResponseSchema = OrderSchema.extend({
    items: z.array(OrderItemSnapshotSchema),
});

const AdminOrderStatusSchema = OrderStatusMutationSchema.extend({
    expected: OrderSchema.pick({ status: true, paymentStatus: true }).optional(),
});
type ExpectedOrder = z.infer<typeof AdminOrderStatusSchema>["expected"];

function checkOrderVersion(expected: ExpectedOrder, data: Record<string, unknown>) {
    if (expected && (asString(data.status, "pending") !== expected.status
        || asString(data.paymentStatus, "pending") !== expected.paymentStatus)) {
        conflict("order_changed", "Order or payment changed. Refresh before updating the order");
    }
}

const AdminCampaignUpdateSchema = CampaignMutationSchema.extend(editorVersion);
// Category PUT doubles as "create with a custom id" in the admin app.
// `createOnly: true` (never stored) makes that create fail with 409 instead of
// overwriting an existing category with the same id.
const AdminCategoryUpsertSchema = CategoryMutationSchema.extend({
    ...editorVersion,
    createOnly: z.boolean().optional(),
});

// Parse the raw appSettings/home doc fields; invalid or missing config reads
// as null instead of failing the whole home payload.
function mapHomeConfig(raw: Record<string, unknown>): z.infer<typeof HomeConfigSchema> {
    const campaign = HomeCampaignConfigSchema.safeParse(raw.homeCampaign);
    const takeover = HomeTakeoverConfigSchema.safeParse(raw.homeTakeover);
    const live = HomeLiveConfigSchema.safeParse(raw.homeLive);
    return {
        campaign: campaign.success ? campaign.data : null,
        takeover: takeover.success ? takeover.data : null,
        live: live.success ? live.data : null,
    };
}

// Customers only see a takeover while it is switched on and not expired. The
// raw value stays in the cached payload/snapshot so expiry is evaluated per
// request instead of being frozen at build time.
function publicHomeTakeover(takeover: HomeTakeoverConfig | null | undefined): HomeTakeoverConfig | null {
    if (!takeover?.active) {
        return null;
    }
    if (takeover.endsAt != null) {
        const endsAtMs = Date.parse(takeover.endsAt);
        if (!Number.isFinite(endsAtMs) || endsAtMs <= Date.now()) {
            return null;
        }
    }
    return takeover;
}

// Customers only see the live announcement while it is switched on. Like the
// takeover, the raw value stays in the cached payload/snapshot and the check
// runs per request.
function publicHomeLive(live: HomeLiveConfig | null | undefined): HomeLiveConfig | null {
    return live?.active ? live : null;
}

// v2 catalog DTOs: same shapes as the shared contracts, but every embedded
// product uses CatalogProductSchema so the rating aggregate fields survive
// response serialization (and snapshot re-parsing) instead of being stripped.
const CatalogHomeSectionWithRatingsSchema = CatalogHomeSectionSchema.extend({
    products: z.array(CatalogProductSchema).default([]),
});
const CatalogHomeWithRatingsResponseSchema = CatalogHomeResponseSchema.extend({
    featuredProducts: z.array(CatalogProductSchema),
    newArrivals: z.array(CatalogProductSchema),
    saleProducts: z.array(CatalogProductSchema),
    homeSections: z.array(CatalogHomeSectionWithRatingsSchema).default([]),
    // Default null so home snapshots persisted before these fields existed
    // still parse.
    campaign: HomeCampaignConfigSchema.nullable().default(null),
    takeover: HomeTakeoverConfigSchema.nullable().default(null),
    live: HomeLiveConfigSchema.nullable().default(null),
});
type AdminDashboard = z.infer<typeof AdminDashboardSchema>;
type CatalogHomePayload = z.infer<typeof CatalogHomeWithRatingsResponseSchema>;
type SearchConfig = z.infer<typeof SearchConfigResponseSchema>;
const BooleanQueryFlagSchema = z.preprocess((value) => {
    if (value === undefined) {
        return undefined;
    }
    if (typeof value === "boolean") {
        return value;
    }
    if (typeof value === "number") {
        if (value === 1) return true;
        if (value === 0) return false;
        return value;
    }
    if (typeof value === "string") {
        const normalized = value.trim().toLowerCase();
        if (normalized === "true" || normalized === "1") return true;
        if (normalized === "false" || normalized === "0") return false;
    }
    return value;
}, z.boolean().optional());
const AdminCollectionListQuerySchema = z.object({
    limit: z.coerce.number().int().min(1).max(500).optional(),
});
const OrderListQuerySchema = z.object({
    archived: BooleanQueryFlagSchema,
});
const AdminFeedbackQuerySchema = z.object({
    type: z.enum(["bug", "nps", "feature_request", "general"]).optional(),
    userId: z.string().min(1).optional(),
    limit: z.coerce.number().int().min(1).max(200).default(100),
});

/**
 * Run `worker` over `items` with a fixed in-flight concurrency. We use this
 * instead of `Promise.all` over the full catalog because each per-product
 * image-rewrite buffers Cloud Storage metadata responses, and a fan-out of
 * hundreds of parallel calls was OOM-killing the function (256 MiB default).
 */
async function mapWithConcurrency<T, R>(
    items: ReadonlyArray<T>,
    concurrency: number,
    worker: (item: T, index: number) => Promise<R>,
): Promise<R[]> {
    const limit = Math.max(1, concurrency);
    const result: R[] = new Array(items.length);
    let cursor = 0;

    const runners = Array.from({ length: Math.min(limit, items.length) }, async () => {
        while (true) {
            const i = cursor++;
            if (i >= items.length) return;
            result[i] = await worker(items[i], i);
        }
    });

    await Promise.all(runners);
    return result;
}

const CATALOG_IMAGE_REWRITE_CONCURRENCY = 6;

// The scheduled full list uses a longer TTL. Admin mutations invalidate
// all these caches on the instance handling the write.
const HOME_PAYLOAD_CACHE_TTL_MS = 60_000;
// In-memory stale window stays short so a warm instance that missed an
// invalidation can't serve hours-old home data. Long-tail cold starts are
// covered by the Firestore snapshot below, which keeps a 6h window on purpose.
const HOME_PAYLOAD_CACHE_STALE_MS = 10 * 60_000;
const HOME_PAYLOAD_SNAPSHOT_DOC_ID = "catalogHomeSnapshot";
const HOME_PAYLOAD_SNAPSHOT_TTL_MS = 60_000;
const HOME_PAYLOAD_SNAPSHOT_STALE_MS = 6 * 60 * 60_000;
const ADMIN_DASHBOARD_CACHE_TTL_MS = 15_000;
const ADMIN_DASHBOARD_CACHE_STALE_MS = 60_000;
const PUBLIC_CATALOG_DEFAULT_LIMIT = 80;
const PUBLIC_CATALOG_MAX_LIMIT = 500;
// Keep the shipped iOS startup payload small. Full shop still loads from
// /v1/catalog/products after the home screen can paint.
const PUBLIC_CATALOG_HOME_PRODUCT_LIMIT = 48;
const PUBLIC_CATALOG_LEGACY_CLIENT_LIMIT = 80;
const catalogCache = new Map<string, AsyncCacheEntry<ReturnType<typeof mapProduct>[]>>();
const catalogCategoryCache = new Map<string, AsyncCacheEntry<Category[]>>();
const catalogCampaignCache = new Map<string, AsyncCacheEntry<Campaign[]>>();
const catalogProductDetailCache = new Map<string, AsyncCacheEntry<CatalogProduct>>();
// Per-product similar-products memo; derived from the cached catalog list, so
// it is cleared together with it in `invalidateCatalogCache()`.
const similarProductsCache = new Map<string, AsyncCacheEntry<CatalogProduct[]>>();

// Separate cache for the assembled /v1/catalog/home payload. Same TTL as the
// product list since it embeds derived product data.
const homePayloadCache = new Map<string, AsyncCacheEntry<CatalogHomePayload>>();
const searchConfigCache = new Map<string, AsyncCacheEntry<SearchConfig>>();
const adminDashboardCache = new Map<string, AsyncCacheEntry<AdminDashboard>>();
const publicMediaUrlTokenCache = new Map<string, string>();
const publicThumbnailExistenceCache = new Map<string, boolean>();
const publicThumbnailGenerationCache = new Map<string, Promise<string>>();
let homePayloadSnapshotRefreshPromise: Promise<CatalogHomePayload> | null = null;

export function invalidateCatalogCache() {
    catalogCache.clear();
    catalogCategoryCache.clear();
    catalogCampaignCache.clear();
    catalogProductDetailCache.clear();
    similarProductsCache.clear();
    homePayloadCache.clear();
    searchConfigCache.clear();
    adminDashboardCache.clear();
    publicMediaUrlTokenCache.clear();
    publicThumbnailExistenceCache.clear();
    publicThumbnailGenerationCache.clear();
}

// Admin content mutations must clear the in-memory caches AND drop the
// persisted home snapshot: `readHomePayloadSnapshot` otherwise keeps serving
// the pre-edit payload for its fresh/stale window even on the instance that
// just handled the edit. Order/stock paths keep using the sync
// `invalidateCatalogCache` on purpose; their home staleness is bounded by the
// warmCatalogHome job.
async function invalidateCatalogContent() {
    invalidateCatalogCache();
    try {
        await homePayloadSnapshotRef().delete();
    } catch (error) {
        logger.warn("catalog.home.snapshot_invalidate_failed", {
            error: error instanceof Error ? error.message : String(error),
        });
    }
}

function invalidateSearchConfigCache() {
    searchConfigCache.clear();
}

function invalidateAdminDashboardCache() {
    adminDashboardCache.clear();
}

function uniqueProducts<T extends Product>(products: T[]) {
    const seen = new Set<string>();
    return products.filter((product) => {
        if (seen.has(product.id)) return false;
        seen.add(product.id);
        return true;
    });
}

function productsExcluding<T extends Product>(products: T[], excludedProducts: Product[]) {
    const excludedIds = new Set(excludedProducts.map((product) => product.id));
    return uniqueProducts(products).filter((product) => !excludedIds.has(product.id));
}

const SPECIAL_CATEGORIES: Category[] = [
    {
        id: "sale",
        name: "Хямдрал",
        icon: "tag.fill",
        imageUrl: null,
        sortOrder: -20,
        createdAt: "2026-01-01T00:00:00.000Z",
        updatedAt: "2026-01-01T00:00:00.000Z",
    },
    {
        id: "new-arrivals",
        name: "Шинэ ирсэн",
        icon: "sparkles",
        imageUrl: null,
        sortOrder: -10,
        createdAt: "2026-01-01T00:00:00.000Z",
        updatedAt: "2026-01-01T00:00:00.000Z",
    },
];

const EXCLUDED_HOME_AUTO_CATEGORY_IDS = new Set([
    "өсгийтэй-ардаа-задгай-сандал",
    "өсгийтэй-задгай-сандал",
]);

const CATEGORY_ID_ALIASES = new Map([
    ["өсгийтэй-задгай-сандал", "өсгийтэй-ардаа-задгай-сандал"],
]);

function canonicalCatalogCategoryId(categoryId: string | null | undefined) {
    if (!categoryId) {
        return categoryId;
    }
    return CATEGORY_ID_ALIASES.get(categoryId) ?? categoryId;
}

function rawCategoryIdsForCatalogFilter(categoryId: string | null | undefined) {
    const canonicalCategoryId = canonicalCatalogCategoryId(categoryId);
    if (!canonicalCategoryId) {
        return [];
    }

    const ids = new Set([canonicalCategoryId]);
    for (const [alias, target] of CATEGORY_ID_ALIASES.entries()) {
        if (target === canonicalCategoryId) {
            ids.add(alias);
        }
    }
    return Array.from(ids);
}

function rawCategoryIdsForDeletedCategory(categoryId: string) {
    const ids = new Set([categoryId]);
    for (const [alias, target] of CATEGORY_ID_ALIASES.entries()) {
        if (target === categoryId) {
            ids.add(alias);
        }
    }
    return Array.from(ids);
}

function productsMatchingCatalogCategory<T extends Product>(products: T[], categoryId: string | null | undefined) {
    const canonicalCategoryId = canonicalCatalogCategoryId(categoryId);
    if (!canonicalCategoryId) {
        return [];
    }
    return products.filter((product) => canonicalCatalogCategoryId(product.categoryId) === canonicalCategoryId);
}

function normalizeCatalogCategories(categories: Category[]) {
    const normalized = categories
        .filter((category) => category.id !== "өсгийтэй-задгай-сандал")
        .map((category) => {
            if (category.id !== "өсгийтэй-ардаа-задгай-сандал") {
                return category;
            }
            return {
                ...category,
                name: "Өсгийтэй ардаа задгай сандал",
                icon: category.icon ?? "figure.dance",
            };
        });

    const categoryById = new Map<string, Category>();
    for (const category of [...SPECIAL_CATEGORIES, ...normalized]) {
        categoryById.set(category.id, category);
    }

    return Array.from(categoryById.values()).sort((left, right) => {
        if (left.sortOrder !== right.sortOrder) return left.sortOrder - right.sortOrder;
        return left.name.localeCompare(right.name);
    });
}

function defaultHomeSectionSettings(
    homeSettings: HomeSettings,
    categories: Category[],
    products: Product[],
): HomeSectionSettings[] {
    const productCountByCategory = new Map<string, number>();
    for (const product of products) {
        if (!product.categoryId) continue;
        productCountByCategory.set(product.categoryId, (productCountByCategory.get(product.categoryId) ?? 0) + 1);
    }

    const sections: HomeSectionSettings[] = [
        {
            id: "featured",
            title: homeSettings.featuredHeader || "Трэнд",
            kind: "featured",
            productIds: homeSettings.featuredProductIds,
            categoryId: null,
            linkMode: homeSettings.featuredCustomCategoryId ? "category" : "all",
            linkCategoryId: homeSettings.featuredCustomCategoryId ?? null,
            layout: "showcase",
            isVisible: homeSettings.showFeaturedSection,
            sortOrder: 0,
        },
        {
            id: "recently-viewed",
            title: "Сүүлд үзсэн",
            kind: "recently_viewed",
            productIds: [],
            categoryId: null,
            linkMode: "all",
            linkCategoryId: null,
            layout: "horizontal",
            isVisible: homeSettings.showRecentlyViewedSection,
            sortOrder: 10,
        },
        {
            id: "new-arrivals",
            title: "Шинэ нэмэгдсэн",
            kind: "new_arrivals",
            productIds: [],
            categoryId: null,
            linkMode: "new_arrivals",
            linkCategoryId: null,
            layout: "horizontal",
            isVisible: homeSettings.showNewArrivalsSection,
            sortOrder: 20,
        },
        {
            id: "sale",
            title: "Хямдрал",
            kind: "sale",
            productIds: [],
            categoryId: null,
            linkMode: "sale",
            linkCategoryId: null,
            layout: "showcase",
            isVisible: homeSettings.showSaleSection,
            sortOrder: 30,
        },
        {
            id: "recommended",
            title: "Санал болгох",
            kind: "recommended",
            productIds: [],
            categoryId: null,
            linkMode: "all",
            linkCategoryId: null,
            layout: "horizontal",
            isVisible: true,
            sortOrder: 40,
        },
    ];

    const categorySections = categories
        .filter((category) => !["all", "new-arrivals", "sale"].includes(category.id))
        .filter((category) => !EXCLUDED_HOME_AUTO_CATEGORY_IDS.has(category.id))
        .filter((category) => (productCountByCategory.get(category.id) ?? 0) >= 3)
        .slice(0, 5)
        .map((category, index): HomeSectionSettings => ({
            id: `category-${category.id}`.slice(0, 128),
            title: category.name,
            kind: "category",
            productIds: [],
            categoryId: category.id,
            linkMode: "category",
            linkCategoryId: category.id,
            layout: index % 2 === 0 ? "showcase" : "horizontal",
            isVisible: true,
            sortOrder: 50 + index * 10,
        }));

    return [...sections, ...categorySections].slice(0, 10);
}

function resolveHomeSections(
    homeSettings: HomeSettings,
    categories: Category[],
    products: CatalogProduct[],
    featuredProducts: CatalogProduct[],
    newArrivals: CatalogProduct[],
    saleProducts: CatalogProduct[],
) {
    const settings = (homeSettings.homeSections.length > 0
        ? homeSettings.homeSections
        : defaultHomeSectionSettings(homeSettings, categories, products))
        .filter((section) => section.isVisible)
        .sort((lhs, rhs) => lhs.sortOrder - rhs.sortOrder);
    const productById = new Map(products.map((product) => [product.id, product]));
    const recommendedProducts = productsExcluding([
        ...featuredProducts,
        ...saleProducts,
        ...products,
    ], newArrivals).slice(0, 10);

    return settings.flatMap((section) => {
        const limit = section.layout === "showcase" ? 4 : 10;
        let sectionProducts: CatalogProduct[] = [];

        switch (section.kind) {
        case "featured":
            sectionProducts = featuredProducts;
            break;
        case "new_arrivals":
            sectionProducts = newArrivals;
            break;
        case "sale":
            sectionProducts = saleProducts;
            break;
        case "recommended":
            sectionProducts = recommendedProducts;
            break;
        case "category":
            sectionProducts = productsMatchingCatalogCategory(products, section.categoryId);
            break;
        case "manual":
            sectionProducts = section.productIds
                .map((productId) => productById.get(productId))
                .filter((product): product is CatalogProduct => Boolean(product));
            if (sectionProducts.length === 0 && section.categoryId) {
                sectionProducts = productsMatchingCatalogCategory(products, section.categoryId);
            }
            break;
        case "recently_viewed":
            sectionProducts = [];
            break;
        }

        const resolvedProducts = uniqueProducts(sectionProducts).slice(0, limit);
        if (section.kind !== "recently_viewed" && resolvedProducts.length === 0) {
            return [];
        }
        return [{
            ...section,
            products: resolvedProducts,
        }];
    }).slice(0, 10);
}

function applyPublicCatalogLimit<T>(products: T[], limit?: number) {
    return products.slice(0, normalizeListLimit(
        limit,
        PUBLIC_CATALOG_DEFAULT_LIMIT,
        PUBLIC_CATALOG_MAX_LIMIT,
    ));
}

function publicCatalogClientLimit(limit?: number) {
    if (limit == null || limit === PUBLIC_CATALOG_LEGACY_CLIENT_LIMIT) {
        return PUBLIC_CATALOG_MAX_LIMIT;
    }
    return limit;
}

function isPublicCatalogCampaign(campaign: Campaign) {
    const id = campaign.id.trim().toLowerCase();
    return campaign.isActive
        && !id.startsWith("dummy-")
        && !id.startsWith("sample-")
        && !id.startsWith("placeholder-");
}

function publicHomeSettings(homeSettings: HomeSettings, campaigns: Campaign[]): HomeSettings {
    const campaignIds = new Set(campaigns.map((campaign) => campaign.id));
    return {
        ...homeSettings,
        featuredHeroCampaignId: homeSettings.featuredHeroCampaignId && campaignIds.has(homeSettings.featuredHeroCampaignId)
            ? homeSettings.featuredHeroCampaignId
            : null,
    };
}

// `waitForRefresh` is set only for the warm job's requests (see lib/catalog-warm.ts).
async function listPublicCatalogProducts(
    categoryId?: string,
    limit?: number,
    { waitForRefresh = false }: { waitForRefresh?: boolean } = {},
) {
    const normalizedLimit = normalizeListLimit(
        limit,
        PUBLIC_CATALOG_DEFAULT_LIMIT,
        PUBLIC_CATALOG_MAX_LIMIT,
    );
    const normalizedCategoryId = canonicalCatalogCategoryId(categoryId) || undefined;
    const cacheKey = normalizedCategoryId ? `category:${normalizedCategoryId}:${normalizedLimit}` : `__all__:${normalizedLimit}`;
    const fullList = !normalizedCategoryId && normalizedLimit === PUBLIC_CATALOG_MAX_LIMIT;
    return cachedAsync(
        catalogCache,
        cacheKey,
        () => listPublicCatalogProductsUncached(normalizedCategoryId, normalizedLimit),
        "catalog.products.stale_refresh_failed",
        { ttlMs: fullList ? CATALOG_PRODUCTS_FRESH_MS : undefined, waitForRefresh },
    );
}

async function listPublicCatalogCategories(waitForRefresh = false) {
    return cachedAsync(
        catalogCategoryCache,
        "__categories__",
        async () => {
            const snapshot = await db.collection(COLLECTIONS.categories).orderBy("sortOrder", "asc").get();
            return normalizeCatalogCategories(snapshot.docs.map((doc) => mapCategory(doc.id, doc.data() || {})));
        },
        "catalog.categories.stale_refresh_failed",
        { waitForRefresh },
    );
}

async function listPublicCatalogCampaigns() {
    return cachedAsync(
        catalogCampaignCache,
        "__campaigns__",
        async () => {
            const snapshot = await db.collection(COLLECTIONS.campaigns)
                .where("isActive", "==", true)
                .orderBy("sortOrder", "asc")
                .get();
            return snapshot.docs
                .map((doc) => mapCampaign(doc.id, doc.data() || {}))
                .filter(isPublicCatalogCampaign);
        },
        "catalog.campaigns.stale_refresh_failed",
    );
}

async function getPublicCatalogProduct(productId: string) {
    return cachedAsync(
        catalogProductDetailCache,
        productId,
        async () => {
            const snapshot = await db.collection(COLLECTIONS.products).doc(productId).get();
            if (!snapshot.exists) {
                notFound("Product not found");
            }
            const product = await ensureDirectProductImageUrls(mapProduct(snapshot.id, snapshot.data() || {}));
            if (product.status !== "active") {
                notFound("Product not found");
            }
            return product;
        },
        "catalog.product_detail.stale_refresh_failed",
    );
}

const SIMILAR_PRODUCTS_LIMIT = 8;
const SIMILAR_PRODUCTS_PRICE_BAND = 0.3;

function isProductOnSale(product: Pick<CatalogProduct, "price" | "salePrice" | "saleEndsAt">) {
    return isSaleLive(product);
}

/**
 * Public view of a product's sale: once saleEndsAt has passed, salePrice and
 * saleEndsAt read as null, so old apps stop showing the sale price that
 * checkout no longer charges. saleEndsAt is only shown while the sale is on.
 * Runs per request because catalog caches and the home snapshot outlive it.
 */
function withLiveSale<T extends Pick<CatalogProduct, "price" | "salePrice" | "saleEndsAt">>(product: T): T {
    if (product.saleEndsAt == null || isProductOnSale(product)) {
        return product;
    }
    return { ...product, salePrice: null, saleEndsAt: null };
}

function productEffectivePrice(product: Pick<CatalogProduct, "price" | "salePrice" | "saleEndsAt">) {
    return isProductOnSale(product) ? product.salePrice as number : product.price;
}

function productHasAnyStock(product: Pick<CatalogProduct, "stock">) {
    return Object.values(product.stock).some((quantity) => quantity > 0);
}

// Content-based similarity over catalog DTOs: same category +2, price within
// 30% +1, shared size +0.5, on sale +0.25. Ties break newest-first.
function similarProductScore(target: CatalogProduct, candidate: CatalogProduct) {
    let score = 0;
    if (
        target.categoryId
        && canonicalCatalogCategoryId(candidate.categoryId) === canonicalCatalogCategoryId(target.categoryId)
    ) {
        score += 2;
    }
    const targetPrice = productEffectivePrice(target);
    if (targetPrice > 0 && Math.abs(productEffectivePrice(candidate) - targetPrice) <= targetPrice * SIMILAR_PRODUCTS_PRICE_BAND) {
        score += 1;
    }
    if (candidate.sizes.some((size) => target.sizes.includes(size))) {
        score += 0.5;
    }
    if (isProductOnSale(candidate)) {
        score += 0.25;
    }
    return score;
}

// Scores over the already-cached catalog list (no extra Firestore reads for
// warm instances) and memoizes per productId until the catalog is invalidated.
async function listSimilarCatalogProducts(productId: string) {
    return cachedAsync(
        similarProductsCache,
        productId,
        async () => {
            const products = await listPublicCatalogProducts(undefined, PUBLIC_CATALOG_MAX_LIMIT);
            // Fall back to the detail lookup for active products the capped
            // list misses; it throws the same 404 for unknown ids.
            const target = products.find((product) => product.id === productId)
                ?? await getPublicCatalogProduct(productId);
            return products
                .filter((candidate) => candidate.id !== target.id && productHasAnyStock(candidate))
                .map((candidate) => ({ candidate, score: similarProductScore(target, candidate) }))
                .sort((left, right) => {
                    if (left.score !== right.score) {
                        return right.score - left.score;
                    }
                    const createdAtDifference = Date.parse(right.candidate.createdAt) - Date.parse(left.candidate.createdAt);
                    if (createdAtDifference !== 0) {
                        return createdAtDifference;
                    }
                    return left.candidate.id.localeCompare(right.candidate.id);
                })
                .slice(0, SIMILAR_PRODUCTS_LIMIT)
                .map((entry) => entry.candidate);
        },
        "catalog.similar_products.stale_refresh_failed",
    );
}

// Recompute a product's approved-review aggregate and stamp `ratingAvg`
// (1 decimal, null when unreviewed) and `ratingCount` onto the product doc,
// then drop the catalog caches AND the persisted home snapshot so DTOs and
// the home payload pick the new values up.
async function recomputeProductRatingAggregate(productId: string) {
    const productRef = db.collection(COLLECTIONS.products).doc(productId);
    const snapshot = await db.collection(COLLECTIONS.reviews)
        .where("productId", "==", productId)
        .where("status", "==", "approved")
        .get();
    const ratings = snapshot.docs.map((doc) => asNumber(doc.get("rating")));
    const ratingCount = ratings.length;
    const ratingAvg = ratingCount > 0
        ? Math.round((ratings.reduce((sum, rating) => sum + rating, 0) / ratingCount) * 10) / 10
        : null;

    // Reviews can outlive their product (moderation after a product delete,
    // account-deletion recomputes), and a merge-set on a missing doc would
    // resurrect it as a ghost product. The exists check and the write happen
    // in one transaction so a concurrent delete can't slip between them.
    const didWrite = await db.runTransaction(async (transaction) => {
        const productSnapshot = await transaction.get(productRef);
        if (!productSnapshot.exists) {
            return false;
        }
        transaction.set(productRef, {
            ratingAvg,
            ratingCount,
            updatedAt: serverTimestamp(),
        }, { merge: true });
        return true;
    });
    if (!didWrite) {
        return;
    }
    // Full content invalidation, not just the in-memory caches: the persisted
    // home snapshot embeds rating aggregates and would otherwise keep serving
    // stale ones for its stale window.
    await invalidateCatalogContent();
}

function mapPublicCatalogProduct(snapshot: FirebaseFirestore.DocumentSnapshot): CatalogProduct | null {
    const raw = snapshot.data();
    if (!raw || resolveProductStatus(raw) !== "active") {
        return null;
    }
    try {
        return mapProduct(snapshot.id, raw);
    } catch (error) {
        logger.warn("catalog.products.invalid_product", {
            productId: snapshot.id,
            error: error instanceof Error ? error.message : String(error),
        });
        return null;
    }
}

async function listPublicCatalogProductsUncached(categoryId?: string, limit?: number) {
    const mediaUrlTokenCache = publicMediaUrlTokenCache;
    const thumbnailExistenceCache = publicThumbnailExistenceCache;
    const isSpecialCategory = categoryId === "sale" || categoryId === "new-arrivals";
    const rawCategoryIds = isSpecialCategory ? [] : rawCategoryIdsForCatalogFilter(categoryId);
    const canonicalCategoryId = canonicalCatalogCategoryId(categoryId);

    const queryLimit = isSpecialCategory
        ? PUBLIC_CATALOG_MAX_LIMIT
        : normalizeListLimit(limit, PUBLIC_CATALOG_DEFAULT_LIMIT, PUBLIC_CATALOG_MAX_LIMIT);

    const matchesCategory = (product: CatalogProduct) => {
        switch (categoryId) {
        case undefined:
        case "":
            return true;
        case "sale":
            return isProductOnSale(product);
        case "new-arrivals":
            return product.isNewArrival;
        default:
            return canonicalCatalogCategoryId(product.categoryId) === canonicalCategoryId;
        }
    };

    // Resolve image URLs for one product but never throw — a single broken doc
    // must not blow up the whole catalog response.
    const safeEnsureDirectProductImageUrls = async (
        rawProduct: ReturnType<typeof mapProduct>,
        productDocId: string,
    ) => {
        try {
            return await ensureDirectProductImageUrls(
                rawProduct,
                mediaUrlTokenCache,
                thumbnailExistenceCache,
            );
        } catch (error) {
            logger.error("catalog.products.image_url_rewrite_failed", {
                productId: productDocId,
                error: error instanceof Error ? error.message : String(error),
            });
            return rawProduct;
        }
    };

    // Legacy products can have any combination of these three active flags.
    // Retain the per-flag limits for short lists and categories.
    const buildIndexedQuery = (
        statusField: "status" | "active" | "isActive",
        statusValue: string | boolean,
        rawCategoryId?: string,
    ): FirebaseFirestore.Query => {
        let query: FirebaseFirestore.Query = db.collection(COLLECTIONS.products)
            .where(statusField, "==", statusValue);
        if (rawCategoryId) {
            query = query.where("categoryId", "==", rawCategoryId);
        }
        return query
            .orderBy("sortOrder", "asc")
            .limit(queryLimit);
    };

    try {
        const tQueryStart = Date.now();
        const categoryFilterIds = rawCategoryIds.length > 0 ? rawCategoryIds : [undefined];
        const statusFilters: Array<{ field: "status" | "active" | "isActive"; value: string | boolean }> = [
            { field: "status", value: "active" },
            { field: "active", value: true },
            { field: "isActive", value: true },
        ];
        async function loadCandidates() {
            // One OR query bills a product only once even if all flags match.
            // A full page may have cut off one of the legacy result sets.
            if (!categoryId && queryLimit === PUBLIC_CATALOG_MAX_LIMIT) {
                try {
                    const page = await db.collection(COLLECTIONS.products)
                        .where(Filter.or(...statusFilters.map(({ field, value }) => Filter.where(field, "==", value))))
                        .orderBy("sortOrder", "asc")
                        .limit(queryLimit)
                        .get();
                    if (page.docs.length < queryLimit) return page.docs;
                } catch (error) {
                    logger.warn("catalog.products.combined_query_failed", {
                        error: error instanceof Error ? error.message : String(error),
                    });
                }
            }
            const queries: Array<{ field: string; rawCategoryId?: string; promise: Promise<FirebaseFirestore.QuerySnapshot> }> =
                statusFilters.flatMap(({ field, value }) => categoryFilterIds.map((rawCategoryId) => ({
                    field,
                    rawCategoryId,
                    promise: buildIndexedQuery(field, value, rawCategoryId).get(),
                })));

            const results = await Promise.allSettled(queries.map((q) => q.promise));
            const merged = new Map<string, FirebaseFirestore.QueryDocumentSnapshot>();
            let anySucceeded = false;

            results.forEach((res, idx) => {
                if (res.status === "fulfilled") {
                    anySucceeded = true;
                    for (const doc of res.value.docs) {
                        if (!merged.has(doc.id)) {
                            merged.set(doc.id, doc);
                        }
                    }
                } else {
                    logger.warn("catalog.products.indexed_query_failed", {
                        field: queries[idx].field,
                        categoryId: categoryId ?? null,
                        rawCategoryId: queries[idx].rawCategoryId ?? null,
                        error: res.reason instanceof Error ? res.reason.message : String(res.reason),
                    });
                }
            });

            if (!anySucceeded) {
                throw new Error("all indexed catalog queries failed");
            }

            return [...merged.values()];
        }

        const docs = await loadCandidates();
        const tQueryDone = Date.now();
        const tMapStart = Date.now();
        const rawProducts = docs
            .map(mapPublicCatalogProduct)
            .filter((product): product is CatalogProduct => product !== null && matchesCategory(product));
        const sortedProducts = sortProductsForCatalog(rawProducts);
        const limitedProducts = applyPublicCatalogLimit(sortedProducts, limit);
        const products = await mapWithConcurrency(
            limitedProducts,
            CATALOG_IMAGE_REWRITE_CONCURRENCY,
            (product) => safeEnsureDirectProductImageUrls(product, product.id),
        );
        const tMapDone = Date.now();
        logger.info("catalog.products.timing", {
            categoryId: categoryId ?? null,
            docCount: docs.length,
            candidateCount: sortedProducts.length,
            outCount: products.length,
            limit: limit ?? null,
            queryMs: tQueryDone - tQueryStart,
            mapMs: tMapDone - tMapStart,
        });
        return products;
    } catch (primaryError) {
        logger.error("catalog.products.full_scan_fallback", {
            categoryId: categoryId ?? null,
            limit: limit ?? null,
            error: primaryError instanceof Error ? primaryError.message : String(primaryError),
        });

        // Last resort: full collection scan.
        const snapshot = await db.collection(COLLECTIONS.products)
            .orderBy("sortOrder", "asc")
            .get();
        const products = snapshot.docs
            .map(mapPublicCatalogProduct)
            .filter((product): product is CatalogProduct => product !== null && matchesCategory(product));
        const limitedProducts = applyPublicCatalogLimit(sortProductsForCatalog(products), limit);
        return mapWithConcurrency(
            limitedProducts,
            CATALOG_IMAGE_REWRITE_CONCURRENCY,
            (product) => safeEnsureDirectProductImageUrls(product, product.id),
        );
    }
}

/**
 * Cheap synchronous check: a URL needs the async rewrite pipeline only if
 * it is a legacy `/v1/media` proxy URL. The common production case is a
 * direct `firebasestorage.googleapis.com/...?alt=media&token=...` URL. Leave
 * missing thumbnails alone on list/home responses; probing Cloud Storage for
 * every product image made cold catalog refreshes take tens of seconds.
 */
function imageNeedsRewrite(image: { url?: unknown; thumbnailUrl?: unknown }) {
    const url = typeof image?.url === "string" ? image.url : "";
    const thumbnailUrl = typeof image?.thumbnailUrl === "string" ? image.thumbnailUrl : "";
    return url.includes("/v1/media") || thumbnailUrl.includes("/v1/media");
}

async function ensureDirectProductImageUrls(
    product: ReturnType<typeof mapProduct>,
    tokenCache = publicMediaUrlTokenCache,
    thumbnailExistenceCache = publicThumbnailExistenceCache,
) {
    // Fast path: if every image is already a direct URL with a thumbnail,
    // skip the async pipeline entirely. Avoids ~hundreds of awaits per
    // request when the catalog has been migrated to direct URLs.
    if (!product.images.some(imageNeedsRewrite)) {
        return product;
    }

    const bucket = storage.bucket();
    const images = await Promise.all(product.images.map(async (image) => {
        if (!imageNeedsRewrite(image)) {
            return image;
        }
        // Per-image safety: if anything in the URL rewrite throws, fall back to
        // the original image record untouched.
        try {
            if (typeof image?.url !== "string" || image.url.length === 0) {
                return image;
            }

            const directUrl = await directMediaUrlForLegacyProxy(image.url, bucket.name, tokenCache);
            const originalObjectPath = mediaObjectPathFromUrl(image.url, bucket.name);
            const normalizedThumbnailUrl = image.thumbnailUrl
                ? (await directMediaUrlForLegacyProxy(image.thumbnailUrl, bucket.name, tokenCache)) ?? image.thumbnailUrl
                : (originalObjectPath
                    ? await buildThumbnailUrlForObjectPath(
                        originalObjectPath,
                        bucket.name,
                        tokenCache,
                        thumbnailExistenceCache,
                    )
                    : null);

            return {
                ...image,
                url: directUrl ?? image.url,
                thumbnailUrl: normalizedThumbnailUrl ?? null,
            };
        } catch (error) {
            logger.warn("catalog.products.image_rewrite_failed", {
                productId: product.id,
                imageUrl: image?.url ?? null,
                error: error instanceof Error ? error.message : String(error),
            });
            return image;
        }
    }));

    return {
        ...product,
        images,
    };
}

function pinnedHomeProductIds(homeSettings: HomeSettings) {
    const ids = new Set<string>();
    for (const productId of homeSettings.featuredProductIds) {
        ids.add(productId);
    }
    for (const section of homeSettings.homeSections) {
        for (const productId of section.productIds) {
            ids.add(productId);
        }
    }
    return Array.from(ids).filter(Boolean);
}

async function listPinnedHomeProducts(homeSettings: HomeSettings, baseProducts: CatalogProduct[]) {
    const existingProductIds = new Set(baseProducts.map((product) => product.id));
    const missingProductIds = pinnedHomeProductIds(homeSettings)
        .filter((productId) => !existingProductIds.has(productId))
        .slice(0, PUBLIC_CATALOG_MAX_LIMIT);

    if (missingProductIds.length === 0) {
        return [];
    }

    const snapshots = await db.getAll(...missingProductIds.map((productId) =>
        db.collection(COLLECTIONS.products).doc(productId),
    ));
    const products = await mapWithConcurrency(snapshots, CATALOG_IMAGE_REWRITE_CONCURRENCY, async (snapshot) => {
        const product = mapPublicCatalogProduct(snapshot);
        return product ? ensureDirectProductImageUrls(product) : null;
    });
    return products.filter((product): product is CatalogProduct => Boolean(product));
}

function homePayloadSnapshotRef() {
    return db.collection(COLLECTIONS.appSettings).doc(HOME_PAYLOAD_SNAPSHOT_DOC_ID);
}

function timestampMs(value: unknown) {
    if (value instanceof Date) {
        return value.getTime();
    }
    if (typeof value === "number" && Number.isFinite(value)) {
        return value;
    }
    if (typeof value === "string") {
        const parsed = Date.parse(value);
        return Number.isNaN(parsed) ? null : parsed;
    }
    if (value && typeof value === "object") {
        const toDate = (value as { toDate?: unknown }).toDate;
        if (typeof toDate === "function") {
            const date = toDate.call(value);
            return date instanceof Date ? date.getTime() : null;
        }
    }
    return null;
}

async function readHomePayloadSnapshot() {
    const snapshot = await homePayloadSnapshotRef().get();
    const data = snapshot.data() as Record<string, unknown> | undefined;
    if (!data?.payload) {
        return null;
    }

    const parsed = CatalogHomeWithRatingsResponseSchema.safeParse(data.payload);
    if (!parsed.success) {
        logger.warn("catalog.home.snapshot_invalid", {
            error: parsed.error.message,
        });
        return null;
    }

    const now = Date.now();
    const savedAt = timestampMs(data.savedAt) ?? 0;
    const expiresAt = timestampMs(data.expiresAt) ?? savedAt + HOME_PAYLOAD_SNAPSHOT_TTL_MS;
    const staleUntil = timestampMs(data.staleUntil) ?? expiresAt + HOME_PAYLOAD_SNAPSHOT_STALE_MS;
    if (staleUntil <= now) {
        return null;
    }

    return {
        payload: parsed.data,
        isFresh: expiresAt > now,
    };
}

async function persistHomePayloadSnapshot(payload: CatalogHomePayload) {
    const now = Date.now();
    await homePayloadSnapshotRef().set({
        payload: JSON.parse(JSON.stringify(payload)) as CatalogHomePayload,
        savedAt: new Date(now),
        expiresAt: new Date(now + HOME_PAYLOAD_SNAPSHOT_TTL_MS),
        staleUntil: new Date(now + HOME_PAYLOAD_SNAPSHOT_TTL_MS + HOME_PAYLOAD_SNAPSHOT_STALE_MS),
        updatedAt: serverTimestamp(),
    }, { merge: true });
}

function cacheHomePayload(cacheKey: string, payload: CatalogHomePayload) {
    const now = Date.now();
    const promise = Promise.resolve(payload);
    homePayloadCache.set(cacheKey, {
        expiresAt: now + HOME_PAYLOAD_CACHE_TTL_MS,
        staleUntil: now + HOME_PAYLOAD_CACHE_TTL_MS + HOME_PAYLOAD_CACHE_STALE_MS,
        promise,
        value: payload,
    });
}

async function buildCatalogHomePayload(): Promise<CatalogHomePayload> {
    // Run all four reads in parallel but degrade gracefully if any single
    // collection read fails — the home screen should still paint with
    // whatever data we did manage to fetch.
    const [campaignsResult, productsResult, categoriesResult, homeResult] = await Promise.allSettled([
        listPublicCatalogCampaigns(),
        listPublicCatalogProducts(undefined, PUBLIC_CATALOG_HOME_PRODUCT_LIMIT),
        listPublicCatalogCategories(),
        homeSettingsRef().get(),
    ]);

    if (campaignsResult.status === "rejected") {
        logger.error("catalog.home.campaigns_failed", {
            error: campaignsResult.reason instanceof Error ? campaignsResult.reason.message : String(campaignsResult.reason),
        });
    }
    if (productsResult.status === "rejected") {
        logger.error("catalog.home.products_failed", {
            error: productsResult.reason instanceof Error ? productsResult.reason.message : String(productsResult.reason),
        });
    }
    if (categoriesResult.status === "rejected") {
        logger.error("catalog.home.categories_failed", {
            error: categoriesResult.reason instanceof Error ? categoriesResult.reason.message : String(categoriesResult.reason),
        });
    }
    if (homeResult.status === "rejected") {
        logger.error("catalog.home.home_settings_failed", {
            error: homeResult.reason instanceof Error ? homeResult.reason.message : String(homeResult.reason),
        });
    }

    const campaigns = campaignsResult.status === "fulfilled" ? campaignsResult.value : [];
    const categories = categoriesResult.status === "fulfilled" ? categoriesResult.value : [];
    const homeSnapshot = homeResult.status === "fulfilled" ? homeResult.value : null;

    const homeRaw = homeSnapshot?.data() || {};
    const homeSettings = publicHomeSettings(mapHomeSettings(homeRaw), campaigns);
    const homeConfig = mapHomeConfig(homeRaw);
    let products: CatalogProduct[] = productsResult.status === "fulfilled" ? productsResult.value : [];
    try {
        const pinnedProducts = await listPinnedHomeProducts(homeSettings, products);
        products = uniqueProducts([...products, ...pinnedProducts]);
    } catch (error) {
        logger.error("catalog.home.pinned_products_failed", {
            error: error instanceof Error ? error.message : String(error),
        });
    }
    const curatedFeaturedProducts = homeSettings.featuredProductIds.length > 0
        ? homeSettings.featuredProductIds
            .map((id) => products.find((entry) => entry.id === id))
            .filter((product): product is CatalogProduct => Boolean(product))
        : products.filter((entry) => entry.featured).slice(0, 8);
    const curatedFeaturedProductIds = new Set(curatedFeaturedProducts.map((entry) => entry.id));
    const newArrivals = products
        .filter((entry) => entry.isNewArrival && !curatedFeaturedProductIds.has(entry.id))
        .slice(0, 12);
    const newArrivalIds = new Set(newArrivals.map((entry) => entry.id));
    const saleProducts = products
        .filter((entry) =>
            isProductOnSale(entry) &&
            !curatedFeaturedProductIds.has(entry.id) &&
            !newArrivalIds.has(entry.id)
        )
        .slice(0, 12);
    const secondaryRailProductIds = new Set([
        ...newArrivalIds,
        ...saleProducts.map((entry) => entry.id),
    ]);
    const featuredProducts = uniqueProducts([
        ...curatedFeaturedProducts,
        ...products.filter((entry) => !secondaryRailProductIds.has(entry.id)),
    ]).slice(0, PUBLIC_CATALOG_HOME_PRODUCT_LIMIT);
    const defaultSections = defaultHomeSectionSettings(homeSettings, categories, products);
    const homeSections = resolveHomeSections(
        homeSettings,
        categories,
        products,
        featuredProducts,
        newArrivals,
        saleProducts,
    );

    return {
        campaigns,
        featuredProducts,
        newArrivals,
        saleProducts,
        homeSections,
        categories,
        homeSettings: {
            ...homeSettings,
            homeSections: homeSettings.homeSections.length > 0 ? homeSettings.homeSections : defaultSections,
        },
        // Stored raw (takeover expiry / live active is applied per request in
        // the route handler) so caches and snapshots never freeze the decision.
        campaign: homeConfig.campaign,
        takeover: homeConfig.takeover,
        live: homeConfig.live,
    };
}

async function buildAndPersistCatalogHomePayload() {
    const payload = await buildCatalogHomePayload();
    try {
        await persistHomePayloadSnapshot(payload);
    } catch (error) {
        logger.warn("catalog.home.snapshot_persist_failed", {
            error: error instanceof Error ? error.message : String(error),
        });
    }
    return payload;
}

function refreshHomePayloadSnapshot() {
    if (!homePayloadSnapshotRefreshPromise) {
        homePayloadSnapshotRefreshPromise = buildAndPersistCatalogHomePayload()
            .finally(() => {
                homePayloadSnapshotRefreshPromise = null;
            });
    }
    return homePayloadSnapshotRefreshPromise;
}

async function homePayloadFromSnapshotOrBuild() {
    try {
        const snapshot = await readHomePayloadSnapshot();
        if (snapshot) {
            if (!snapshot.isFresh) {
                refreshHomePayloadSnapshot().catch((error) => {
                    logger.warn("catalog.home.snapshot_refresh_failed", {
                        error: error instanceof Error ? error.message : String(error),
                    });
                });
            }
            return snapshot.payload;
        }
    } catch (error) {
        logger.warn("catalog.home.snapshot_read_failed", {
            error: error instanceof Error ? error.message : String(error),
        });
    }

    return buildAndPersistCatalogHomePayload();
}

async function directMediaUrlForLegacyProxy(
    value: string,
    bucketName: string,
    tokenCache: Map<string, string>,
) {
    const objectPath = mediaObjectPathFromUrl(value, bucketName);
    if (!objectPath || !isPublicMediaObjectPath(objectPath)) {
        return null;
    }

    let parsed: URL;
    try {
        parsed = new URL(value);
    } catch {
        return null;
    }

    if (!parsed.pathname.endsWith("/v1/media")) {
        return null;
    }

    const downloadToken = await downloadTokenForObjectPath(objectPath, bucketName, tokenCache);
    return downloadToken ? buildFirebaseMediaDownloadUrl(bucketName, objectPath, downloadToken) : null;
}

function normalizeProductDocument(payload: Record<string, unknown>) {
    const status = asString(payload.status, "draft");
    const isActive = status === "active";
    const colors = Array.isArray(payload.colors)
        ? uniqueTrimmedStrings(payload.colors)
        : [];
    const colorByKey = new Map(colors.map((color) => [color.toLocaleLowerCase(), color]));
    const images = Array.isArray(payload.images)
        ? payload.images.map((entry) => normalizeProductImageColor(entry, colorByKey))
        : payload.images;

    return {
        ...payload,
        // One ISO format, so endExpiredSales can find ended sales with a
        // plain string range query.
        ...(typeof payload.saleEndsAt === "string" ? { saleEndsAt: new Date(payload.saleEndsAt).toISOString() } : {}),
        colors,
        images,
        active: isActive,
        isActive,
    };
}

function uniqueTrimmedStrings(values: unknown[]) {
    const byKey = new Map<string, string>();
    for (const value of values) {
        const trimmed = asString(value).trim();
        if (!trimmed) continue;
        const key = trimmed.toLocaleLowerCase();
        if (!byKey.has(key)) {
            byKey.set(key, trimmed);
        }
    }
    return [...byKey.values()];
}

function normalizeProductImageColor(entry: unknown, colorByKey: Map<string, string>) {
    if (typeof entry === "string" || entry == null || typeof entry !== "object") {
        return entry;
    }

    const image = { ...(entry as Record<string, unknown>) };
    const color = image.color ? asString(image.color).trim() : "";
    const normalizedColor = colorByKey.get(color.toLocaleLowerCase());
    if (normalizedColor) {
        image.color = normalizedColor;
    } else {
        delete image.color;
    }
    return image;
}
const AdminAuditLogQuerySchema = z.object({
    actorUid: z.string().min(1).optional(),
    targetType: z.string().min(1).optional(),
    limit: z.coerce.number().int().min(1).max(200).default(100),
});
const AdminReviewQuerySchema = AdminCollectionListQuerySchema.extend({
    status: z.enum(["pending", "approved", "rejected"]).optional(),
});
const AdminMediaDeleteQuerySchema = z.object({
    url: z.string().url().optional(),
    objectPath: z.string().min(1).optional(),
}).refine((value) => Boolean(value.url || value.objectPath), {
    message: "url or objectPath is required",
});
// Media the admin app may upload through the proxy route. Anything else is 415.
const ADMIN_MEDIA_UPLOAD_CONTENT_TYPES = new Set([
    "image/jpeg",
    "image/png",
    "image/webp",
    "image/heic",
    "video/mp4",
    "video/quicktime",
]);
// Fastify's default body limit is 1 MiB, too small for videos. Cloud Run caps
// requests at 32 MiB, so the upload route allows 30 MiB.
const ADMIN_MEDIA_UPLOAD_BODY_LIMIT = 30 * 1024 * 1024;
const AdminMediaUploadProxyQuerySchema = z.object({
    objectPath: z.string().min(1),
    contentType: z.string().min(1).optional(),
    downloadToken: z.string().min(1).optional(),
});
const PublicMediaQuerySchema = z.object({
    objectPath: z.string().min(1),
});
const AdminNotificationResponseSchema = z.object({
    notification: NotificationRecordSchema,
    successCount: z.number().int().nonnegative(),
    failureCount: z.number().int().nonnegative(),
    skippedByPreference: z.boolean().optional(),
    recipientCount: z.number().int().nonnegative().optional(),
    skippedByPreferenceCount: z.number().int().nonnegative().optional(),
});
const DeleteDuplicateProductsResponseSchema = z.object({
    deleted: z.number().int().nonnegative(),
    storageObjectsDeleted: z.number().int().nonnegative(),
});
const QPayWebhookResponseSchema = z.object({
    received: z.literal(true),
    orderId: z.string().nullable(),
    duplicate: z.boolean(),
    status: z.enum(["processed", "ignored"]),
});
const BoxfoxWebhookResponseSchema = z.object({
    received: z.literal(true),
    orderId: z.string().nullable(),
    duplicate: z.boolean(),
    status: z.enum(["processed", "ignored"]),
});
const BOXFOX_JOB_PROCESSING_LEASE_MS = 4 * 60_000;

function currentAppConfigDefaults() {
    return getAppConfigDefaults();
}

function currentBoxfoxConfig() {
    return getBoxfoxConfig();
}

type AllowlistRoleValue = "staff" | "admin";

// Workers (staff) run the catalog and the home screen: product deletes,
// categories, campaigns, home sections and the cover. Sales, customers,
// pushes, payments and settings stay admin-only.
const CATALOG_ROLES: AllowlistRoleValue[] = ["staff", "admin"];

function allowlistRef(normalizedPhone: string) {
    return db.collection(COLLECTIONS.adminAllowlist).doc(normalizedPhone);
}

// Seeds the allowlist from the bootstrap phone env once per project. The
// marker keeps a later empty allowlist (every operator removed) from quietly
// re-granting the bootstrap phones on the next admin session.
async function ensureAllowlistSeeded() {
    const markerRef = db.collection(COLLECTIONS.appSettings).doc("adminAllowlistSeed");
    if ((await markerRef.get()).exists) {
        return;
    }
    const snapshot = await db.collection(COLLECTIONS.adminAllowlist).limit(1).get();
    if (!snapshot.empty) {
        // Seeded before the marker existed.
        await markerRef.set({ seededAt: serverTimestamp() });
        return;
    }

    const seedEntries: Array<{ phone: string; role: AllowlistRoleValue }> = [];
    for (const phone of getBootstrapAdminPhones()) {
        seedEntries.push({ phone, role: "admin" });
    }
    for (const phone of getBootstrapStaffPhones()) {
        seedEntries.push({ phone, role: "staff" });
    }

    const batch = db.batch();
    for (const entry of seedEntries) {
        const normalized = normalizePhone(entry.phone);
        if (!normalized.startsWith("+976")) continue;
        batch.set(allowlistRef(normalized), {
            phone: normalized,
            role: entry.role,
            addedByUid: null,
            addedByPhone: null,
            createdAt: serverTimestamp(),
            updatedAt: serverTimestamp(),
        }, { merge: true });
    }
    batch.set(markerRef, { seededAt: serverTimestamp() });
    await batch.commit();
}

async function lookupAllowlistRole(phone: string | null): Promise<AllowlistRoleValue | null> {
    if (!phone) return null;
    await ensureAllowlistSeeded();
    const normalizedPhone = normalizePhone(phone);
    const snapshot = await allowlistRef(normalizedPhone).get();
    if (!snapshot.exists) return null;
    const role = snapshot.get("role");
    return role === "admin" || role === "staff" ? role : null;
}

async function grantAllowlistedAccess(
    viewer: { uid: string; phone: string | null; email: string | null; role: string },
    role: AllowlistRoleValue,
    actor: { uid: string; role: string } | null = null,
) {
    const roleVersion = Date.now();
    const userRecord = await auth.getUser(viewer.uid);
    const userRef = db.collection(COLLECTIONS.users).doc(viewer.uid);
    const existingProfile = await userRef.get();
    const previousRole = typeof userRecord.customClaims?.role === "string" ? userRecord.customClaims.role : null;

    await auth.setCustomUserClaims(viewer.uid, {
        ...(userRecord.customClaims || {}),
        role,
        roleVersion,
    });

    if (previousRole && previousRole !== role) {
        await auth.revokeRefreshTokens(viewer.uid);
    }

    await userRef.set({
        phone: viewer.phone || existingProfile.get("phone") || "",
        email: viewer.email ?? existingProfile.get("email") ?? null,
        role,
        roleVersion,
        // A role change starts without "record sales"; an admin turns it on again.
        ...(asString(existingProfile.get("role")) !== role ? { canRecordSales: false } : {}),
        addresses: Array.isArray(existingProfile.get("addresses")) ? existingProfile.get("addresses") : [],
        createdAt: existingProfile.exists
            ? existingProfile.get("createdAt") || serverTimestamp()
            : serverTimestamp(),
        updatedAt: serverTimestamp(),
    }, { merge: true });

    await writeAuditLog({
        actorUid: actor?.uid ?? viewer.uid,
        actorRole: actor?.role ?? viewer.role,
        action: role === "admin" ? "allowlisted_admin_bootstrap" : "allowlisted_staff_bootstrap",
        targetType: "user",
        targetId: viewer.uid,
        payload: {
            phone: viewer.phone,
        },
    });
}

async function revokeAllowlistedAccessByPhone(actorUid: string, actorRole: string, normalizedPhone: string) {
    const userRecord = await getAuthUserByPhoneOrNull(normalizedPhone);
    if (!userRecord) {
        return;
    }

    const roleVersion = Date.now();
    const existingClaims = userRecord.customClaims || {};
    const previousRole = typeof existingClaims.role === "string" ? existingClaims.role : null;

    if (previousRole !== "admin" && previousRole !== "staff") {
        return;
    }

    await auth.setCustomUserClaims(userRecord.uid, {
        ...existingClaims,
        role: "customer",
        roleVersion,
    });
    await auth.revokeRefreshTokens(userRecord.uid);

    await db.collection(COLLECTIONS.users).doc(userRecord.uid).set({
        role: "customer",
        roleVersion,
        // Re-adding this phone later must not bring "record sales" back.
        canRecordSales: false,
        updatedAt: serverTimestamp(),
    }, { merge: true });

    await writeAuditLog({
        actorUid,
        actorRole,
        action: "allowlist_access_revoked",
        targetType: "user",
        targetId: userRecord.uid,
        payload: {
            phone: normalizedPhone,
            previousRole,
        },
    });
}

function mapAllowlistEntry(snapshot: FirebaseFirestore.DocumentSnapshot) {
    const data = snapshot.data() || {};
    return {
        phone: typeof data.phone === "string" ? data.phone : snapshot.id,
        role: (data.role === "admin" ? "admin" : "staff") as AllowlistRoleValue,
        addedByUid: typeof data.addedByUid === "string" ? data.addedByUid : null,
        addedByPhone: typeof data.addedByPhone === "string" ? data.addedByPhone : null,
        addedAt: isoTimestamp(data.createdAt),
        updatedAt: isoTimestamp(data.updatedAt),
    };
}

async function ensureViewerProfile(viewer: {
    uid: string;
    phone: string | null;
    email: string | null;
    role: string;
    claims?: Record<string, unknown>;
}) {
    const userRef = db.collection(COLLECTIONS.users).doc(viewer.uid);
    const existing = await userRef.get();
    const claimedRoleVersion = typeof viewer.claims?.roleVersion === "number"
        ? viewer.claims.roleVersion
        : undefined;

    if (!existing.exists) {
        await userRef.set({
            phone: viewer.phone || "",
            email: viewer.email,
            role: viewer.role,
            roleVersion: claimedRoleVersion ?? 1,
            addresses: [],
            createdAt: serverTimestamp(),
            updatedAt: serverTimestamp(),
        }, { merge: true });
    } else {
        const profilePatch: Record<string, unknown> = {};
        if (viewer.phone && existing.get("phone") !== viewer.phone) {
            profilePatch.phone = viewer.phone;
        }
        if (viewer.email && existing.get("email") !== viewer.email) {
            profilePatch.email = viewer.email;
        }
        if (existing.get("role") == null) {
            profilePatch.role = viewer.role;
        }
        if (claimedRoleVersion != null && existing.get("roleVersion") == null) {
            profilePatch.roleVersion = claimedRoleVersion;
        }
        if (Object.keys(profilePatch).length) {
            await userRef.set({
                ...profilePatch,
                updatedAt: serverTimestamp(),
            }, { merge: true });
        }
    }

    return userRef.get();
}

const AdminCatalogProductSchema = CatalogProductSchema.extend({ isSupplierManaged: z.boolean().optional() });

function adminCatalogProduct(doc: FirebaseFirestore.QueryDocumentSnapshot) {
    const product = mapProduct(doc.id, doc.data());
    return doc.get("preorderInventory") ? { ...product, isSupplierManaged: true } : product;
}

async function listAdminProducts(limit?: number) {
    const normalizedLimit = limit == null
        ? undefined
        : normalizeListLimit(limit, 500, 500);

    if (normalizedLimit != null) {
        const snapshot = await db.collection(COLLECTIONS.products)
            .orderBy("createdAt", "desc")
            .limit(normalizedLimit)
            .get();
        if (snapshot.size >= normalizedLimit) {
            return sortProductsForAdminList(snapshot.docs.map(adminCatalogProduct));
        }
    }

    const snapshot = await db.collection(COLLECTIONS.products).get();
    const products = sortProductsForAdminList(snapshot.docs.map(adminCatalogProduct));
    return normalizedLimit == null
        ? products
        : products.slice(0, normalizedLimit);
}

function readSharedSecretHeader(headers: Record<string, unknown>) {
    for (const headerName of ["x-webhook-secret", "x-bootstrap-token"]) {
        const header = headers[headerName];
        if (typeof header === "string") return header.trim();
        if (Array.isArray(header) && typeof header[0] === "string") return header[0].trim();
    }

    return "";
}

function secretsMatch(provided: string, expected: string) {
    // Hash both sides so the comparison is constant-time regardless of length.
    const providedHash = createHash("sha256").update(provided).digest();
    const expectedHash = createHash("sha256").update(expected).digest();
    return timingSafeEqual(providedHash, expectedHash);
}

function assertSharedSecret(headers: Record<string, unknown>, expected: string, code: string) {
    if (!expected) {
        unauthorized(`${code} secret is not configured`);
    }
    if (!secretsMatch(readSharedSecretHeader(headers), expected)) {
        unauthorized(`${code} secret is invalid`);
    }
}

function resolveExternalBaseUrl(request: { headers: Record<string, unknown>; protocol: string; url: string }, routeSuffix: string) {
    const forwardedProto = asString(request.headers["x-forwarded-proto"], request.protocol || "https");
    const host = asString(request.headers["x-forwarded-host"], asString(request.headers.host));
    if (!host) {
        return "";
    }
    const forwardedUrl = asString(request.headers["x-reflex-forwarded-url"], request.url);
    const requestPath = forwardedUrl.split("?")[0];
    const suffixIndex = requestPath.lastIndexOf(routeSuffix);
    const basePath = suffixIndex >= 0 ? requestPath.slice(0, suffixIndex) : "";
    if (!basePath) {
        if (host.includes("cloudfunctions.net") || host.endsWith(".run.app")) {
            return `${forwardedProto}://${host}/api`;
        }
        if (isEmulatorRuntime()) {
            const projectId = asString(process.env.GCLOUD_PROJECT)
                || (() => {
                    try {
                        return asString(JSON.parse(process.env.FIREBASE_CONFIG || "{}").projectId);
                    } catch {
                        return "";
                    }
                })();
            if (projectId) {
                return `${forwardedProto}://${host}/${projectId}/${REGION}/api`;
            }
        }
    }
    return `${forwardedProto}://${host}${basePath}`;
}

function buildLocalMediaUploadUrl(request: { headers: Record<string, unknown>; protocol: string; url: string }, objectPath: string, contentType: string) {
    const baseUrl = resolveExternalBaseUrl(request, "/v1/admin/media/upload-url");
    const params = new URLSearchParams({
        objectPath,
        contentType,
    });
    return `${baseUrl}/v1/admin/media/upload?${params.toString()}`;
}

const PRODUCT_THUMBNAIL_MAX_DIMENSION = 720;
const PRODUCT_THUMBNAIL_QUALITY = 82;
const PUBLIC_MEDIA_OBJECT_PREFIXES = ["products/", "campaigns/", "avatars/"];
// Catalog deletes (products, campaigns) only clean up catalog media. Workers
// can run those deletes, so a product pointed at an avatar URL must never
// take the customer's avatar with it.
const CATALOG_MEDIA_OBJECT_PREFIXES = ["products/", "campaigns/"];

function isPublicMediaObjectPath(objectPath: string | null | undefined) {
    if (!objectPath) {
        return false;
    }
    const normalized = objectPath.replace(/^\/+/, "");
    const segments = normalized.split("/");
    if (segments.some((segment) => !segment || segment === "." || segment === "..")) {
        return false;
    }
    return PUBLIC_MEDIA_OBJECT_PREFIXES.some((prefix) => normalized.startsWith(prefix));
}

function requirePublicMediaObjectPath(objectPath: string) {
    if (!isPublicMediaObjectPath(objectPath)) {
        badRequest("media_path_forbidden", "Media object path must be under a public media folder");
    }
}

function thumbnailObjectPathFor(objectPath: string) {
    if (!objectPath.startsWith("products/") || objectPath.includes("/thumbs/")) {
        return null;
    }

    const lastSlash = objectPath.lastIndexOf("/");
    const directory = lastSlash >= 0 ? objectPath.slice(0, lastSlash) : "products";
    const fileName = lastSlash >= 0 ? objectPath.slice(lastSlash + 1) : objectPath;
    const normalizedFileName = fileName.replace(/\.[^.]+$/, "") || fileName;
    return `${directory}/thumbs/${normalizedFileName}.jpg`;
}

function mediaObjectPathFromUrl(value: string, bucketName: string) {
    const directPath = storageObjectPathFromUrl(value, bucketName);
    if (directPath) {
        return directPath;
    }

    try {
        const parsed = new URL(value);
        if (parsed.pathname.endsWith("/v1/media")) {
            return parsed.searchParams.get("objectPath");
        }
    } catch {
        return null;
    }

    return null;
}

async function downloadTokenForObjectPath(
    objectPath: string,
    bucketName: string,
    tokenCache: Map<string, string>,
) {
    const cachedToken = tokenCache.get(objectPath);
    if (cachedToken) {
        return cachedToken;
    }

    const file = storage.bucket(bucketName).file(objectPath);
    let metadata: Record<string, unknown>;
    try {
        const [response] = await file.getMetadata();
        metadata = response as unknown as Record<string, unknown>;
    } catch {
        return null;
    }

    const metadataRecord = ((metadata as { metadata?: unknown }).metadata ?? {}) as Record<string, unknown>;
    let downloadToken = asString(metadataRecord.firebaseStorageDownloadTokens);
    if (!downloadToken) {
        downloadToken = newId();
        try {
            await file.setMetadata({
                metadata: {
                    ...metadataRecord,
                    firebaseStorageDownloadTokens: downloadToken,
                },
            });
        } catch {
            return null;
        }
    }

    tokenCache.set(objectPath, downloadToken);
    return downloadToken;
}

async function buildThumbnailUrlForObjectPath(
    objectPath: string,
    bucketName: string,
    tokenCache: Map<string, string>,
    existenceCache: Map<string, boolean>,
) {
    const thumbnailPath = thumbnailObjectPathFor(objectPath);
    if (!thumbnailPath) {
        return null;
    }

    const cachedExists = existenceCache.get(thumbnailPath);
    const exists = cachedExists ?? await (async () => {
        const [result] = await storage.bucket(bucketName).file(thumbnailPath).exists().catch(() => [false]);
        existenceCache.set(thumbnailPath, result);
        return result;
    })();

    if (!exists) {
        return null;
    }

    const token = await downloadTokenForObjectPath(thumbnailPath, bucketName, tokenCache);
    return token ? buildFirebaseMediaDownloadUrl(bucketName, thumbnailPath, token) : null;
}

function buildLocalMediaPublicUrl(request: { headers: Record<string, unknown>; protocol: string; url: string }, objectPath: string) {
    const baseUrl = resolveExternalBaseUrl(request, "/v1/admin/media/upload-url");
    const params = new URLSearchParams({ objectPath });
    return `${baseUrl}/v1/media?${params.toString()}`;
}

function buildLocalMediaThumbnailUrl(baseUrl: string, objectPath: string) {
    if (!baseUrl) {
        return null;
    }
    const params = new URLSearchParams({ objectPath });
    return `${baseUrl}/v1/media/thumbnail?${params.toString()}`;
}

/** Storage photo link → CDN link at `width`; anything else (videos, foreign hosts) comes back unchanged. */
function cdnImageUrl(url: string, width: ImageCdnWidth) {
    const objectPath = mediaObjectPathFromUrl(url, storage.bucket().name);
    return (objectPath && imageCdnUrl(getImageCdnBaseUrl(), width, objectPath)) || url;
}

/**
 * Points every catalog photo at the CDN: `url` at full width for the product
 * gallery, `thumbnailUrl` at tile width resized from the same original.
 */
function productWithCdnImageUrls(product: CatalogProduct): CatalogProduct {
    if (!getImageCdnBaseUrl()) {
        return product;
    }
    let changed = false;
    const images = product.images.map((image) => {
        if (image.isVideo) {
            return image;
        }
        const url = cdnImageUrl(image.url, IMAGE_CDN_WIDTHS.full);
        if (url === image.url) {
            return image;
        }
        changed = true;
        return { ...image, url, thumbnailUrl: cdnImageUrl(image.url, IMAGE_CDN_WIDTHS.thumb) };
    });
    return changed ? { ...product, images } : product;
}

/**
 * Public view of one catalog product: ends a sale whose time passed
 * (withLiveSale), then photo links: CDN links when the photo lives in our
 * bucket, else the legacy /v1/media/thumbnail proxy for missing thumbs.
 */
function productWithThumbnailProxyUrls(input: CatalogProduct, baseUrl: string) {
    const product = productWithCdnImageUrls(withLiveSale(input));
    if (!baseUrl || product.images.length === 0) {
        return product;
    }

    const bucketName = storage.bucket().name;
    let changed = false;
    const images = product.images.map((image) => {
        if (image.isVideo || image.thumbnailUrl) {
            return image;
        }

        const objectPath = mediaObjectPathFromUrl(image.url, bucketName);
        const thumbnailPath = objectPath ? thumbnailObjectPathFor(objectPath) : null;
        const thumbnailUrl = objectPath && thumbnailPath
            ? buildLocalMediaThumbnailUrl(baseUrl, objectPath)
            : null;

        if (!thumbnailUrl) {
            return image;
        }

        changed = true;
        return {
            ...image,
            thumbnailUrl,
        };
    });

    return changed ? { ...product, images } : product;
}

function productsWithThumbnailProxyUrls(products: CatalogProduct[], baseUrl: string) {
    return products.map((product) => productWithThumbnailProxyUrls(product, baseUrl));
}

function homeSectionProductsWithThumbnailProxyUrls(
    sections: CatalogHomePayload["homeSections"],
    baseUrl: string,
) {
    return sections.map((section) => ({
        ...section,
        products: productsWithThumbnailProxyUrls(section.products, baseUrl),
    }));
}

/** Cover, takeover and legacy campaign photos at full CDN width. */
function homeCoversWithCdnImageUrls(payload: CatalogHomePayload): CatalogHomePayload {
    if (!getImageCdnBaseUrl()) {
        return payload;
    }
    const full = IMAGE_CDN_WIDTHS.full;
    return {
        ...payload,
        campaigns: payload.campaigns.map((campaign) => ({ ...campaign, imageUrl: cdnImageUrl(campaign.imageUrl, full) })),
        campaign: payload.campaign && { ...payload.campaign, imageUrl: cdnImageUrl(payload.campaign.imageUrl, full) },
        takeover: payload.takeover && { ...payload.takeover, imageUrl: cdnImageUrl(payload.takeover.imageUrl, full) },
    };
}

/**
 * Per request: products whose sale time passed lose their sale price and
 * leave the sale rail and "sale" sections (dropped when empty).
 */
function hasSaleTimer(product: CatalogProduct) {
    return product.saleEndsAt != null;
}

function homePayloadWithLiveSales(payload: CatalogHomePayload): CatalogHomePayload {
    const live = (products: CatalogProduct[]) => products.map(withLiveSale);
    return {
        ...payload,
        featuredProducts: live(payload.featuredProducts),
        newArrivals: live(payload.newArrivals),
        saleProducts: live(payload.saleProducts).filter(isProductOnSale),
        homeSections: payload.homeSections.flatMap((section) => {
            const products = live(section.products);
            const sectionProducts = section.kind === "sale" ? products.filter(isProductOnSale) : products;
            return section.kind === "sale" && sectionProducts.length === 0 ? [] : [{ ...section, products: sectionProducts }];
        }),
    };
}

function homePayloadWithThumbnailProxyUrls(input: CatalogHomePayload, baseUrl: string): CatalogHomePayload {
    const payload = homeCoversWithCdnImageUrls(input);
    if (!baseUrl && !getImageCdnBaseUrl()) {
        return payload;
    }

    return {
        ...payload,
        featuredProducts: productsWithThumbnailProxyUrls(payload.featuredProducts, baseUrl),
        newArrivals: productsWithThumbnailProxyUrls(payload.newArrivals, baseUrl),
        saleProducts: productsWithThumbnailProxyUrls(payload.saleProducts, baseUrl),
        homeSections: homeSectionProductsWithThumbnailProxyUrls(payload.homeSections, baseUrl),
    };
}

async function ensureProductThumbnailDownloadUrl(objectPath: string) {
    const thumbnailPath = thumbnailObjectPathFor(objectPath);
    if (!thumbnailPath) {
        notFound("Thumbnail not found");
    }

    const bucket = storage.bucket();
    const sourceFile = bucket.file(objectPath);
    const thumbnailFile = bucket.file(thumbnailPath);
    const sourceToken = await downloadTokenForObjectPath(objectPath, bucket.name, publicMediaUrlTokenCache);
    const downloadToken = sourceToken || newId();

    const [sourceExists] = await sourceFile.exists().catch(() => [false]);
    if (!sourceExists) {
        notFound("Media not found");
    }

    const [thumbnailExists] = await thumbnailFile.exists().catch(() => [false]);
    if (!thumbnailExists) {
        const [sourceBuffer] = await sourceFile.download();
        const thumbnailBuffer = await sharp(sourceBuffer)
            .rotate()
            .resize({
                width: PRODUCT_THUMBNAIL_MAX_DIMENSION,
                height: PRODUCT_THUMBNAIL_MAX_DIMENSION,
                fit: "inside",
                withoutEnlargement: true,
            })
            .jpeg({
                quality: PRODUCT_THUMBNAIL_QUALITY,
                mozjpeg: true,
            })
            .toBuffer();

        await thumbnailFile.save(thumbnailBuffer, {
            resumable: false,
            metadata: {
                contentType: "image/jpeg",
                metadata: {
                    firebaseStorageDownloadTokens: downloadToken,
                },
            },
        });
        publicThumbnailExistenceCache.set(thumbnailPath, true);
        publicMediaUrlTokenCache.set(thumbnailPath, downloadToken);
    }

    const thumbnailToken = await downloadTokenForObjectPath(thumbnailPath, bucket.name, publicMediaUrlTokenCache);
    if (!thumbnailToken) {
        notFound("Thumbnail not found");
    }
    return buildFirebaseMediaDownloadUrl(bucket.name, thumbnailPath, thumbnailToken);
}

async function getOrCreateProductThumbnailDownloadUrl(objectPath: string) {
    const thumbnailPath = thumbnailObjectPathFor(objectPath);
    if (!thumbnailPath) {
        notFound("Thumbnail not found");
    }

    const cached = publicThumbnailGenerationCache.get(thumbnailPath);
    if (cached) {
        return cached;
    }

    const promise = ensureProductThumbnailDownloadUrl(objectPath);
    publicThumbnailGenerationCache.set(thumbnailPath, promise);
    promise.then(
        () => publicThumbnailGenerationCache.delete(thumbnailPath),
        () => publicThumbnailGenerationCache.delete(thumbnailPath),
    );
    return promise;
}

function assertAddressCompatible(address: Record<string, unknown>, metadata: { horooList: Array<{ id: number; duuregId: number }>; duuregList: Array<{ id: number }> }) {
    const districtId = asNumber(address.districtId);
    const horooId = asNumber(address.horooId);
    if (!districtId || !horooId) {
        badRequest("delivery_address_invalid", "Delivery address must include districtId and horooId");
    }
    if (horooId >= 10_000 && !currentBoxfoxConfig().useV3) {
        badRequest("delivery_address_mismatch", "Selected area requires Boxfox 3.0");
    }
    const district = metadata.duuregList.find((entry) => entry.id === districtId);
    const horoo = metadata.horooList.find((entry) => entry.id === horooId);
    if (!district || !horoo || horoo.duuregId !== districtId) {
        badRequest("delivery_address_mismatch", "Selected district and khoroo are invalid");
    }
}

async function getMetadataGeo() {
    const snapshot = await boxfoxMetadataRef().get();
    const data = snapshot.data() || {};
    return BoxfoxGeoMetadataSchema.parse({
        duuregList: Array.isArray(data.duuregList) ? data.duuregList : [],
        horooList: Array.isArray(data.horooList) ? data.horooList : [],
    });
}

async function resolveViewerPhone(uid: string, viewerPhone: string | null) {
    if (viewerPhone) {
        return viewerPhone;
    }

    const snapshot = await db.collection(COLLECTIONS.users).doc(uid).get();
    const storedPhone = snapshot.exists ? asString(snapshot.get("phone")) : "";
    if (storedPhone) {
        return storedPhone;
    }

    badRequest("phone_required", "A verified phone number is required for orders");
}

function checkEditorVersion(expected: string | undefined, snapshot: FirebaseFirestore.DocumentSnapshot) {
    if (expected && (!snapshot.exists || isoTimestamp(snapshot.get("updatedAt"), "") !== expected)) {
        conflict("editor_stale", "This item changed or was deleted. Reopen it before saving");
    }
}

async function setDocumentWithAuditTimestamps(
    ref: FirebaseFirestore.DocumentReference,
    payload: Record<string, unknown>,
    expectedUpdatedAt?: string,
) {
    if (expectedUpdatedAt) {
        return db.runTransaction(async transaction => {
            checkEditorVersion(expectedUpdatedAt, await transaction.get(ref));
            transaction.update(ref, { ...payload, updatedAt: serverTimestamp() });
        });
    }
    const snapshot = await ref.get();
    await ref.set({
        ...payload,
        createdAt: snapshot.exists ? snapshot.get("createdAt") || serverTimestamp() : serverTimestamp(),
        updatedAt: serverTimestamp(),
    }, { merge: true });
}

function stringList(value: unknown) {
    return Array.isArray(value)
        ? Array.from(new Set(value.map((entry) => asString(entry)).filter(Boolean)))
        : [];
}

function nullableString(value: unknown) {
    const normalized = asString(value);
    return normalized.length > 0 ? normalized : null;
}

function homeSectionRecords(value: unknown) {
    return Array.isArray(value)
        ? value.flatMap((entry): Array<Record<string, unknown>> => {
            if (typeof entry !== "object" || entry == null) {
                return [];
            }
            return [{ ...(entry as Record<string, unknown>) }];
        })
        : [];
}

async function updateHomeSettingsReferences(
    mutate: (raw: Record<string, unknown>) => Record<string, unknown> | null,
) {
    const ref = homeSettingsRef();
    const snapshot = await ref.get();
    if (!snapshot.exists) {
        return false;
    }

    const patch = mutate(snapshot.data() || {});
    if (!patch) {
        return false;
    }

    await ref.set({
        ...patch,
        updatedAt: serverTimestamp(),
    }, { merge: true });
    return true;
}

async function cleanupDeletedProductReferences(productId: string) {
    return updateHomeSettingsReferences((raw) => {
        let changed = false;
        const featuredProductIds = stringList(raw.featuredProductIds);
        const nextFeaturedProductIds = featuredProductIds.filter((id) => id !== productId);
        if (nextFeaturedProductIds.length !== featuredProductIds.length) {
            changed = true;
        }

        const homeSections = homeSectionRecords(raw.homeSections);
        const nextHomeSections = homeSections.map((section) => {
            const productIds = stringList(section.productIds);
            const nextProductIds = productIds.filter((id) => id !== productId);
            if (nextProductIds.length === productIds.length) {
                return section;
            }

            changed = true;
            return {
                ...section,
                productIds: nextProductIds,
            };
        });

        return changed
            ? {
                featuredProductIds: nextFeaturedProductIds,
                homeSections: nextHomeSections,
            }
            : null;
    });
}

async function cleanupDeletedCategoryReferences(categoryId: string) {
    const categoryIdsToClear = new Set(rawCategoryIdsForDeletedCategory(categoryId));
    const productSnapshots = await Promise.all(Array.from(categoryIdsToClear).map((rawCategoryId) =>
        db.collection(COLLECTIONS.products)
            .where("categoryId", "==", rawCategoryId)
            .get(),
    ));
    const productDocsById = new Map<string, FirebaseFirestore.QueryDocumentSnapshot>();
    for (const snapshot of productSnapshots) {
        for (const doc of snapshot.docs) {
            productDocsById.set(doc.id, doc);
        }
    }

    await Promise.all(Array.from(productDocsById.values()).map(async (doc) => {
        const ref = db.collection(COLLECTIONS.products).doc(doc.id);
        await ref.set({
            categoryId: null,
            updatedAt: serverTimestamp(),
        }, { merge: true });
        const refreshed = await ref.get();
        await upsertAlgoliaProduct(mapProduct(refreshed.id, refreshed.data() || {}));
    }));

    await updateHomeSettingsReferences((raw) => {
        let changed = false;
        const patch: Record<string, unknown> = {};

        if (categoryIdsToClear.has(nullableString(raw.featuredCustomCategoryId) ?? "")) {
            const featuredProductIds = stringList(raw.featuredProductIds);
            patch.featuredCustomCategoryId = null;
            patch.featuredLinkMode = featuredProductIds.length > 0 ? "custom_products" : "same_as_hero";
            changed = true;
        }

        const homeSections = homeSectionRecords(raw.homeSections);
        const nextHomeSections = homeSections.flatMap((section): Array<Record<string, unknown>> => {
            const sectionCategoryId = nullableString(section.categoryId);
            const linkCategoryId = nullableString(section.linkCategoryId);
            const kind = asString(section.kind, "manual");
            if (kind === "category" && categoryIdsToClear.has(sectionCategoryId ?? "")) {
                changed = true;
                return [];
            }

            let nextSection = section;
            if (categoryIdsToClear.has(sectionCategoryId ?? "")) {
                nextSection = {
                    ...nextSection,
                    categoryId: null,
                };
                changed = true;
            }
            if (categoryIdsToClear.has(linkCategoryId ?? "")) {
                nextSection = {
                    ...nextSection,
                    linkMode: asString(nextSection.linkMode, "all") === "category" ? "all" : nextSection.linkMode,
                    linkCategoryId: null,
                };
                changed = true;
            }
            return [nextSection];
        });

        if (changed) {
            patch.homeSections = nextHomeSections;
        }
        return changed ? patch : null;
    });

    return productDocsById.size;
}

async function cleanupDeletedCampaignReferences(campaignId: string) {
    return updateHomeSettingsReferences((raw) => {
        if (nullableString(raw.featuredHeroCampaignId) !== campaignId) {
            return null;
        }
        return {
            featuredHeroCampaignId: null,
        };
    });
}

async function deleteStorageBackedMediaUrls(urls: string[], options: { deleteProductThumbnails?: boolean } = {}) {
    const bucket = storage.bucket();
    let storageObjectsDeleted = 0;

    for (const url of Array.from(new Set(urls))) {
        const storagePath = storageObjectPathFromUrl(url, bucket.name);
        if (
            !storagePath
            || !isPublicMediaObjectPath(storagePath)
            || !CATALOG_MEDIA_OBJECT_PREFIXES.some((prefix) => storagePath.startsWith(prefix))
        ) {
            continue;
        }
        await bucket.file(storagePath).delete({ ignoreNotFound: true });
        storageObjectsDeleted += 1;

        if (options.deleteProductThumbnails) {
            const thumbnailPath = thumbnailObjectPathFor(storagePath);
            if (thumbnailPath) {
                await bucket.file(thumbnailPath).delete({ ignoreNotFound: true });
            }
        }
    }

    return storageObjectsDeleted;
}

// operationIdFactory: a retry of a failed attempt gets the same operationId
// back in the handler, so a write that committed before the failure can be
// recognised instead of done twice.
async function withAdminIdempotency<T>(
    request: { headers: Record<string, unknown>; params?: unknown; body?: unknown },
    viewerUid: string,
    scope: string,
    handler: (context: { operationId?: string }) => Promise<T>,
    options: { operationIdFactory?: () => string } = {},
) {
    const headerValue = request.headers["idempotency-key"] ?? request.headers["x-idempotency-key"];
    const key = typeof headerValue === "string"
        ? headerValue
        : Array.isArray(headerValue) && typeof headerValue[0] === "string"
            ? headerValue[0]
            : undefined;
    if (!key?.trim()) {
        badRequest("idempotency_key_required", "Idempotency-Key header is required");
    }
    return withIdempotency(key, scope, viewerUid, handler, {
        requestHash: hashValue(canonicalJsonStringify({ params: request.params ?? null, body: request.body ?? null })),
        operationIdFactory: options.operationIdFactory,
    });
}

async function validateCachedCheckout(order: Order, viewerUid: string, requestHash: string) {
    const snapshot = await db.collection(COLLECTIONS.orders).doc(order.id).get();
    if (!snapshot.exists) {
        conflict("checkout_recovery_required", "The previous checkout is no longer available");
    }
    if (snapshot.get("userId") !== viewerUid) {
        forbidden();
    }
    if (asString(snapshot.get("checkoutRequestHash")) !== requestHash) {
        conflict("idempotency_payload_mismatch", "Idempotency-Key was already used for a different checkout");
    }
    // The cached reply still shows the old invoice. Once the order is closed
    // (cancelled, for example replaced by a newer checkout, or expired), that
    // invoice is gone; the apps drop their saved key on this code.
    const paymentStatus = asString(snapshot.get("paymentStatus"));
    if (paymentStatus !== "paid" && (
        asString(snapshot.get("status")) === "cancelled" || paymentStatus === "expired" || paymentStatus === "failed"
    )) {
        conflict("checkout_recovery_required", "This checkout can no longer be paid");
    }
}

async function assertCheckoutRateLimit(userId: string) {
    const maxAttempts = 5;
    const windowMs = 60_000;
    const nowMs = Date.now();
    const ref = db.collection(COLLECTIONS.opsState).doc(`rate_limit_checkout_${hashValue(userId)}`);

    await db.runTransaction(async (transaction) => {
        const snapshot = await transaction.get(ref);
        const windowStartMs = asNumber(snapshot.get("windowStartMs"));
        const isNewWindow = !snapshot.exists || nowMs - windowStartMs >= windowMs;
        const count = isNewWindow ? 1 : asNumber(snapshot.get("count")) + 1;

        if (count > maxAttempts) {
            throw new HttpError(429, "rate_limited", "Хэт олон оролдлого хийлээ. Түр хүлээгээд дахин оролдоно уу.");
        }

        transaction.set(ref, {
            scope: "checkout",
            userId,
            count,
            windowStartMs: isNewWindow ? nowMs : windowStartMs,
            expiresAt: new Date((isNewWindow ? nowMs : windowStartMs) + windowMs).toISOString(),
            updatedAt: serverTimestamp(),
        }, { merge: true });
    });
}

function orderStatusCounts() {
    return {
        pending: 0,
        confirmed: 0,
        processing: 0,
        shipped: 0,
        delivered: 0,
        cancelled: 0,
    };
}

function hasCustomerArchivedOrder(raw: Record<string, unknown>) {
    return raw.customerArchivedAt != null;
}

function paymentStatusCounts() {
    return {
        pending: 0,
        awaiting_payment: 0,
        paid: 0,
        expired: 0,
        failed: 0,
        refunded: 0,
    };
}

function deliveryStatusCounts() {
    return {
        pending: 0,
        queued: 0,
        sent: 0,
        delivered: 0,
        failed_retryable: 0,
        failed_terminal: 0,
        cancelled: 0,
    };
}

function reviewStatusCounts() {
    return {
        pending: 0,
        approved: 0,
        rejected: 0,
    };
}

function summarizeFeedback(items: Array<ReturnType<typeof mapAppFeedback>>) {
    let bugs = 0;
    let featureRequests = 0;
    let general = 0;
    let promoters = 0;
    let detractors = 0;
    let npsResponses = 0;

    for (const item of items) {
        if (item.type === "bug") bugs += 1;
        else if (item.type === "feature_request") featureRequests += 1;
        else if (item.type === "general") general += 1;

        if (typeof item.npsRating === "number") {
            npsResponses += 1;
            if (item.npsRating >= 9) promoters += 1;
            if (item.npsRating <= 6) detractors += 1;
        }
    }

    const score = npsResponses > 0
        ? Math.round(((promoters - detractors) / npsResponses) * 100)
        : 0;

    return FeedbackSummarySchema.parse({
        total: items.length,
        bugs,
        featureRequests,
        general,
        npsResponses,
        npsScore: score,
    });
}

const STORE_TREND_WINDOW_DAYS = 7;

function computeStoreTrend(orders: Array<Record<string, unknown>>) {
    const windowMs = STORE_TREND_WINDOW_DAYS * 24 * 60 * 60 * 1000;
    const now = Date.now();
    const currentStart = now - windowMs;
    const previousStart = now - 2 * windowMs;

    let currentRevenue = 0;
    let previousRevenue = 0;
    let currentOrders = 0;
    let previousOrders = 0;
    for (const order of orders) {
        if (asString(order.paymentStatus, "pending") !== "paid") continue;
        if (asString(order.status) === "cancelled") continue;
        const createdAtMs = Date.parse(isoTimestamp(order.createdAt, "1970-01-01T00:00:00.000Z"));
        if (!Number.isFinite(createdAtMs) || createdAtMs < previousStart) continue;
        // Merchandise revenue: exclude the pass-through delivery fee so this
        // matches the per-product revenue in computeProductInsights.
        const total = Math.max(0, Math.round(asNumber(order.total)) - Math.max(0, Math.round(asNumber(order.deliveryFee))));
        if (createdAtMs >= currentStart) {
            currentRevenue += total;
            currentOrders += 1;
        } else {
            previousRevenue += total;
            previousOrders += 1;
        }
    }

    return {
        windowDays: STORE_TREND_WINDOW_DAYS,
        currentRevenue,
        previousRevenue,
        currentOrders,
        previousOrders,
        currentAverageOrderValue: currentOrders > 0 ? Math.round(currentRevenue / currentOrders) : 0,
        previousAverageOrderValue: previousOrders > 0 ? Math.round(previousRevenue / previousOrders) : 0,
    };
}

const PRODUCT_INSIGHTS_WINDOW_DAYS = 30;
const PRODUCT_INSIGHTS_LOW_STOCK_THRESHOLD = 5;
const PRODUCT_INSIGHTS_LIST_LIMIT = 10;
const PRODUCT_INSIGHTS_TOP_LIMIT = 5;
const PRODUCT_INSIGHTS_RATING_LIMIT = 3;

function insightImageUrl(value: unknown): string | null {
    const url = asString(value);
    return /^https?:\/\//.test(url) ? url : null;
}

function computeProductInsights(input: {
    products: Array<{ id: string; data: Record<string, unknown> }>;
    orders: Array<Record<string, unknown>>;
    reviews: Array<Record<string, unknown>>;
}) {
    const cutoffMs = Date.now() - PRODUCT_INSIGHTS_WINDOW_DAYS * 24 * 60 * 60 * 1000;

    const sales = new Map<string, {
        name: string;
        imageUrl: string | null;
        quantitySold: number;
        revenue: number;
    }>();
    let paidOrders = 0;
    let unitsSold = 0;
    let revenue = 0;

    for (const order of input.orders) {
        if (asString(order.paymentStatus, "pending") !== "paid") continue;
        if (asString(order.status) === "cancelled") continue;
        const createdAtMs = Date.parse(isoTimestamp(order.createdAt, "1970-01-01T00:00:00.000Z"));
        if (!Number.isFinite(createdAtMs) || createdAtMs < cutoffMs) continue;
        paidOrders += 1;
        const lines = (Array.isArray(order.items) ? order.items : [])
            .filter((rawItem): rawItem is Record<string, unknown> => typeof rawItem === "object" && rawItem != null)
            .map((item) => ({
                item,
                productId: asString(item.productId),
                quantity: Math.max(0, Math.round(asNumber(item.quantity))),
            }))
            .filter((line) => line.productId && line.quantity > 0);
        // Revenue is what the customer paid: the coupon discount comes off
        // the lines, so this agrees with computeStoreTrend.
        const lineRevenues = chargedLineAmounts(
            lines.map((line) => Math.max(0, Math.round(asNumber(line.item.unitPrice))) * line.quantity),
            asNumber(order.discount),
        );
        for (const [index, { item, productId, quantity }] of lines.entries()) {
            const lineRevenue = lineRevenues[index] ?? 0;
            const entry = sales.get(productId) ?? {
                name: asString(item.productName) || productId,
                imageUrl: insightImageUrl(item.productImageUrl),
                quantitySold: 0,
                revenue: 0,
            };
            entry.quantitySold += quantity;
            entry.revenue += lineRevenue;
            sales.set(productId, entry);
            unitsSold += quantity;
            revenue += lineRevenue;
        }
    }

    const topProducts = Array.from(sales.entries())
        .sort((left, right) => right[1].quantitySold - left[1].quantitySold
            || right[1].revenue - left[1].revenue)
        .slice(0, PRODUCT_INSIGHTS_TOP_LIMIT)
        .map(([productId, entry]) => ({ productId, ...entry }));

    const outOfStock: Array<{
        productId: string;
        name: string;
        imageUrl: string | null;
        totalStock: number;
        outOfStockSizes: string[];
    }> = [];
    const lowStock: typeof outOfStock = [];
    const staleCandidates: Array<{ productId: string; name: string; createdAtMs: number }> = [];
    const productNames = new Map<string, string>();

    for (const { id, data } of input.products) {
        const name = asString(data.name) || id;
        productNames.set(id, name);
        if (resolveProductStatus(data) !== "active") continue;

        const stockRecord = typeof data.stock === "object" && data.stock != null
            ? data.stock as Record<string, unknown>
            : {};
        const declaredSizes = Array.isArray(data.sizes)
            ? data.sizes.map((entry) => asString(entry)).filter(Boolean)
            : [];
        const sizes = declaredSizes.length > 0 ? declaredSizes : Object.keys(stockRecord);
        let totalStock = 0;
        const outOfStockSizes: string[] = [];
        for (const size of sizes) {
            const count = Math.max(0, Math.round(asNumber(stockRecord[size])));
            totalStock += count;
            if (count <= 0) outOfStockSizes.push(size);
        }

        const entry = {
            productId: id,
            name,
            imageUrl: insightImageUrl(primaryImageUrl(data.images)),
            totalStock,
            outOfStockSizes,
        };
        if (totalStock <= 0) {
            outOfStock.push(entry);
        } else if (totalStock <= PRODUCT_INSIGHTS_LOW_STOCK_THRESHOLD || outOfStockSizes.length > 0) {
            lowStock.push(entry);
        }

        if (!sales.has(id)) {
            staleCandidates.push({
                productId: id,
                name,
                createdAtMs: Date.parse(isoTimestamp(data.createdAt, "1970-01-01T00:00:00.000Z")) || 0,
            });
        }
    }

    lowStock.sort((left, right) => left.totalStock - right.totalStock);
    staleCandidates.sort((left, right) => left.createdAtMs - right.createdAtMs);

    const ratingTotals = new Map<string, { total: number; count: number }>();
    for (const review of input.reviews) {
        if (asString(review.status, "pending") !== "approved") continue;
        const productId = asString(review.productId);
        // Reviews for products that no longer exist would render the raw
        // product ID as a name — skip them.
        if (!productId || !productNames.has(productId)) continue;
        const rating = asNumber(review.rating);
        if (rating < 1 || rating > 5) continue;
        const aggregate = ratingTotals.get(productId) ?? { total: 0, count: 0 };
        aggregate.total += rating;
        aggregate.count += 1;
        ratingTotals.set(productId, aggregate);
    }
    const ratings = Array.from(ratingTotals.entries()).map(([productId, aggregate]) => ({
        productId,
        name: productNames.get(productId) || productId,
        averageRating: Math.round((aggregate.total / aggregate.count) * 10) / 10,
        reviewCount: aggregate.count,
    }));
    // Floor at 4.0 so a poorly-rated product can never headline "best rated"
    // (and so bestRated is disjoint from worstRated's <= 3.5 band).
    const bestRated = ratings
        .filter((entry) => entry.averageRating >= 4)
        .sort((left, right) => right.averageRating - left.averageRating
            || right.reviewCount - left.reviewCount)
        .slice(0, PRODUCT_INSIGHTS_RATING_LIMIT);
    const worstRated = ratings
        .filter((entry) => entry.averageRating <= 3.5)
        .sort((left, right) => left.averageRating - right.averageRating
            || right.reviewCount - left.reviewCount)
        .slice(0, PRODUCT_INSIGHTS_RATING_LIMIT);

    return {
        windowDays: PRODUCT_INSIGHTS_WINDOW_DAYS,
        paidOrders,
        unitsSold,
        revenue,
        topProducts,
        outOfStock: outOfStock.slice(0, PRODUCT_INSIGHTS_LIST_LIMIT),
        lowStock: lowStock.slice(0, PRODUCT_INSIGHTS_LIST_LIMIT),
        staleProductCount: staleCandidates.length,
        staleProducts: staleCandidates
            .slice(0, PRODUCT_INSIGHTS_TOP_LIMIT)
            .map(({ productId, name }) => ({ productId, name })),
        bestRated,
        worstRated,
    };
}

async function loadFeedbackSummary(userId?: string) {
    let ref = db.collection(COLLECTIONS.feedback).orderBy("createdAt", "desc");
    if (userId) {
        ref = db.collection(COLLECTIONS.feedback)
            .where("userId", "==", userId)
            .orderBy("createdAt", "desc") as typeof ref;
    }

    const snapshot = await ref.get();
    return summarizeFeedback(snapshot.docs.map((doc) => mapAppFeedback(doc.id, doc.data() || {})));
}

async function assertPrimaryImageUniqueness(productId: string | undefined, body: { images: unknown; status?: string }) {
    if (body.status && body.status !== "active") {
        return;
    }

    const snapshot = await db.collection(COLLECTIONS.products).get();
    const products = snapshot.docs.map((doc) => ({
        id: doc.id,
        status: asString(doc.get("status"), "draft"),
        images: doc.get("images"),
    }));
    const conflictId = findPrimaryImageConflict(products, {
        id: productId,
        images: body.images,
    });

    if (conflictId) {
        badRequest("primary_image_conflict", `Primary image is already used by product ${conflictId}`);
    }
}

async function buildDuplicateProductReport() {
    const snapshot = await db.collection(COLLECTIONS.products).orderBy("createdAt", "asc").get();
    const duplicateGroups = findDuplicateProductGroups(snapshot.docs.map((doc) => ({
        id: doc.id,
        name: asString(doc.get("name")),
        images: doc.get("images"),
        createdAt: doc.get("createdAt"),
    })));

    return DuplicateProductReportSchema.parse({
        totalProducts: snapshot.size,
        duplicateGroups,
        generatedAt: new Date().toISOString(),
    });
}

// Cart totals at today's prices for the quote route. Unknown or inactive
// products are left out; checkout does the full checks.
async function quoteCartTotals(
    items: z.infer<typeof OrderQuoteRequestSchema>["items"],
    deliveryOption: z.infer<typeof OrderQuoteRequestSchema>["deliveryOption"],
) {
    const snapshots = await db.getAll(...items.map((item) => db.collection(COLLECTIONS.products).doc(item.productId)));
    const pricedItems = items.flatMap((item, index) => {
        const product = snapshots[index]?.data();
        return product && asString(product.status, "draft") === "active"
            ? [{ unitPrice: chooseUnitPrice(product), quantity: item.quantity }]
            : [];
    });
    return calculateOrderTotals(pricedItems, deliveryOption);
}

// heldStock: units (keyed by stockLineKey) that earlier orders of this
// customer reserve and that will be released before this order reserves.
async function resolveCheckoutProducts(
    items: z.infer<typeof PickupOrderRequestSchema>["items"],
    heldStock: ReadonlyMap<string, number> = new Map(),
) {
    const refs = items.map((item) => db.collection(COLLECTIONS.products).doc(item.productId));
    const snapshots = refs.length > 0 ? await db.getAll(...refs) : [];
    const productMap = new Map<string, Record<string, unknown>>();
    const requestedQuantityByProductAndSize = new Map<string, Map<string, number>>();

    for (const item of items) {
        const bySize = requestedQuantityByProductAndSize.get(item.productId) ?? new Map<string, number>();
        bySize.set(item.size, (bySize.get(item.size) ?? 0) + item.quantity);
        requestedQuantityByProductAndSize.set(item.productId, bySize);
    }

    snapshots.forEach((snapshot) => {
        if (snapshot.exists) {
            productMap.set(snapshot.id, snapshot.data() || {});
        }
    });

    return items.map((item) => {
        const product = productMap.get(item.productId);
        if (!product) {
            notFound(`Product ${item.productId} was not found`);
        }
        if (asString(product.status, "draft") !== "active") {
            badRequest("product_inactive", `Product ${item.productId} is not active`);
        }
        assertFreshSupplierStock(product);
        const sizes = Array.isArray(product.sizes) ? product.sizes.map((entry) => asString(entry)) : [];
        if (sizes.length > 0 && !sizes.includes(item.size)) {
            badRequest("product_size_invalid", `Product ${item.productId} does not support size ${item.size}`);
        }
        const colors = Array.isArray(product.colors) ? product.colors.map((entry) => asString(entry).trim()).filter(Boolean) : [];
        const color = item.color || (colors.length === 1 ? colors[0] : null);
        if (color && !colors.includes(color)) {
            badRequest("product_color_invalid", `Product ${item.productId} does not support color ${color}`);
        }
        const stockBySize = typeof product.stock === "object" && product.stock != null
            ? product.stock as Record<string, unknown>
            : {};
        const availableStock = asNumber(stockBySize[item.size], 0) + (heldStock.get(stockLineKey(item.productId, item.size)) ?? 0);
        const requestedStock = requestedQuantityByProductAndSize.get(item.productId)?.get(item.size) ?? item.quantity;
        if (availableStock < requestedStock) {
            badRequest("product_out_of_stock", `Product ${item.productId} is out of stock for size ${item.size}`);
        }
        return {
            productId: item.productId,
            productName: asString(product.name),
            productImageUrl: firstProductImageUrl(product),
            lineCode: buildBoxfoxProductCode(item.productId, item.size),
            size: item.size,
            color,
            quantity: item.quantity,
            unitPrice: chooseUnitPrice(product),
            // Snapshot at purchase time: the timeline's waiting stage keeps
            // working even if the product is later switched back to normal.
            preorder: mapProductPreorder(product.preorder) != null,
            ...(product.preorderInventory ? { managedPreorder: true } : {}),
        };
    });
}

// Whether any item in the order was bought as a preorder ("Урьдчилсан
// захиалга"): goods arrive at the store only after payment.
function orderHasPreorderItems(order: OrderRecord) {
    return order.items.some((item) => item.preorder);
}

function buildOrderHandoffLineItems(order: Order) {
    return order.items.map((item) => ({
        lineCode: asString((item as Record<string, unknown>).lineCode) || buildBoxfoxProductCode(item.productId, item.size),
        productId: item.productId,
        productName: item.color ? `${item.productName} (${item.color})` : item.productName,
        size: item.size,
        quantity: item.quantity,
    }));
}

function buildOrderHandoffSnapshot(
    order: Order,
    status: ReturnType<typeof handoffStatusFromDeliveryStatus>,
    existing: Record<string, unknown> | null | undefined = null,
) {
    return {
        handoffCode: asString(existing?.handoffCode) || buildBoxfoxHandoffCode(order.id),
        status,
        packedBy: existing?.packedBy ? asString(existing.packedBy) : null,
        packedAt: existing?.packedAt ? isoTimestamp(existing.packedAt) : null,
        verifiedAt: existing?.verifiedAt ? isoTimestamp(existing.verifiedAt) : null,
        lineItems: buildOrderHandoffLineItems(order),
        updatedAt: new Date().toISOString(),
    };
}

async function writeOrderEvent(orderId: string, type: string, payload: Record<string, unknown>) {
    await db.collection(COLLECTIONS.orderEvents).add({
        orderId,
        type,
        payload,
        createdAt: serverTimestamp(),
    });
}

const ORDER_TIMELINE_PROGRESSION_STEPS = ["created", "paid", "confirmed", "shipped", "delivered"] as const;
// v2.3: orders with preorder items gain a waiting stage ("Бараа ирэхийг
// хүлээж байна") between confirmed and shipped. Payment auto-confirms orders,
// so the wait must sit after confirmed; it completes when the admin moves the
// order to processing (goods arrived, being prepared) or ships it.
const ORDER_TIMELINE_PREORDER_PROGRESSION_STEPS = ["created", "paid", "confirmed", "awaiting_stock", "shipped", "delivered"] as const;
const ORDER_TIMELINE_TERMINAL_STEPS = ["cancelled", "refund_requested", "refunded"] as const;
const OrderTimelineStepTypeSchema = z.enum([
    ...ORDER_TIMELINE_PREORDER_PROGRESSION_STEPS,
    ...ORDER_TIMELINE_TERMINAL_STEPS,
]);
type OrderTimelineStepType = z.infer<typeof OrderTimelineStepTypeSchema>;
const OrderTimelineStepSchema = z.object({
    type: OrderTimelineStepTypeSchema,
    at: z.string().nullable(),
    done: z.boolean(),
});
const OrderTimelineResponseSchema = z.object({
    orderId: z.string(),
    status: OrderSchema.shape.status,
    steps: z.array(OrderTimelineStepSchema).describe(
        "Progression steps (created, paid, confirmed, shipped, delivered) in order. "
        + "Orders containing preorder items insert awaiting_stock between confirmed and shipped; "
        + "it is done once the order reaches processing or ships. "
        + "Terminal steps (cancelled, refund_requested, refunded) are appended only when reached, "
        + "and once any terminal step is reached the unreached progression steps are omitted. "
        + "`done` marks reached steps; `at` is the earliest matching orderEvents timestamp "
        + "(order createdAt for the created step) and null when a reached step has no recorded event.",
    ),
});

// Map an order status from the admin status vocabulary to the furthest
// progression (or terminal) step it implies.
function timelineStepForOrderStatus(status: string): OrderTimelineStepType | null {
    switch (status) {
    case "confirmed":
    case "processing":
        return "confirmed";
    case "shipped":
        return "shipped";
    case "delivered":
        return "delivered";
    case "cancelled":
        return "cancelled";
    default:
        return null;
    }
}

// Map one orderEvents doc to the timeline steps it marks as reached. Status
// update events can mark two at once (e.g. cancelled + refunded).
function timelineStepsForOrderEvent(type: string, payload: Record<string, unknown>): OrderTimelineStepType[] {
    switch (type) {
    case "checkout_created":
    case "pickup_created":
        return ["created"];
    case "payment_paid":
        return ["paid"];
    case "checkout_cancelled":
        return ["cancelled"];
    case "refund_requested":
    case "refund_requested_automatically":
        return ["refund_requested"];
    case "order_status_updated":
    case "order_status_auto_updated": {
        const steps: OrderTimelineStepType[] = [];
        const status = asString(payload.status) || asString(payload.toStatus);
        const statusStep = timelineStepForOrderStatus(status);
        if (statusStep) {
            steps.push(statusStep);
        }
        // "processing" means goods are on hand and being prepared: it ends the
        // preorder wait. Harmless for normal orders — the step is only
        // emitted when the order's progression includes awaiting_stock.
        if (status === "processing") {
            steps.push("awaiting_stock");
        }
        if (asString(payload.paymentStatus) === "paid") {
            steps.push("paid");
        }
        if (asString(payload.paymentStatus) === "refunded" || asBoolean(payload.refundConfirmed)) {
            steps.push("refunded");
        }
        return steps;
    }
    default:
        return [];
    }
}

function buildOrderTimeline(
    order: OrderRecord,
    eventDocs: Array<{ get: (field: string) => unknown }>,
): z.infer<typeof OrderTimelineResponseSchema> {
    const progressionSteps: readonly OrderTimelineStepType[] = orderHasPreorderItems(order)
        ? ORDER_TIMELINE_PREORDER_PROGRESSION_STEPS
        : ORDER_TIMELINE_PROGRESSION_STEPS;
    const earliestEventAt = new Map<OrderTimelineStepType, string>();
    for (const doc of eventDocs) {
        const at = isoTimestamp(doc.get("createdAt"));
        const payload = typeof doc.get("payload") === "object" && doc.get("payload") != null
            ? doc.get("payload") as Record<string, unknown>
            : {};
        for (const step of timelineStepsForOrderEvent(asString(doc.get("type")), payload)) {
            const existing = earliestEventAt.get(step);
            if (!existing || Date.parse(at) < Date.parse(existing)) {
                earliestEventAt.set(step, at);
            }
        }
    }

    const reached = new Set<OrderTimelineStepType>(earliestEventAt.keys());
    // The order doc's current state marks steps as reached even when no event
    // was recorded for them (legacy orders, direct writes).
    reached.add("created");
    if (!earliestEventAt.has("created")) {
        earliestEventAt.set("created", order.createdAt);
    }
    if (order.paymentStatus === "paid" || order.paymentStatus === "refunded") {
        reached.add("paid");
    }
    if (order.paymentStatus === "refunded") {
        reached.add("refunded");
    }
    if (order.refundRequest) {
        reached.add("refund_requested");
    }
    const statusStep = timelineStepForOrderStatus(order.status);
    if (statusStep) {
        reached.add(statusStep);
    }
    // "processing" maps to the confirmed step, but for preorder orders it also
    // means the goods have arrived (see timelineStepsForOrderEvent).
    if (order.status === "processing") {
        reached.add("awaiting_stock");
    }
    // A reached progression step implies every earlier one was reached too.
    const furthestReachedIndex = progressionSteps
        .reduce((furthest, step, index) => reached.has(step) ? index : furthest, -1);
    progressionSteps.forEach((step, index) => {
        if (index <= furthestReachedIndex) {
            reached.add(step);
        }
    });

    const terminalReached = ORDER_TIMELINE_TERMINAL_STEPS.some((step) => reached.has(step));
    const steps: Array<z.infer<typeof OrderTimelineStepSchema>> = [];
    for (const step of progressionSteps) {
        if (reached.has(step)) {
            steps.push({ type: step, at: earliestEventAt.get(step) ?? null, done: true });
        } else if (!terminalReached) {
            steps.push({ type: step, at: null, done: false });
        }
    }
    for (const step of ORDER_TIMELINE_TERMINAL_STEPS) {
        if (reached.has(step)) {
            steps.push({ type: step, at: earliestEventAt.get(step) ?? null, done: true });
        }
    }

    return {
        orderId: order.id,
        status: order.status,
        steps,
    };
}

function buildOrderStatusPayload(order: Pick<Order, "id">, status: string) {
    return {
        orderId: order.id,
        order_id: order.id,
        status,
        target: "orders",
        deepLink: `reflex://order/${order.id}`,
        type: "order_update",
        notification_type: "order_update",
    };
}

function orderStatusNotificationId(orderId: string, status: string) {
    return `order_status_${orderId}_${status}`;
}

function adminNewOrderNotificationId(orderId: string, userId: string) {
    return `admin_new_order_${orderId}_${userId}`;
}

function moneyText(amount: number) {
    return `${amount.toLocaleString("mn-MN")}₮`;
}

function buildAdminNewOrderPayload(order: Order) {
    return {
        orderId: order.id,
        order_id: order.id,
        target: "admin_orders",
        deepLink: `reflex-admin://orders/${order.id}`,
        type: "admin_new_order",
        notification_type: "admin_new_order",
    };
}

function orderStatusNotice(order: Pick<Order, "id" | "userId">, status: Order["status"]) {
    const message = getOrderStatusMessage(status, order.id.slice(0, 8).toUpperCase());
    if (!message) return null;
    return {
        userId: order.userId,
        type: "order_update" as const,
        title: message.title,
        body: message.body,
        payload: buildOrderStatusPayload(order, status),
    };
}

async function writeOrderNotice(
    transaction: FirebaseFirestore.Transaction,
    orderId: string,
    notice: NonNullable<ReturnType<typeof orderStatusNotice>>,
) {
    const id = orderStatusNotificationId(orderId, notice.payload.status);
    const ref = db.collection(COLLECTIONS.notifications).doc(id);
    const existing = await transaction.get(ref);
    transaction.set(ref, {
        id, ...notice,
        ...(!existing.exists ? { isRead: false, createdAt: serverTimestamp() } : {}),
    }, { merge: true });
}

async function notifyOrderStatus(
    order: Order,
    status = order.status,
    options: { sendPush?: boolean } = {},
) {
    const notice = orderStatusNotice(order, status);
    if (!notice || !notice.userId || notice.userId.startsWith("deleted:")) return;
    const written = await db.runTransaction(async transaction => {
        const current = await transaction.get(db.collection(COLLECTIONS.orders).doc(order.id));
        if (current.get("userId") !== notice.userId || current.get("status") !== status) return false;
        await writeOrderNotice(transaction, order.id, notice);
        return true;
    });
    if (written && options.sendPush !== false) await sendPushNotification(notice);
}

const StockAlertRequestSchema = z.object({
    productId: z.string().min(1),
    size: z.string().min(1),
});
const StockAlertSchema = z.object({
    id: z.string(),
    userId: z.string(),
    productId: z.string(),
    size: z.string(),
    status: z.enum(["active", "inactive", "triggered"]),
    createdAt: z.string(),
    triggeredAt: z.string().nullable(),
});
const STOCK_ALERT_PUSH_BODY = "Таны хүссэн бараа ирлээ";
// Triggered alerts stay listed for two weeks so a user who missed the restock
// push still sees the alert when they next open the app.
const STOCK_ALERT_TRIGGERED_VISIBLE_MS = 14 * 24 * 60 * 60 * 1000;
// GET /v1/stock-alerts contract: only active and recently triggered alerts
// are returned, never inactive ones.
const StockAlertListItemSchema = StockAlertSchema.extend({
    status: z.enum(["active", "triggered"]),
});

function stockAlertDocId(userId: string, productId: string, size: string) {
    return `${userId}_${productId}_${size}`;
}

function mapStockAlert(id: string, raw: Record<string, unknown>) {
    return StockAlertSchema.parse({
        id,
        userId: asString(raw.userId),
        productId: asString(raw.productId),
        size: asString(raw.size),
        status: asString(raw.status, "active"),
        createdAt: isoTimestamp(raw.createdAt),
        triggeredAt: raw.triggeredAt ? isoTimestamp(raw.triggeredAt) : null,
    });
}

function buildStockAlertPayload(productId: string, size: string) {
    return {
        productId,
        product_id: productId,
        size,
        target: "product",
        deepLink: `reflex://product/${productId}`,
        type: "stock_alert",
        notification_type: "stock_alert",
    };
}

// Applies an admin stock edit on top of live stock, so sales made while the
// form was open are kept: each size the form sends becomes
// live + (form - expectedStock), floored at 0. A size in expectedStock that the
// form no longer sends was removed by the admin and is dropped; a live size the
// form never saw (added meanwhile) is kept. The caller replaces the whole map.
function rebaseStockOnLive(
    liveStock: Record<string, number>,
    formStock: Record<string, number>,
    expectedStock: Record<string, number>,
) {
    const next: Record<string, number> = {};
    for (const [size, quantity] of Object.entries(liveStock)) {
        if (!(size in expectedStock)) {
            next[size] = quantity;
        }
    }
    for (const [size, quantity] of Object.entries(formStock)) {
        next[size] = Math.max(0, (liveStock[size] ?? 0) + quantity - (expectedStock[size] ?? 0));
    }
    return next;
}

// Sizes whose stock went from zero (or absent) to positive in a product update.
function restockedSizes(previousStock: Record<string, unknown>, nextStock: Record<string, number>) {
    return Object.entries(nextStock)
        .filter(([size, quantity]) => quantity > 0 && asNumber(previousStock[size], 0) <= 0)
        .map(([size]) => size);
}

// Flip matching active alerts to "triggered" and notify each owner through the
// same notification path order status pushes use. A messaging failure never
// rolls the trigger back — the alert stays triggered and we log a warning.
async function triggerStockAlertsForRestock(product: CatalogProduct, sizes: string[]) {
    for (const size of sizes) {
        const snapshot = await db.collection(COLLECTIONS.stockAlerts)
            .where("productId", "==", product.id)
            .where("size", "==", size)
            .where("status", "==", "active")
            .get();
        for (const doc of snapshot.docs) {
            const userId = asString(doc.get("userId"));
            const notice = {
                userId, type: "system" as const, title: product.name,
                body: STOCK_ALERT_PUSH_BODY, payload: buildStockAlertPayload(product.id, size),
            };
            try {
                const triggered = await db.runTransaction(async transaction => {
                    const alert = await transaction.get(doc.ref);
                    if (!alert.exists || alert.get("userId") !== userId || alert.get("status") !== "active") return false;
                    transaction.set(doc.ref, {
                        status: "triggered", triggeredAt: serverTimestamp(), updatedAt: serverTimestamp(),
                    }, { merge: true });
                    const id = `stock_alert_${doc.id}_${newId()}`;
                    transaction.set(db.collection(COLLECTIONS.notifications).doc(id), {
                        id, ...notice, isRead: false, createdAt: serverTimestamp(),
                    });
                    return true;
                });
                if (triggered) await sendPushNotification(notice);
            } catch (error) {
                logger.warn("stock_alerts.notify_failed", {
                    productId: product.id,
                    size,
                    userId,
                    error: error instanceof Error ? error.message : String(error),
                });
            }
        }
    }
}

// Post-transaction hook for inventory releases (cancellations, expiry). Reads
// the products' current stock, so a concurrent sale that re-consumed the size
// simply yields no trigger; only sizes in stock right now can fire alerts.
async function triggerStockAlertsForReleasedItems(rawItems: unknown) {
    if (!Array.isArray(rawItems)) {
        return;
    }
    const sizesByProduct = new Map<string, Set<string>>();
    for (const raw of rawItems) {
        const item = (raw ?? {}) as Record<string, unknown>;
        const productId = asString(item.productId);
        const size = asString(item.size);
        if (!productId || !size) {
            continue;
        }
        const sizes = sizesByProduct.get(productId) ?? new Set<string>();
        sizes.add(size);
        sizesByProduct.set(productId, sizes);
    }
    for (const [productId, sizes] of sizesByProduct) {
        try {
            const snapshot = await db.collection(COLLECTIONS.products).doc(productId).get();
            if (!snapshot.exists) {
                continue;
            }
            const product = mapProduct(snapshot.id, snapshot.data() || {});
            const inStock = [...sizes].filter((size) => asNumber(product.stock?.[size], 0) > 0);
            if (inStock.length > 0) {
                await triggerStockAlertsForRestock(product, inStock);
            }
        } catch (error) {
            logger.warn("stock_alerts.release_check_failed", {
                productId,
                error: error instanceof Error ? error.message : String(error),
            });
        }
    }
}

async function notifyAdminsOfNewOrder(order: Order) {
    const snapshot = await db.collection(COLLECTIONS.users)
        .where("role", "in", ["admin", "staff"])
        .get();
    const recipientUserIds = snapshot.docs.map((doc) => doc.id);
    if (recipientUserIds.length === 0) {
        return;
    }

    const shortOrderId = order.id.slice(0, 8).toUpperCase();
    const title = "Шинэ захиалга";
    const body = `#${shortOrderId} шинэ захиалга орлоо. Нийт: ${moneyText(order.total)}.`;
    const payload = buildAdminNewOrderPayload(order);
    const targetedAppIds = [ADMIN_IOS_APP_ID, CUSTOMER_IOS_APP_ID];
    const pushGroups = new Map<string, { userId: string; scopeUserIds: string[] }>();

    await Promise.all(recipientUserIds.map(async (userId) => {
        await createNotification({
            id: adminNewOrderNotificationId(order.id, userId),
            userId,
            type: "system",
            title,
            body,
            payload,
        });

        const scopeUserIds = await expandUserIdsBySharedPhone(userId);
        const scopeKey = [...scopeUserIds].sort().join("|");
        if (!pushGroups.has(scopeKey)) {
            pushGroups.set(scopeKey, { userId, scopeUserIds });
        }
    }));

    await Promise.all([...pushGroups.values()].map(async ({ userId, scopeUserIds }) => {
        const installationStats = await countActiveDeviceInstallations(userId, [ADMIN_IOS_APP_ID], scopeUserIds);
        const targetedInstallationStats = await countActiveDeviceInstallations(userId, targetedAppIds, scopeUserIds);
        const allInstallationStats = await countActiveDeviceInstallations(userId, [], scopeUserIds);

        let push = await sendPushNotification({
            userId,
            title,
            body,
            type: "system",
            payload,
            appIds: targetedAppIds,
            userIds: scopeUserIds,
        });
        const pushSuccessCount = asNumber((push as { successCount?: number }).successCount, 0);
        const pushDelivered = pushSuccessCount > 0;
        const skippedByPreference = Boolean((push as { skippedByPreference?: boolean }).skippedByPreference);
        let fallbackDelivered = false;
        let usedFallbackPush = false;
        if (!pushDelivered && !skippedByPreference) {
            usedFallbackPush = true;
            const fallbackPush = await sendPushNotification({
                userId,
                title,
                body,
                type: "system",
                payload,
                userIds: scopeUserIds,
            });
            fallbackDelivered = asNumber((fallbackPush as { successCount?: number }).successCount, 0) > 0;
            if (!fallbackDelivered) {
                logger.warn("admin_new_order_push_undelivered", {
                    orderId: order.id,
                    userId,
                    adminAppId: ADMIN_IOS_APP_ID,
                    targetedAppIds,
                });
            }
        }
        logger.info("admin_new_order_push_result", {
            orderId: order.id,
            userId,
            scopeUserIds,
            adminAppId: ADMIN_IOS_APP_ID,
            customerAppId: CUSTOMER_IOS_APP_ID,
            adminInstallationCount: installationStats.matchedInstallationCount,
            targetedInstallationCount: targetedInstallationStats.matchedInstallationCount,
            activeInstallationCount: allInstallationStats.activeInstallationCount,
            registeredAppIds: allInstallationStats.appIds,
            successCount: pushSuccessCount,
            skippedByPreference,
            usedFallbackPush,
            fallbackDelivered,
            delivered: pushDelivered || fallbackDelivered,
        });
    }));
}

async function safelyNotifyAdminsOfNewOrder(order: Order) {
    try {
        await notifyAdminsOfNewOrder(order);
    } catch (error) {
        logger.warn("admin_new_order_notification_failed", {
            orderId: order.id,
            error: error instanceof Error ? error.message : String(error),
        });
    }
}

// The caller has read both documents in the same transaction that writes the
// delivery job. A concurrent return forces a retry before the order can advance.
async function deliveryTransition(
    transaction: FirebaseFirestore.Transaction,
    source: "boxfox_webhook" | "boxfox_reconciled" | "boxfox_dispatched",
    order: FirebaseFirestore.DocumentSnapshot,
    job: FirebaseFirestore.DocumentSnapshot,
    deliveryStatus: ReturnType<typeof normalizeBoxfoxDeliveryStatus>,
) {
    if (job.get("courierReturned") || order.get("deliveryOption") !== "delivery" || order.get("paymentStatus") !== "paid") return null;
    const fromStatus = OrderStatusSchema.catch("pending").parse(order.get("status"));
    const toStatus = nextOrderStatusFromDelivery(fromStatus, deliveryStatus);
    if (!toStatus) return null;
    // Only a forward transition can write these records. An unrelated event
    // failure after commit cannot lose the timeline entry or the inbox message.
    const orderId = order.id;
    const userId = asString(order.get("userId"));
    const notice = userId && !userId.startsWith("deleted:") ? orderStatusNotice({ id: orderId, userId }, toStatus) : null;
    if (notice) await writeOrderNotice(transaction, orderId, notice);
    transaction.set(db.collection(COLLECTIONS.orderEvents).doc(newId()), {
        orderId, type: "order_status_auto_updated", createdAt: serverTimestamp(),
        payload: { fromStatus, toStatus, source, deliveryStatus },
    });
    return { notice, patch: { status: toStatus, ...deletedCustomerOrderDataPatch(userId, toStatus) } };
}

async function notifyDeliveryTransition(orderId: string, transition: Awaited<ReturnType<typeof deliveryTransition>>) {
    if (!transition?.notice) return;
    try {
        const [order, job] = await Promise.all([
            db.collection(COLLECTIONS.orders).doc(orderId).get(),
            db.collection(COLLECTIONS.deliveryJobs).doc(orderId).get(),
        ]);
        if (order.get("status") !== transition.patch.status || order.get("userId") !== transition.notice.userId || job.get("courierReturned")) return;
        await sendPushNotification(transition.notice);
    } catch {
        // The inbox notification is durable. A push failure must not fail a courier job.
        logger.warn("delivery.push_failed", { orderId });
    }
}

function canApplyBoxfoxWebhookToOrder(order: Order) {
    return order.deliveryOption === "delivery"
        && order.paymentStatus === "paid"
        && order.status !== "cancelled";
}

const BOXFOX_CANCELLATION_UNCONFIRMED = "Boxfox cancellation unconfirmed. Check the delivery with the courier.";

// Keep stock reserved until the owning courier confirms cancellation.
function needsBoxfoxCancellation(order: FirebaseFirestore.DocumentData) {
    return Boolean(order.deliveryJob && order.deliveryJob.status !== "cancelled");
}

function wouldRegressBoxfoxProgress(job: FirebaseFirestore.DocumentSnapshot, next: unknown, source: "local" | "provider") {
    const current = job.get("status");
    if (job.get("courierReturned")) return true;
    if (current === next) return false;
    if (current === "delivered" || current === "cancelled") return true;
    if (current === "failed_terminal") return next !== "delivered" && next !== "sent";
    if (current === "sent" && next === "pending") return true;
    if (current !== "pending" && current !== "sent") return false;
    return next === "queued" || source === "local";
}

// A worker can finish a provider request after an admin cancels the order.
// Preserve the cancellation outcome and surface any late, still-active handle.
async function commitBoxfoxWorkerResult(
    orderId: string,
    result: Record<string, unknown> & { status: ReturnType<typeof normalizeBoxfoxDeliveryStatus> },
    source: "local" | "provider",
    origin: "boxfox_reconciled" | "boxfox_dispatched" = "boxfox_reconciled",
) {
    const orderRef = db.collection(COLLECTIONS.orders).doc(orderId);
    const jobRef = db.collection(COLLECTIONS.deliveryJobs).doc(orderId);
    return db.runTransaction(async transaction => {
        const [order, job] = await Promise.all([transaction.get(orderRef), transaction.get(jobRef)]);
        if (!order.exists || !job.exists) return false;
        const cancelled = order.get("status") === "cancelled";
        if (!cancelled && wouldRegressBoxfoxProgress(job, result.status, source)) {
            // A callback can beat the create response. Keep its progress but prefer the actual order ID.
            if (source === "provider" && result.externalId && (!job.get("externalId") || job.get("callbackOnly"))) {
                transaction.set(jobRef, { externalId: result.externalId, callbackOnly: false }, { merge: true });
                const deliveryJob = { ...order.get("deliveryJob"), externalId: result.externalId };
                transaction.set(orderRef, { deliveryJob }, { merge: true });
            }
            return false;
        }
        const stored = asString(job.get("externalId")) || asString(order.get("deliveryJob")?.externalId);
        // Local errors are built from the pre-request snapshot. A callback may have supplied the ID since then.
        const externalId = source === "local" ? stored : asString(result.externalId) || stored;
        let deliveryJob: Record<string, unknown> = { ...result, externalId: externalId || null };
        if (cancelled) {
            const lateHandle = externalId && externalId !== stored;
            if (!lateHandle && ["failed_terminal", "cancelled"].includes(asString(job.get("status")))) return false;
            const unconfirmed = Boolean(externalId || hasBoxfoxSubmission(job));
            deliveryJob = {
                ...result,
                externalId: externalId || null,
                status: unconfirmed ? "failed_terminal" : "cancelled",
                lastError: unconfirmed ? BOXFOX_CANCELLATION_UNCONFIRMED : null,
                nextRetryAt: null,
                processingLeaseUntil: null,
                handoff: result.handoff ? { ...result.handoff as object, status: "issue" } : null,
            };
        }
        const transition = source === "provider" && !cancelled
            ? await deliveryTransition(transaction, origin, order, job, result.status) : null;
        const verified = source === "provider" && result.externalId;
        transaction.set(jobRef, {
            ...deliveryJob,
            ...(verified ? { callbackOnly: false } : {}),
            ...(source === "provider" && result.status === "failed_terminal" ? { courierReturned: true } : {}),
        }, { merge: true });
        transaction.set(orderRef, { ...transition?.patch, deliveryJob, updatedAt: serverTimestamp() }, { merge: true });
        return cancelled ? false : { transition };
    });
}

async function sendOrderToBoxfox(orderId: string, order: Order, attemptNumber: number, submitted: boolean) {
    const address = order.deliveryAddress;
    if (!address) {
        badRequest("delivery_address_required", "Delivery orders require a delivery address");
    }
    if (!address.horooId) {
        badRequest("delivery_address_invalid", "Delivery address must include horooId");
    }
    const detailedAddress = formatBoxfoxAddress(address);
    if (!detailedAddress) {
        badRequest("delivery_address_invalid", "Delivery address must include detailed building and apartment information");
    }

    let existingRemoteOrder: Record<string, unknown> | undefined;
    if (attemptNumber > 1 || submitted) {
        try {
            existingRemoteOrder = (await listBoxfoxOrders()).list?.find(row => extractOrderIdFromBoxfoxRow(row) === order.id);
        } catch (error) {
            // A failed lookup is not a failed dispatch. Keep the remaining create budget.
            await failBoxfoxOrderSync(order, attemptNumber - 1, error);
            return false;
        }
    }
    if (existingRemoteOrder?.ambiguous) {
        conflict("boxfox_duplicate_order", "Multiple Boxfox deliveries for this order");
    }
    if (!existingRemoteOrder && submitted) {
        // A missing list entry cannot prove that a previous POST failed.
        conflict("boxfox_create_unconfirmed", "Verify previous Boxfox submission before resending");
    }
    const source = existingRemoteOrder ? "boxfox_reconciled" : "boxfox_dispatched";
    const status = currentBoxfoxConfig().useV3
        ? normalizeBoxfoxDeliveryStatus(existingRemoteOrder ? existingRemoteOrder.status : "CREATED")
        : "sent";
    const accepted = status === "pending" || status === "sent" || status === "delivered";
    const jobStatus = status === "queued" ? "pending" : status;
    const handoff = buildOrderHandoffSnapshot(
        order,
        handoffStatusFromDeliveryStatus(jobStatus, source),
        (order.deliveryJob as Record<string, unknown> | null | undefined)?.handoff as Record<string, unknown> | null | undefined,
    );
    const result = existingRemoteOrder
        ? {
            sid: asString(existingRemoteOrder.sid),
            id: asNumber(existingRemoteOrder.id) || undefined,
        }
        : await createBoxfoxOrder({
            phone: localPhoneDigits(order.phone),
            horooId: address.horooId,
            address: detailedAddress,
            memo: buildStructuredBoxfoxOrderMemo(order.id, order.notes, {
                handoffCode: handoff.handoffCode,
                itemCount: order.items.reduce((sum, item) => sum + item.quantity, 0),
                items: order.items.map((item) => ({
                    productName: item.color ? `${item.productName} (${item.color})` : item.productName,
                    size: item.size,
                    quantity: item.quantity,
                    lineCode: asString((item as Record<string, unknown>).lineCode) || buildBoxfoxProductCode(item.productId, item.size),
                    productImageUrl: asString((item as Record<string, unknown>).productImageUrl),
                })),
            }),
            remoteId: order.id,
            products: order.items.map((item) => ({
                code: asString((item as Record<string, unknown>).lineCode) || buildBoxfoxProductCode(item.productId, item.size),
                qty: item.quantity,
            })),
        }, async () => {
            // Mark before the POST, including if the worker dies before it can save the response.
            const ref = db.collection(COLLECTIONS.deliveryJobs).doc(orderId);
            await db.runTransaction(async transaction => {
                const job = await transaction.get(ref);
                const orderRef = db.collection(COLLECTIONS.orders).doc(orderId);
                const current = await transaction.get(orderRef);
                if (!job.exists || hasBoxfoxSubmission(job) || job.get("status") === "cancelled"
                    || current.get("paymentStatus") !== "paid" || ["cancelled", "delivered"].includes(current.get("status"))) {
                    conflict("boxfox_create_blocked", "Boxfox job already submitted or cancelled");
                }
                const marker = currentBoxfoxConfig().useV3 ? "v3Submitted" : "legacySubmitted";
                // Repair a missing copy on jobs queued before atomic publication.
                if (!current.get("deliveryJob")) {
                    const deliveryJob = { provider: "boxfox", status: job.get("status"), attempts: asNumber(job.get("attempts")) };
                    transaction.set(orderRef, { deliveryJob }, { merge: true });
                }
                transaction.set(ref, { [marker]: true }, { merge: true });
            });
        });

    const externalId = asString(result.sid) || asString(result.id);
    if (!externalId) conflict("boxfox_order_invalid", "Missing Boxfox order ID");
    const deliveryJob = {
        provider: "boxfox",
        status: jobStatus,
        externalId,
        attempts: attemptNumber,
        lastError: accepted ? null : "Boxfox delivery requires manual review",
        nextRetryAt: null,
        processingLeaseUntil: null,
        handoff,
        updatedAt: serverTimestamp(),
    };

    const applied = await commitBoxfoxWorkerResult(orderId, deliveryJob, "provider", source);
    if (!applied) return false;
    const event = !accepted ? "delivery_job_failed" : status === "sent" ? "delivery_job_sent" : "delivery_status_reconciled";
    await notifyDeliveryTransition(orderId, applied.transition);
    await writeOrderEvent(orderId, event, { status: jobStatus, externalId: deliveryJob.externalId, attempts: attemptNumber });
    return accepted;
}

async function failBoxfoxOrderSync(order: Order, attemptNumber: number, error: unknown) {
    const orderId = order.id;
    const status = nextDeliveryFailureState(attemptNumber);
    const nextRetryAt = status === "failed_retryable" ? calcDeliveryRetryAt(attemptNumber) : null;
    const handoff = buildOrderHandoffSnapshot(
        order,
        handoffStatusFromDeliveryStatus(status),
        (order.deliveryJob as Record<string, unknown> | null | undefined)?.handoff as Record<string, unknown> | null | undefined,
    );
    const deliveryJob = {
        provider: "boxfox",
        status,
        externalId: asString(
            (order.deliveryJob as Record<string, unknown> | null | undefined)?.externalId,
        ) || null,
        attempts: attemptNumber,
        lastError: error instanceof Error ? error.message : String(error),
        nextRetryAt,
        processingLeaseUntil: null,
        handoff,
        updatedAt: serverTimestamp(),
    };

    if (!await commitBoxfoxWorkerResult(orderId, deliveryJob, "local")) return;
    await writeOrderEvent(orderId, "delivery_job_failed", {
        attempts: attemptNumber,
        status,
        nextRetryAt,
        error: deliveryJob.lastError,
    });
}

async function queueBoxfoxOrderSync(orderId: string) {
    const jobRef = db.collection(COLLECTIONS.deliveryJobs).doc(orderId);
    const orderRef = db.collection(COLLECTIONS.orders).doc(orderId);
    await db.runTransaction(async transaction => {
        const [job, current] = await Promise.all([transaction.get(jobRef), transaction.get(orderRef)]);
        if (!current.exists || current.get("paymentStatus") !== "paid" || current.get("deliveryOption") !== "delivery"
            || ["cancelled", "delivered"].includes(current.get("status")) || !shouldQueueBoxfoxDeliveryJob(job.data())) return;
        const order = mapOrder(orderId, current.data() || {});
        const attempts = asNumber(job.get("attempts"));
        const deliveryJob = {
            provider: "boxfox", status: "queued", externalId: null, attempts, lastError: null,
            nextRetryAt: new Date().toISOString(), processingLeaseUntil: null,
            handoff: buildOrderHandoffSnapshot(order, handoffStatusFromDeliveryStatus("queued"),
                (order.deliveryJob as Record<string, unknown> | null | undefined)?.handoff as Record<string, unknown> | undefined),
            createdAt: job.get("createdAt") || serverTimestamp(), updatedAt: serverTimestamp(),
        };
        // A claimable job must never precede the inventory hold visible to cancellation and refunds.
        transaction.set(jobRef, { orderId, ...deliveryJob }, { merge: true });
        transaction.set(orderRef, { deliveryJob, updatedAt: serverTimestamp() }, { merge: true });
        transaction.set(db.collection(COLLECTIONS.orderEvents).doc(newId()), {
            orderId, type: "delivery_job_queued", payload: { attempts }, createdAt: serverTimestamp(),
        });
    });
}

function hasBoxfoxSubmission(job: FirebaseFirestore.DocumentSnapshot) {
    return job.get("v3Submitted") === true || job.get("legacySubmitted") === true;
}

function boxfoxJobVersion(job: Record<string, unknown>, active: number) {
    // Attempts predating version tracking were sent through the legacy endpoint.
    return job.boxfoxVersion ?? (job.v3Submitted ? 3 : asNumber(job.attempts) > 0 ? 1 : active);
}

async function eligibleBoxfoxJobs(query: FirebaseFirestore.Query, version: number) {
    const jobs: FirebaseFirestore.QueryDocumentSnapshot[] = [];
    const limit = 25;
    let page = query.limit(limit);
    while (jobs.length < limit) {
        const snapshot = await page.get();
        for (const doc of snapshot.docs) {
            const job = doc.data();
            if (boxfoxJobVersion(job, version) === version && canProcessBoxfoxDeliveryJob(job)) jobs.push(doc);
            if (jobs.length === limit) break;
        }
        if (snapshot.size < limit) break;
        page = query.startAfter(snapshot.docs[snapshot.size - 1]).limit(limit);
    }
    return jobs;
}

async function claimBoxfoxDeliveryJob(orderId: string, leaseMs: number) {
    const jobRef = db.collection(COLLECTIONS.deliveryJobs).doc(orderId);
    const now = Date.now();
    const processingLeaseUntil = new Date(now + leaseMs).toISOString();

    return db.runTransaction(async (transaction) => {
        const snapshot = await transaction.get(jobRef);
        const existing = (snapshot.data() || {}) as Record<string, unknown>;
        if (!snapshot.exists || !canProcessBoxfoxDeliveryJob(existing, now)) {
            return false;
        }

        const version = currentBoxfoxConfig().useV3 ? 3 : 1;
        const attempts = asNumber(existing.attempts);
        if (boxfoxJobVersion(existing, version) !== version) return false;
        if (version === 1 && !existing.boxfoxVersion) {
            // A paid 3.0-only address must wait for the 3.0 worker, even before its first claim.
            const order = await transaction.get(db.collection(COLLECTIONS.orders).doc(orderId));
            if (asNumber(order.get("deliveryAddress")?.horooId) >= 10_000) {
                transaction.set(jobRef, { boxfoxVersion: 3 }, { merge: true });
                return false;
            }
        }
        transaction.set(jobRef, {
            boxfoxVersion: version,
            processingLeaseUntil,
            updatedAt: serverTimestamp(),
        }, { merge: true });

        return { attempts, submitted: hasBoxfoxSubmission(snapshot) };
    });
}

async function ensurePaidOrderPostProcessing(order: OrderRecord, options: { sendPushForConfirmation: boolean }) {
    if (order.status === "cancelled") {
        return order;
    }

    // Preorder orders must not dispatch to the courier at payment time — the
    // goods are not at the store yet. The admin status route queues delivery
    // once the order moves to processing/shipped (goods arrived).
    const shouldQueueDelivery = order.deliveryOption === "delivery"
        && currentBoxfoxConfig().enabled
        && order.status !== "shipped"
        && order.status !== "delivered"
        && !orderHasPreorderItems(order);
    if (shouldQueueDelivery) {
        await queueBoxfoxOrderSync(order.id);
    }

    if (order.status === "confirmed") {
        await notifyOrderStatus(order, "confirmed", { sendPush: options.sendPushForConfirmation });
    }

    const refreshed = await db.collection(COLLECTIONS.orders).doc(order.id).get();
    return mapOrder(refreshed.id, refreshed.data() || {});
}

function stockLineKey(productId: string, size: string) {
    return `${productId}\u0000${size}`;
}

function orderInventoryItems(rawItems: unknown) {
    if (!Array.isArray(rawItems)) {
        return [];
    }

    return rawItems
        .filter((entry): entry is Record<string, unknown> => typeof entry === "object" && entry !== null)
        .map((entry) => ({
            productId: asString(entry.productId),
            size: asString(entry.size),
            quantity: asNumber(entry.quantity, 1),
            unitPrice: asNumber(entry.unitPrice),
        }))
        .filter((entry) => entry.productId && entry.size && entry.quantity > 0);
}

// Delivered and cancelled orders are final: only a same-status re-stamp is
// allowed. Admin status writes call this on the pre-read and again inside the
// write transaction.
function assertOrderStatusTransition(currentStatus: string, nextStatus: string) {
    if ((currentStatus === "delivered" || currentStatus === "cancelled") && nextStatus !== currentStatus) {
        conflict("order_status_terminal", "Delivered and cancelled orders are final");
    }
}

function hasReservedInventory(orderData: Record<string, unknown>) {
    return asBoolean(orderData.inventoryReserved);
}

async function adjustOrderInventory(
    transaction: FirebaseFirestore.Transaction,
    rawItems: unknown,
    mode: "reserve" | "release" | "received",
) {
    const items = orderInventoryItems(rawItems);
    if (items.length === 0) {
        return false;
    }

    const productRefs = Array.from(new Set(items.map((item) => item.productId)))
        .map((productId) => db.collection(COLLECTIONS.products).doc(productId));
    const productSnapshots = await Promise.all(productRefs.map((ref) => transaction.get(ref)));
    const productSnapshotsById = new Map(productSnapshots.map((snapshot) => [snapshot.id, snapshot]));
    const stockUpdatesByProductId = new Map<string, Record<string, number>>();
    const suppliers = new Map<string, z.infer<typeof SupplierInventorySchema>>();

    for (const item of items) {
        const productSnapshot = productSnapshotsById.get(item.productId);
        if (mode === "received" && !productSnapshot?.get("preorderInventory")) continue;
        if (!productSnapshot?.exists) {
            // Staff deleted the product: there is no stock to give back, and
            // failing here would block the order from ever being closed.
            if (mode === "release") {
                logger.warn("inventory.release_skipped_missing_product", { productId: item.productId, size: item.size });
                continue;
            }
            notFound(`Product ${item.productId} was not found`);
        }

        const nextStock = stockUpdatesByProductId.get(item.productId)
            || Object.entries((productSnapshot.data()?.stock as Record<string, unknown>) || {}).reduce<Record<string, number>>((acc, [size, value]) => {
                acc[size] = asNumber(value, 0);
                return acc;
            }, {});
        const availableStock = asNumber(nextStock[item.size], 0);
        if (mode === "reserve" && availableStock < item.quantity) {
            conflict("product_out_of_stock", `Product ${item.productId} is out of stock for size ${item.size}`);
        }

        nextStock[item.size] = mode === "reserve"
            ? availableStock - item.quantity
            : availableStock + item.quantity;
        const supplier = productSnapshot.get("preorderInventory");
        if (supplier) {
            if (mode === "reserve") {
                const current = productSnapshot.data() || {};
                assertFreshSupplierStock(current);
                if (!suppliers.has(item.productId)) await verifyMarketObservation(transaction, item.productId, supplier.syncedAt);
                if (current.status !== "active" || item.unitPrice !== chooseUnitPrice(current)) {
                    conflict("supplier_product_changed", "Refresh your cart before paying");
                }
            }
            const state = suppliers.get(item.productId) ?? SupplierInventorySchema.parse(supplier);
            // A changed or expired observation cannot replenish stock. Clear
            // all sizes on the first line and still settle every reservation.
            if (mode !== "reserve" && !suppliers.has(item.productId)
                && !await marketObservationCurrent(transaction, item.productId, state.syncedAt)) {
                for (const size of Object.keys(state.available)) {
                    state.available[size] = 0;
                    nextStock[size] = 0;
                }
            }
            const reserved = state.reserved[item.size] ?? 0;
            state.reserved[item.size] = Math.max(0, reserved + (mode === "reserve" ? item.quantity : -item.quantity));
            if (mode === "received") {
                // A received unit no longer needs a supplier hold. The next
                // supplier refresh can replenish it, never this transition.
                state.available[item.size] = Math.max(0, (state.available[item.size] ?? 0) - item.quantity);
            }
            // A cancellation after a supplier stock drop must not recreate unavailable stock.
            nextStock[item.size] = Math.max(0, (state.available[item.size] ?? 0) - state.reserved[item.size]);
            suppliers.set(item.productId, state);
        }
        stockUpdatesByProductId.set(item.productId, nextStock);
    }

    for (const [productId, stock] of stockUpdatesByProductId) {
        transaction.set(db.collection(COLLECTIONS.products).doc(productId), {
            stock,
            ...(suppliers.has(productId) ? { preorderInventory: suppliers.get(productId) } : {}),
            updatedAt: serverTimestamp(),
        }, { merge: true });
    }

    return stockUpdatesByProductId.size > 0;
}

// First photo of a raw product doc (old docs store plain URL strings).
function firstProductImageUrl(product: Record<string, unknown>) {
    const first: unknown = Array.isArray(product.images) ? product.images[0] : null;
    if (!first) {
        return null;
    }
    return typeof first === "string" ? first : asString((first as Record<string, unknown>).url);
}

// Moves product soldCount with a manual sale (+1) or its undo (-1). The
// product snapshots must be read in the same transaction before any write.
// Deleted products are skipped (a merge write would bring them back).
function addSoldCounts(
    transaction: FirebaseFirestore.Transaction,
    products: FirebaseFirestore.DocumentSnapshot[],
    items: ReadonlyArray<{ productId: string; quantity: number }>,
    sign: 1 | -1,
) {
    for (const product of products) {
        if (!product.exists) continue;
        const quantity = items
            .filter((item) => item.productId === product.id)
            .reduce((sum, item) => sum + item.quantity, 0);
        const soldCount = Math.max(0, asNumber(product.get("soldCount")) + sign * quantity);
        transaction.set(product.ref, { soldCount }, { merge: true });
    }
}

// Admins, and workers an admin allowed to record sales. Returns the name
// saved on the sale so the list and the sheet show who sold it.
async function requireSalesRecorder(request: FastifyRequest) {
    const viewer = requireRole(request, CATALOG_ROLES);
    const profile = await db.collection(COLLECTIONS.users).doc(viewer.uid).get();
    if (!canRecordSales(viewer.role, profile.data())) {
        forbidden("Борлуулалт бүртгэх эрхгүй байна. Админаас эрх авна уу.");
    }
    const name = asString(profile.get("fullName")) || asString(profile.get("phone")) || viewer.phone || null;
    return { viewer, name };
}

async function decrementOrderInventory(
    transaction: FirebaseFirestore.Transaction,
    rawItems: unknown,
) {
    return adjustOrderInventory(transaction, rawItems, "reserve");
}

async function incrementOrderInventory(
    transaction: FirebaseFirestore.Transaction,
    order: Record<string, unknown>,
) {
    const rawItems = order.marketStockSettled && Array.isArray(order.items)
        ? order.items.filter(item => !item.managedPreorder) : order.items;
    return adjustOrderInventory(transaction, rawItems, "release");
}

/**
 * A webhook payload alone is not proof of payment. Look up the invoice for the
 * order and confirm with QPay's payment/check API before finalizing.
 */
async function verifyQPayPaymentForOrder(orderId: string, payload: Record<string, unknown>) {
    const [orderSnapshot, paymentSnapshot] = await Promise.all([
        db.collection(COLLECTIONS.orders).doc(orderId).get(),
        db.collection(COLLECTIONS.payments).doc(orderId).get(),
    ]);
    const paymentMethod = asString(orderSnapshot.get("paymentMethod"));
    if (!orderSnapshot.exists || (paymentMethod && paymentMethod !== "qpay")) {
        return { isPaid: false, paidAmount: null as number | null };
    }
    const session = orderSnapshot.get("paymentSession") as Record<string, unknown> | undefined;
    const orderInvoiceId = asString(session?.invoiceId);
    const paymentInvoiceId = asString(paymentSnapshot.get("invoiceId"));
    if (orderInvoiceId && paymentInvoiceId && orderInvoiceId !== paymentInvoiceId) {
        conflict("qpay_invoice_mismatch", "The saved QPay invoice does not match the order");
    }
    const invoiceId = orderInvoiceId || paymentInvoiceId;
    if (!invoiceId) {
        return { isPaid: false, paidAmount: null as number | null };
    }
    const payloadInvoiceId = asString(payload.invoice_id || payload.invoiceId);
    if (payloadInvoiceId && payloadInvoiceId !== invoiceId) {
        conflict("qpay_invoice_mismatch", "The QPay webhook invoice does not match the order");
    }
    return checkQPayInvoice(invoiceId);
}

function hasDispatchedInventory(orderData: Record<string, unknown>) {
    const status = asString(orderData.status);
    const handoffStatus = asString((orderData.deliveryJob as { handoff?: { status?: unknown } } | undefined)?.handoff?.status);
    return status === "shipped" || status === "delivered"
        || ["handed_to_boxfox", "in_transit", "delivered"].includes(handoffStatus);
}

// Keeps product soldCount in step with an order, by the backfill rule
// (scripts/backfill-product-stats.ts): an order's units count while it is
// paid and not cancelled (a full refund sets paymentStatus "refunded").
// The order's `soldCounted` mark says whether its units are in. Inside one
// transaction this reads the order's current state and moves the mark and
// the product counts to match, so it is safe to run late, twice, or after a
// cancel or refund that already committed.
// Best effort and outside the payment and refund transactions, so a stats
// write never blocks money moving; the backfill fixes a miss. Deleted
// products are skipped (a merge write would bring them back).
async function syncSoldCount(orderId: string) {
    const orderRef = db.collection(COLLECTIONS.orders).doc(orderId);
    try {
        const changed = await db.runTransaction(async (transaction) => {
            const order = await transaction.get(orderRef);
            if (!order.exists) {
                return false;
            }
            const shouldCount = asString(order.get("paymentStatus")) === "paid" && asString(order.get("status")) !== "cancelled";
            if (asBoolean(order.get("soldCounted")) === shouldCount) {
                return false;
            }
            const quantityByProduct = new Map<string, number>();
            for (const item of orderInventoryItems(order.get("items"))) {
                quantityByProduct.set(item.productId, (quantityByProduct.get(item.productId) ?? 0) + item.quantity);
            }
            const refs = [...quantityByProduct.keys()].map((productId) => db.collection(COLLECTIONS.products).doc(productId));
            const products = await Promise.all(refs.map((ref) => transaction.get(ref)));
            const sign = shouldCount ? 1 : -1;
            products.forEach((product, index) => {
                if (!product.exists) return;
                const soldCount = asNumber(product.get("soldCount")) + sign * (quantityByProduct.get(product.id) ?? 0);
                transaction.set(refs[index], { soldCount: Math.max(0, soldCount) }, { merge: true });
            });
            transaction.set(orderRef, { soldCounted: shouldCount }, { merge: true });
            return refs.length > 0;
        });
        if (changed) {
            invalidateCatalogCache();
        }
    } catch (error) {
        logger.warn("product_stats.sold_count_failed", { orderId, error });
    }
}

function automaticQPayRefund(orderId: string, amount: number, reason: string) {
    return RefundRequestSchema.parse({
        orderId,
        requestedBy: "system:qpay",
        reason,
        notes: null,
        amount,
        externalReference: null,
        status: "requested",
        createdAt: new Date().toISOString(),
        confirmedAt: null,
    });
}

async function recordAutomaticRefund(request: z.infer<typeof RefundRequestSchema>) {
    const { orderId, amount, reason } = request;
    logger.error("qpay_refund_required", { orderId, amount, reason });
    await writeOrderEvent(orderId, "refund_requested_automatically", { amount, reason });
}

async function finalizePaidOrder(
    orderId: string,
    paidAmount: number | null,
    options: { allowMissingAmount?: boolean; cancelOrder?: boolean; expectedInvoiceId?: string; expected?: ExpectedOrder } = {},
) {
    const orderRef = db.collection(COLLECTIONS.orders).doc(orderId);
    const paymentRef = db.collection(COLLECTIONS.payments).doc(orderId);
    const transactionResult = await db.runTransaction(async (transaction) => {
        const orderSnapshot = await transaction.get(orderRef);
        if (!orderSnapshot.exists) {
            notFound("Order not found");
        }

        const orderData = orderSnapshot.data() || {};
        checkOrderVersion(options.expected, orderData);
        if (options.expectedInvoiceId && orderData.paymentSession?.invoiceId !== options.expectedInvoiceId) {
            conflict("checkout_state_changed", "QPay invoice changed during settlement");
        }
        if (options.cancelOrder && hasDispatchedInventory(orderData)) {
            conflict("order_dispatched", "Dispatched goods require a return before cancellation");
        }
        // Legacy expiry released stock and coupons without closing the invoice.
        // Treat money received after that release like a late cancelled payment.
        const releasedCheckout = orderData.paymentMethod === "qpay"
            && orderData.status === "pending" && orderData.paymentStatus === "expired"
            && !hasReservedInventory(orderData);
        const orderStatus = options.cancelOrder || releasedCheckout ? "cancelled" : asString(orderData.status, "pending");
        const shouldFulfillPaidOrder = orderStatus !== "cancelled";
        const expectedTotal = Math.max(0, Math.round(asNumber(orderData.total)));
        if (asString(orderData.paymentStatus) === "refunded") {
            return {
                justFinalized: false,
                inventoryAdjusted: false,
                shouldPostProcess: false,
                underpaid: false,
                expectedTotal,
                orderData,
            };
        }
        if (asString(orderData.paymentStatus) === "paid") {
            return {
                justFinalized: false,
                inventoryAdjusted: false,
                shouldPostProcess: shouldFulfillPaidOrder,
                underpaid: false,
                expectedTotal,
                orderData,
            };
        }

        if (!shouldFulfillPaidOrder && needsBoxfoxCancellation(orderData)) {
            conflict("boxfox_cancellation_required", "Reconcile the existing delivery before closing payment");
        }

        // Only a verified cancellation can settle a partial receipt. It must
        // never qualify the order for fulfillment.
        const pending = orderData.qpayCancellationReceipt;
        if (pending && pending.invoiceId === orderData.paymentSession?.invoiceId
            && (!options.cancelOrder || paidAmount == null || paidAmount < pending.paidAmount)) {
            conflict("checkout_state_changed", "Finish the pending QPay cancellation before settlement");
        }
        const refundOnly = options.cancelOrder && options.expectedInvoiceId && paidAmount != null && paidAmount > 0;
        if (!refundOnly && paidAmount != null && expectedTotal > 0 && paidAmount < expectedTotal) {
            return {
                justFinalized: false,
                inventoryAdjusted: false,
                shouldPostProcess: false,
                underpaid: true,
                expectedTotal,
                orderData,
            };
        }

        if (
            expectedTotal > 0
            && paidAmount == null
            && !options.allowMissingAmount
        ) {
            conflict("payment_amount_mismatch", "Paid amount does not cover the order total");
        }

        // Reads first: Firestore wants every read before the first write.
        const coupons = await prepareOrderCouponSettlement(transaction, orderId, orderData);
        let inventoryAdjusted = false;
        if (shouldFulfillPaidOrder && !hasReservedInventory(orderData)) {
            inventoryAdjusted = await decrementOrderInventory(transaction, orderData.items);
        } else if (!shouldFulfillPaidOrder && hasReservedInventory(orderData)) {
            inventoryAdjusted = await incrementOrderInventory(transaction, orderData);
        }
        if (shouldFulfillPaidOrder) {
            coupons.markUsed();
        } else {
            coupons.release();
        }

        const paymentSession = {
            ...(orderData.paymentSession as Record<string, unknown> || {}),
            provider: "qpay",
            status: "paid",
            paidAmount,
            updatedAt: serverTimestamp(),
            expiresAt: (orderData.paymentSession as Record<string, unknown> | undefined)?.expiresAt ?? null,
        };

        const refundAmount = orderStatus === "cancelled"
            ? (paidAmount ?? expectedTotal)
            : paidAmount != null && paidAmount > expectedTotal
                ? paidAmount - expectedTotal
                : 0;
        const automaticRefundRequest = refundAmount > 0
            ? automaticQPayRefund(orderId, refundAmount, orderStatus === "cancelled"
                ? "QPay payment on a cancelled order"
                : "QPay payment exceeded the order total")
            : null;

        transaction.set(orderRef, {
            paymentStatus: "paid",
            status: shouldFulfillPaidOrder && orderStatus === "pending" ? "confirmed" : orderStatus,
            inventoryReserved: shouldFulfillPaidOrder,
            paymentSession,
            ...(automaticRefundRequest ? { refundRequest: automaticRefundRequest } : {}),
            updatedAt: serverTimestamp(),
        }, { merge: true });

        transaction.set(paymentRef, {
            orderId,
            provider: "qpay",
            status: "paid",
            paidAmount,
            ...(automaticRefundRequest ? { refundRequest: automaticRefundRequest } : {}),
            updatedAt: serverTimestamp(),
            confirmedAt: serverTimestamp(),
        }, { merge: true });

        return {
            justFinalized: true,
            inventoryAdjusted,
            shouldPostProcess: shouldFulfillPaidOrder,
            automaticRefundRequest,
            underpaid: false,
            expectedTotal,
            orderData,
        };
    });

    if (transactionResult.underpaid) {
        logger.warn("payment_amount_insufficient", {
            orderId,
            paidAmount,
            expectedTotal: transactionResult.expectedTotal,
        });
        const unchangedSnapshot = await orderRef.get();
        return mapOrder(orderId, unchangedSnapshot.data() || {});
    }

    if (transactionResult.inventoryAdjusted) {
        invalidateCatalogCache();
        if (!transactionResult.shouldPostProcess) {
            await triggerStockAlertsForReleasedItems(transactionResult.orderData.items);
        }
    }
    invalidateAdminDashboardCache();

    const updatedSnapshot = await orderRef.get();
    const updatedOrder = mapOrder(orderId, updatedSnapshot.data() || {});

    if (transactionResult.justFinalized) {
        await writeOrderEvent(orderId, "payment_paid", { paidAmount });
        if (updatedOrder.status === "cancelled" && asString(transactionResult.orderData.status) !== "cancelled") {
            await notifyOrderStatus(updatedOrder, "cancelled");
        }

        if (transactionResult.automaticRefundRequest) {
            await recordAutomaticRefund(transactionResult.automaticRefundRequest);
        }

        const expectedTotal = transactionResult.expectedTotal;
        if (paidAmount != null && expectedTotal > 0 && paidAmount !== expectedTotal) {
            logger.warn("payment_amount_mismatch", { orderId, paidAmount, expectedTotal });
            await writeOrderEvent(orderId, "payment_amount_mismatch", { paidAmount, expectedTotal });
        }
    }

    if (!transactionResult.shouldPostProcess) {
        return updatedOrder;
    }

    if (transactionResult.justFinalized) {
        await syncSoldCount(orderId);
        logger.info("admin_new_order_notify_triggered", {
            orderId,
            paymentStatus: updatedOrder.paymentStatus,
            status: updatedOrder.status,
        });
        await safelyNotifyAdminsOfNewOrder(updatedOrder);
    }

    return ensurePaidOrderPostProcessing(updatedOrder, {
        sendPushForConfirmation: transactionResult.justFinalized,
    });
}

async function expireUnpaidOrder(orderId: string, closedInvoiceId?: string) {
    const orderRef = db.collection(COLLECTIONS.orders).doc(orderId);
    const paymentRef = db.collection(COLLECTIONS.payments).doc(orderId);

    let releasedItems: unknown = null;
    const inventoryAdjusted = await db.runTransaction(async (transaction) => {
        const orderSnapshot = await transaction.get(orderRef);
        if (!orderSnapshot.exists) {
            return false;
        }

        const orderData = orderSnapshot.data() || {};
        const paymentStatus = asString(orderData.paymentStatus);
        const orderStatus = asString(orderData.status, "pending");
        if (paymentStatus === "paid" || paymentStatus === "refunded" || orderStatus === "delivered" || orderStatus === "cancelled") {
            return false;
        }

        const paymentSession = orderData.paymentSession as Record<string, unknown> | undefined;
        // Checkout may have attached an invoice since the reconciler read
        // this order. Never release its hold until that invoice is closed.
        const invoiceId = asString(paymentSession?.invoiceId);
        if (orderData.paymentMethod === "qpay" && invoiceId && invoiceId !== closedInvoiceId) {
            conflict("checkout_state_changed", "QPay invoice changed during expiry");
        }

        if (orderData.qpayCancellationReceipt?.invoiceId === invoiceId) {
            conflict("checkout_state_changed", "Settle the received payment before expiry");
        }

        const coupons = await prepareOrderCouponSettlement(transaction, orderId, orderData);
        let didAdjustInventory = false;
        if (hasReservedInventory(orderData)) {
            didAdjustInventory = await incrementOrderInventory(transaction, orderData);
            releasedItems = orderData.items;
        }
        coupons.release();

        const orderUpdate: Record<string, unknown> = {
            paymentStatus: "expired",
            status: "cancelled",
            inventoryReserved: false,
            paymentSession: {
                ...(paymentSession || {}),
                status: "expired",
                updatedAt: serverTimestamp(),
            },
            updatedAt: serverTimestamp(),
        };

        transaction.set(orderRef, orderUpdate, { merge: true });
        transaction.set(paymentRef, {
            status: "expired",
            updatedAt: serverTimestamp(),
        }, { merge: true });
        return didAdjustInventory;
    });
    if (inventoryAdjusted) {
        invalidateCatalogCache();
        await triggerStockAlertsForReleasedItems(releasedItems);
    }
    invalidateAdminDashboardCache();
}

// True once the order's QPay payment window (paymentSession.expiresAt, or
// createdAt + the default window for old orders) has passed.
function isOrderPaymentExpired(orderData: Record<string, unknown>) {
    const session = orderData.paymentSession as Record<string, unknown> | undefined;
    const expiresAtMs = Date.parse(asString(session?.expiresAt));
    return Number.isFinite(expiresAtMs)
        ? expiresAtMs <= Date.now()
        : isPaymentExpired(isoTimestamp(orderData.createdAt));
}

// Checks a QPay invoice. "missing" means QPay no longer knows it (we deleted
// it before). Any other QPay failure is thrown.
async function checkQPayInvoiceState(invoiceId: string) {
    try {
        return { missing: false, ...(await checkQPayInvoice(invoiceId)) };
    } catch (error) {
        if (error instanceof HttpError && error.code === QPAY_INVOICE_NOT_FOUND) {
            return { missing: true, isPaid: false, paidAmount: null };
        }
        throw error;
    }
}

// A provider delete may have succeeded before our recheck failed. Retry that
// closure, and use the same path when the local payment window runs out.
function qpayClosureReason(orderData: Record<string, unknown>) {
    if (orderData.status === "cancelled" || orderData.status === "delivered") return null;
    if (orderData.paymentStatus === "expired") return "payment_expired";
    if (!["pending", "awaiting_payment", "failed"].includes(asString(orderData.paymentStatus, "pending"))) return null;
    if (orderData.qpayCancellationReceipt) return "staff_cancellation_pending";
    if (orderData.qpayInvoiceDeletedAt) return "invoice_already_deleted";
    return isOrderPaymentExpired(orderData) ? "payment_expired" : null;
}

function finishQPayClosure(orderId: string, reason: string) {
    return closeUnpaidQPayOrder(orderId, {
        actorUid: "system:qpay",
        reason,
        missingInvoiceIsClosed: true,
    });
}

// QPay invoices have no expiry. Check, delete, then check again before
// releasing stock because a payment can land during the delete. Persist the
// delete so the next status poll or reconciliation can finish a failed recheck.
async function closeQPayInvoice(
    current: FirebaseFirestore.DocumentSnapshot,
    invoiceId: string,
    options: { missingInvoiceIsClosed: boolean; staffCancel?: boolean; requirePaid?: boolean },
) {
    const saved = current.get("qpayCancellationReceipt");
    let received = saved?.invoiceId === invoiceId ? asNumber(saved.paidAmount) : 0;
    const first = await checkQPayInvoiceState(invoiceId);
    if (options.requirePaid && !first.isPaid && !received) {
        conflict("qpay_payment_not_verified", "QPay has not verified this order as paid");
    }
    if (first.missing && !options.missingInvoiceIsClosed && !current.get("qpayInvoiceDeletedAt") && !received) {
        serviceUnavailable(QPAY_INVOICE_NOT_FOUND, `QPay does not know invoice ${invoiceId}`);
    }
    const amount = first.paidAmount;
    const partial = amount != null && amount > 0 && amount < asNumber(current.get("total"));
    if (first.isPaid && !received && (!options.staffCancel || !partial)) return first;
    if (first.isPaid && (amount == null || amount <= 0)) {
        conflict("payment_amount_mismatch", "Cannot verify the amount received during cancellation");
    }
    // A partially paid invoice may still accept more money. Save the verified
    // amount before DELETE because QPay may forget the invoice immediately.
    async function saveReceipt(amount: number) {
        return db.runTransaction(async (transaction) => {
            const latest = await transaction.get(current.ref);
            const data = latest.data() || {};
            if (data.paymentSession?.invoiceId !== invoiceId || hasDispatchedInventory(data)
                || data.paymentStatus === "paid" || data.paymentStatus === "refunded") {
                conflict("checkout_state_changed", "Order changed during partial payment cancellation");
            }
            const previous = data.qpayCancellationReceipt;
            const paidAmount = Math.max(amount, previous?.invoiceId === invoiceId ? asNumber(previous.paidAmount) : 0);
            transaction.set(current.ref, { qpayCancellationReceipt: { invoiceId, paidAmount } }, { merge: true });
            return paidAmount;
        });
    }
    if (first.isPaid && amount != null && amount > received) {
        received = await saveReceipt(amount);
    }
    // A top-up may have made the invoice fully paid and no longer deletable.
    // A verified full receipt is sufficient even after an earlier failed DELETE.
    if (received > 0 && received >= asNumber(current.get("total"))) {
        return { isPaid: true, paidAmount: received };
    }
    if (first.missing || (received && current.get("qpayInvoiceDeletedAt"))) {
        return received ? { isPaid: true, paidAmount: received } : first;
    }

    await cancelQPayInvoice(invoiceId);
    await db.runTransaction(async (transaction) => {
        const latest = await transaction.get(current.ref);
        if (latest.data()?.paymentSession?.invoiceId !== invoiceId) {
            conflict("checkout_state_changed", "QPay invoice changed during closure");
        }
        transaction.set(current.ref, {
            qpayInvoiceDeletedAt: new Date().toISOString(),
            updatedAt: serverTimestamp(),
        }, { merge: true });
    });
    const second = await checkQPayInvoiceState(invoiceId);
    if ((options.staffCancel || received) && second.isPaid && second.paidAmount != null && second.paidAmount > received) {
        received = await saveReceipt(second.paidAmount);
    }
    if (received && (!second.isPaid || (second.paidAmount != null && second.paidAmount < received))) {
        return { isPaid: true, paidAmount: received };
    }
    return second;
}

async function closeUnpaidQPayOrder(
    orderId: string,
    options: { actorUid: string; reason: string; missingInvoiceIsClosed: boolean },
): Promise<{ outcome: "paid" | "closed"; order: Order }> {
    const orderRef = db.collection(COLLECTIONS.orders).doc(orderId);
    const current = await orderRef.get();
    const invoiceId = asString((current.get("paymentSession") as Record<string, unknown> | undefined)?.invoiceId);
    if (!invoiceId) {
        conflict("qpay_invoice_missing", "QPay invoice is missing");
    }
    const payment = await closeQPayInvoice(current, invoiceId, options);
    if (payment.isPaid) {
        const order = await finalizePaidOrder(orderId, payment.paidAmount, {
            expectedInvoiceId: invoiceId,
            cancelOrder: current.get("qpayCancellationReceipt")?.invoiceId === invoiceId,
        });
        return { outcome: "paid", order };
    }

    await expireUnpaidOrder(orderId, invoiceId);
    const snapshot = await orderRef.get();
    const order = mapOrder(orderId, snapshot.data() || {});
    // A webhook may have finalized the payment while we were talking to QPay.
    if (order.paymentStatus === "paid") {
        return { outcome: "paid", order };
    }
    await writeOrderEvent(orderId, "checkout_cancelled", { actorUid: options.actorUid, reason: options.reason });
    return { outcome: "closed", order };
}

const CHECKOUT_IN_PROGRESS_MESSAGE = "Өөр захиалга үүсгэж байна. Түр хүлээгээд дахин оролдоно уу.";

// QPay checkout runs at most once at a time per customer, across instances:
// a Firestore lease doc per uid covers the earlier-order check through invoice
// creation. A second checkout meanwhile gets a retryable 409
// checkout_in_progress. QPay calls can outlast the lease, so the handler calls
// keepLease() right before creating the invoice: it renews the lease, or stops
// with the same 409 if another checkout took it after it expired. A crashed
// instance blocks this customer for at most the 70s lease.
async function withCustomerCheckoutLease<T>(userId: string, handler: (keepLease: () => Promise<void>) => Promise<T>) {
    const lease = await acquireJobLease(`checkout_qpay_${hashValue(userId)}`, 70_000);
    if (!lease) {
        conflict("checkout_in_progress", CHECKOUT_IN_PROGRESS_MESSAGE);
    }
    const keepLease = async () => {
        if (!(await lease.renew())) {
            conflict("checkout_in_progress", CHECKOUT_IN_PROGRESS_MESSAGE);
        }
    };
    try {
        return await handler(keepLease);
    } finally {
        await lease.release().catch((error) => logger.warn("checkout.lease_release_failed", { userId, error }));
    }
}

// One open QPay invoice per customer. Before a checkout makes a new invoice,
// close every other unpaid QPay order of this customer that has an invoice.
// - An earlier order that turns out paid blocks the new checkout with 409
//   earlier_order_paid (details.orderId) so the app can show that order.
// - If QPay cannot answer for an earlier order, nothing new is created
//   (409 earlier_order_unresolved); the app can retry later.
// - Past its payment window, an invoice QPay no longer knows counts as
//   closed, so a deleted-but-unsaved cancel does not block forever.
// Callers hold the customer's checkout lease (withCustomerCheckoutLease), so
// two checkouts cannot both pass this check before either has an invoice.
// Pass `earlier` from findEarlierQPayOrders when the caller already looked.
async function closeEarlierQPayOrders(userId: string, newOrderId: string, earlier?: EarlierQPayOrder[]) {
    const openOrders = earlier ?? await findEarlierQPayOrders(userId, newOrderId);
    const results = await Promise.all(openOrders.map(async ({ orderId, expired }) => {
        try {
            const { outcome } = await closeUnpaidQPayOrder(orderId, {
                actorUid: userId,
                reason: "replaced_by_new_checkout",
                missingInvoiceIsClosed: expired,
            });
            return { orderId, outcome };
        } catch (error) {
            logger.warn("checkout.earlier_order_unresolved", { orderId, newOrderId, error });
            return { orderId, outcome: "unresolved" as const };
        }
    }));

    const paid = results.find((result) => result.outcome === "paid");
    if (paid) {
        conflict("earlier_order_paid", "Таны өмнөх захиалгын төлбөр төлөгдсөн байна. Захиалгын түүхээ шалгана уу.", { orderId: paid.orderId });
    }
    const unresolved = results.find((result) => result.outcome === "unresolved");
    if (unresolved) {
        conflict("earlier_order_unresolved", "Өмнөх захиалгын төлбөрийг шалгаж чадсангүй. Түр хүлээгээд дахин оролдоно уу.", { orderId: unresolved.orderId });
    }
}

type EarlierQPayOrder = Awaited<ReturnType<typeof findEarlierQPayOrders>>[number];

// This customer's other unpaid QPay orders that have an invoice, with the
// stock each one holds (heldStock, for resolveCheckoutProducts).
async function findEarlierQPayOrders(userId: string, newOrderId: string) {
    const snapshot = await db.collection(COLLECTIONS.orders).where("userId", "==", userId).get();
    return snapshot.docs.flatMap((doc) => {
        const data = doc.data() || {};
        const invoiceId = asString((data.paymentSession as Record<string, unknown> | undefined)?.invoiceId);
        const status = asString(data.status);
        const paymentStatus = asString(data.paymentStatus);
        const isOpen = doc.id !== newOrderId
            && asString(data.paymentMethod) === "qpay"
            && invoiceId.length > 0
            && status !== "cancelled" && status !== "delivered"
            && paymentStatus !== "paid" && paymentStatus !== "refunded";
        if (!isOpen) return [];
        const heldItems = hasReservedInventory(data) ? orderInventoryItems(data.items) : [];
        return [{ orderId: doc.id, expired: isOrderPaymentExpired(data), heldItems }];
    });
}

function heldStockOf(orders: EarlierQPayOrder[]) {
    const held = new Map<string, number>();
    for (const item of orders.flatMap((order) => order.heldItems)) {
        const key = stockLineKey(item.productId, item.size);
        held.set(key, (held.get(key) ?? 0) + item.quantity);
    }
    return held;
}

const BoxfoxCancellationProof = z.object({
    expectedExternalId: z.string().trim().min(1).max(256).nullable(),
    cancellationReference: z.string().trim().min(1).max(256),
    verifiedCancelled: z.literal(true),
}).strict();

async function cancelOrderDelivery(
    orderId: string,
    deliveryJob: Record<string, unknown>,
    proof?: z.infer<typeof BoxfoxCancellationProof> & { verifiedBy: string },
) {
    const existingHandoff = deliveryJob.handoff && typeof deliveryJob.handoff === "object"
        ? deliveryJob.handoff as Record<string, unknown>
        : null;
    const cancelledHandoff = existingHandoff
        ? {
            ...existingHandoff,
            status: handoffStatusFromDeliveryStatus("cancelled"),
            updatedAt: new Date().toISOString(),
        }
        : null;
    const jobRef = db.collection(COLLECTIONS.deliveryJobs).doc(orderId);
    const orderRef = db.collection(COLLECTIONS.orders).doc(orderId);
    const latest = await jobRef.get();
    const externalId = asString(latest.get("externalId")) || asString(deliveryJob.externalId);
    const status = latest.get("status") || deliveryJob.status;
    const canRecoverByMarker = latest.get("v3Submitted") === true;
    let pending = status === "sent" && !externalId;
    let deletedId = "";
    if (!proof && (externalId || canRecoverByMarker) && status !== "cancelled") {
        try {
            const provisional = latest.get("callbackOnly") === true && latest.get("externalId") === externalId;
            const source = !externalId ? "submission" : provisional ? "callback" : "order";
            const result = currentBoxfoxConfig().enabled ? await deleteBoxfoxOrder(externalId, orderId, source) : null;
            pending = !result?.deleted;
            if (result?.deleted) deletedId = asString(result.sid);
        } catch {
            pending = true;
        }
    }
    const outcome = await db.runTransaction(async transaction => {
        const [current, order] = await Promise.all([transaction.get(jobRef), transaction.get(orderRef)]);
        const data = order.data() || {};
        const stored = asString(current.get("externalId")) || asString(data.deliveryJob?.externalId);
        if (proof) {
            if (data.status !== "cancelled" || data.deliveryOption !== "delivery" || hasDispatchedInventory(data)
                || current.get("provider") !== "boxfox" || current.get("status") !== "failed_terminal"
                || (!stored && !hasBoxfoxSubmission(current))
                || current.get("lastError") !== BOXFOX_CANCELLATION_UNCONFIRMED || current.get("courierReturned")
                || data.deliveryJob?.status !== "failed_terminal" || (stored || null) !== proof.expectedExternalId
                || (asString(data.deliveryJob?.externalId) || null) !== proof.expectedExternalId) {
                conflict("boxfox_resolution_stale", "Refresh and verify the unconfirmed cancellation before resolving it");
            }
        } else if (current.get("status") === "cancelled" && data.deliveryJob?.status === "cancelled"
            && !hasReservedInventory(data)) {
            return { uncertain: false, releasedItems: null };
        }
        const handle = stored === externalId && deletedId ? deletedId : stored;
        const uncertain = !proof && (pending || (stored !== externalId && stored !== deletedId)
            || (!handle && hasBoxfoxSubmission(current)));
        const cancelledJob = {
            ...(data.deliveryJob || deliveryJob),
            externalId: handle || null,
            status: uncertain ? "failed_terminal" : "cancelled",
            lastError: uncertain ? BOXFOX_CANCELLATION_UNCONFIRMED : null,
            nextRetryAt: null,
            processingLeaseUntil: null,
            handoff: cancelledHandoff,
            updatedAt: serverTimestamp(),
        };
        const release = !uncertain && data.status === "cancelled" && hasReservedInventory(data) && !hasDispatchedInventory(data);
        const releasedItems = release && await incrementOrderInventory(transaction, data) ? data.items : null;
        transaction.set(jobRef, {
            ...cancelledJob,
            ...(deletedId ? { callbackOnly: false } : {}),
            ...(proof ? { cancellationVerification: { ...proof, verifiedAt: serverTimestamp() } } : {}),
        }, { merge: true });
        transaction.set(orderRef, { deliveryJob: cancelledJob, ...(release ? { inventoryReserved: false } : {}) }, { merge: true });
        if (proof) {
            transaction.set(db.collection(COLLECTIONS.auditLogs).doc(), {
                actorUid: proof.verifiedBy, actorRole: "admin", action: "boxfox_cancellation_verified",
                targetType: "order", targetId: orderId, payload: proof, createdAt: serverTimestamp(),
            });
        }
        return { uncertain, releasedItems };
    });
    if (outcome.uncertain) logger.warn("delivery.cancellation_failed", { orderId });
    if (outcome.releasedItems) {
        invalidateCatalogCache();
        await triggerStockAlertsForReleasedItems(outcome.releasedItems);
    }
}

async function confirmOrderRefund(orderId: string, requestedStatus: Order["status"]) {
    const orderRef = db.collection(COLLECTIONS.orders).doc(orderId);
    const paymentRef = db.collection(COLLECTIONS.payments).doc(orderId);
    const result = await db.runTransaction(async (transaction) => {
        const [orderSnapshot, paymentSnapshot] = await Promise.all([
            transaction.get(orderRef),
            transaction.get(paymentRef),
        ]);
        if (!orderSnapshot.exists) {
            notFound("Order not found");
        }
        const orderData = orderSnapshot.data() || {};
        const previousStatus = asString(orderData.status, "pending");
        if (!orderData.refundRequest || typeof orderData.refundRequest !== "object") {
            badRequest("refund_request_required", "A refund request must exist before confirming a refund");
        }
        const refundRequest = RefundRequestSchema.parse(orderData.refundRequest);
        if (!refundRequest.externalReference?.trim()) {
            badRequest("refund_reference_required", "Refund confirmation requires an external settlement reference");
        }
        if (refundRequest.status === "confirmed") {
            return { newlyConfirmed: false, previousStatus, releasedItems: null as unknown };
        }
        if (asString(orderData.paymentStatus) !== "paid") {
            badRequest("refund_not_allowed", "Refund confirmation requires a paid order");
        }
        const paymentSession = orderData.paymentSession && typeof orderData.paymentSession === "object"
            ? orderData.paymentSession as Record<string, unknown>
            : null;
        const paidAmount = asNumber(paymentSnapshot.get("paidAmount"), asNumber(paymentSession?.paidAmount));
        const receivedAmount = paidAmount > 0 ? paidAmount : asNumber(orderData.total);
        const refundAmount = refundRequest.amount ?? asNumber(orderData.total);
        const priorAmount = asNumber(orderData.priorConfirmedRefund?.amount);
        const outstanding = receivedAmount - priorAmount;
        if (refundAmount <= 0 || refundAmount > outstanding) {
            badRequest("refund_amount_invalid", "Refund amount must not exceed the received payment");
        }
        const fullyRefunded = refundAmount === outstanding;
        const goodsDispatched = hasDispatchedInventory(orderData);
        let nextStatus = previousStatus;
        if (fullyRefunded && !goodsDispatched) {
            if (requestedStatus !== "cancelled") {
                badRequest("refund_requires_cancellation", "Fully refunded unshipped orders must be cancelled");
            }
            nextStatus = "cancelled";
        } else if (requestedStatus !== previousStatus && requestedStatus !== "cancelled") {
            conflict("refund_fulfillment_unchanged", "Refund settlement cannot advance fulfillment");
        }
        let releasedItems: unknown = null;
        // Record a settled refund even if the owning courier API is offline.
        // cancelOrderDelivery keeps stock held until cancellation is confirmed.
        const releaseNow = nextStatus === "cancelled" && !goodsDispatched && !needsBoxfoxCancellation(orderData);
        if (releaseNow && hasReservedInventory(orderData)) {
            if (await incrementOrderInventory(transaction, orderData)) {
                releasedItems = orderData.items;
            }
        }
        const paymentStatus = fullyRefunded ? "refunded" : "paid";
        const confirmedRefund = {
            ...refundRequest,
            externalReference: refundRequest.externalReference.trim(),
            status: "confirmed",
            confirmedAt: new Date().toISOString(),
        };
        const updatedAt = serverTimestamp();
        transaction.set(orderRef, {
            status: nextStatus,
            paymentStatus,
            refundRequest: confirmedRefund,
            ...(paymentSession ? { paymentSession: { ...paymentSession, status: paymentStatus, updatedAt } } : {}),
            ...(releaseNow ? { inventoryReserved: false } : {}),
            ...deletedCustomerOrderDataPatch(orderData.userId, nextStatus),
            updatedAt,
        }, { merge: true });
        transaction.set(paymentRef, {
            status: paymentStatus,
            refundRequest: confirmedRefund,
            updatedAt,
        }, { merge: true });
        return { newlyConfirmed: true, previousStatus, releasedItems };
    });
    if (result.releasedItems) {
        invalidateCatalogCache();
        await triggerStockAlertsForReleasedItems(result.releasedItems);
    }
    const updated = await orderRef.get();
    return { ...result, order: mapOrder(updated.id, updated.data() || {}) };
}

// Memoize one public response per route. The source object changes on a
// reload, and the base URL controls which thumbnail links are safe to reuse.
// reply.serialize runs the route's normal response validation on each miss.
function publicCatalogJson() {
    let last: { source: object; baseUrl: string; body: ReturnType<FastifyReply["serialize"]> } | undefined;
    return (reply: FastifyReply, source: object, baseUrl: string, build: () => unknown) => {
        if (last?.source !== source || last.baseUrl !== baseUrl) {
            last = { source, baseUrl, body: reply.serialize(build()) };
        }
        return reply.type("application/json; charset=utf-8").send(last.body);
    };
}

export async function registerRoutes(app: FastifyInstance, options: { skipBootstrapping?: boolean } = {}) {
    const sendCatalog = publicCatalogJson();
    const sendHome = publicCatalogJson();
    if (!options.skipBootstrapping) {
        await ensureDefaultHomeSettings();
        await ensureDefaultMobileSettings();
    }

    app.get("/healthz", {
        schema: {
            tags: ["System"],
            response: {
                200: z.object({ ok: z.literal(true) }),
            },
        },
    }, async () => ({ ok: true as const }));

    app.post("/v1/session/bootstrap", {
        schema: {
            tags: ["Session"],
            response: {
                200: BootstrapResponseSchema,
                401: ErrorResponseSchema,
            },
        },
    }, async (request) => {
        const viewer = requireViewer(request);
        const [profileSnapshot, homeSnapshot, prefs, mobileSnapshot, notificationsSnapshot] = await Promise.all([
            ensureViewerProfile(viewer),
            homeSettingsRef().get(),
            getNotificationPreferences(viewer.uid),
            mobileSettingsRef().get(),
            db.collection(COLLECTIONS.notifications)
                .where("userId", "==", viewer.uid)
                .where("isRead", "==", false)
                .get(),
        ]);

        const mobileData = mobileSnapshot.data() || {};
        const appConfigDefaults = currentAppConfigDefaults();
        return BootstrapResponseSchema.parse({
            profile: mapUserProfile(viewer.uid, profileSnapshot.data() || {}),
            homeSettings: mapHomeSettings(homeSnapshot.data() || {}),
            notificationPreferences: prefs,
            unreadNotificationCount: notificationsSnapshot.size,
            appConfig: {
                minimumAppVersion: asString(mobileData.minimumAppVersion, appConfigDefaults.minimumAppVersion),
                latestAppVersion: asString(mobileData.latestAppVersion, appConfigDefaults.latestAppVersion),
                forceUpdate: asBoolean(mobileData.forceUpdate, appConfigDefaults.forceUpdate),
                algoliaAppId: asString(mobileData.algoliaAppId, appConfigDefaults.algoliaAppId),
                algoliaSearchApiKey: asString(mobileData.algoliaSearchApiKey, appConfigDefaults.algoliaSearchApiKey),
            },
        });
    });

    app.post("/v1/admin/bootstrap-allowlisted", {
        schema: {
            tags: ["Admin"],
            response: {
                200: SuccessResponseSchema,
                403: ErrorResponseSchema,
            },
        },
    }, async (request) => {
        const viewer = requireViewer(request);
        const role = await lookupAllowlistRole(viewer.phone);
        if (!role) {
            forbidden("This account is not allowlisted for admin access");
        }
        await grantAllowlistedAccess(viewer, role);
        return { ok: true as const };
    });

    app.get("/v1/admin/allowlist", {
        schema: {
            tags: ["Admin"],
            response: {
                200: AdminAllowlistListResponseSchema,
            },
        },
    }, async (request) => {
        requireRole(request, ["admin"]);
        await ensureAllowlistSeeded();
        const snapshot = await db.collection(COLLECTIONS.adminAllowlist).get();
        return snapshot.docs
            .map((doc) => mapAllowlistEntry(doc))
            .sort((a, b) => a.phone.localeCompare(b.phone));
    });

    app.post("/v1/admin/allowlist", {
        schema: {
            tags: ["Admin"],
            body: AdminAllowlistMutationSchema,
            response: {
                200: AdminAllowlistEntrySchema,
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, ["admin"]);
        const body = AdminAllowlistMutationSchema.parse(request.body);
        const normalizedPhone = normalizePhone(body.phone);
        if (!normalizedPhone.startsWith("+976")) {
            badRequest("invalid_phone", "Phone must be a valid Mongolian number");
        }

        return withAdminIdempotency(request, viewer.uid, "admin:allowlist:upsert", async () => {
            const ref = allowlistRef(normalizedPhone);
            const existing = await ref.get();
            const userRecord = await getAuthUserByPhoneOrNull(normalizedPhone);
            if (userRecord) {
                await grantAllowlistedAccess(
                    {
                        uid: userRecord.uid,
                        phone: normalizedPhone,
                        email: userRecord.email || null,
                        role: viewer.role,
                    },
                    body.role,
                    {
                        uid: viewer.uid,
                        role: viewer.role,
                    },
                );
            }

            await ref.set({
                phone: normalizedPhone,
                role: body.role,
                addedByUid: existing.exists ? existing.get("addedByUid") || viewer.uid : viewer.uid,
                addedByPhone: existing.exists ? existing.get("addedByPhone") || viewer.phone : viewer.phone,
                createdAt: existing.exists ? existing.get("createdAt") || serverTimestamp() : serverTimestamp(),
                updatedAt: serverTimestamp(),
            }, { merge: true });

            await writeAuditLog({
                actorUid: viewer.uid,
                actorRole: viewer.role,
                action: existing.exists ? "allowlist_entry_updated" : "allowlist_entry_added",
                targetType: "allowlist",
                targetId: normalizedPhone,
                payload: {
                    phone: normalizedPhone,
                    role: body.role,
                },
            });

            const refreshed = await ref.get();
            return mapAllowlistEntry(refreshed);
        });
    });

    app.delete("/v1/admin/allowlist/:phone", {
        schema: {
            tags: ["Admin"],
            params: z.object({ phone: z.string().min(1) }),
            response: {
                200: SuccessResponseSchema,
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, ["admin"]);
        const { phone } = request.params as { phone: string };
        const normalizedPhone = normalizePhone(decodeURIComponent(phone));
        if (!normalizedPhone.startsWith("+976")) {
            badRequest("invalid_phone", "Phone must be a valid Mongolian number");
        }
        if (normalizedPhone === viewer.phone) {
            badRequest("self_revoke_forbidden", "You cannot remove your own admin access");
        }

        return withAdminIdempotency(request, viewer.uid, "admin:allowlist:revoke", async () => {
            await revokeAllowlistedAccessByPhone(viewer.uid, viewer.role, normalizedPhone);
            await allowlistRef(normalizedPhone).delete();
            await writeAuditLog({
                actorUid: viewer.uid,
                actorRole: viewer.role,
                action: "allowlist_entry_removed",
                targetType: "allowlist",
                targetId: normalizedPhone,
                payload: {
                    phone: normalizedPhone,
                },
            });
            return { ok: true as const };
        });
    });

    app.get("/v1/admin/session", {
        schema: {
            tags: ["Session"],
            response: {
                200: AdminSessionResponseSchema,
                401: ErrorResponseSchema,
                403: ErrorResponseSchema,
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, ["staff", "admin"]);
        const profileSnapshot = await ensureViewerProfile(viewer);
        const fcmToken = readRequestHeader(request.headers, "x-fcm-device-token");
        if (fcmToken) {
            const registration = await registerDeviceInstallation({
                userId: viewer.uid,
                token: fcmToken,
                platform: "ios",
                appId: ADMIN_IOS_APP_ID,
            });
            logger.info("admin_session_fcm_register", {
                userId: viewer.uid,
                appId: ADMIN_IOS_APP_ID,
                installationId: registration.id,
            });
        }

        return AdminSessionResponseSchema.parse({
            profile: mapUserProfile(viewer.uid, profileSnapshot.data() || {}),
            canRecordSales: canRecordSales(viewer.role, profileSnapshot.data()),
        });
    });

    app.post("/v1/admin/device-installation", {
        schema: {
            tags: ["Admin"],
            body: z.object({
                token: z.string().min(1),
                platform: z.enum(["ios", "android"]).default("ios"),
            }),
            response: {
                200: z.object({
                    id: z.string(),
                    tokenHash: z.string(),
                    isActive: z.boolean(),
                    adminAppId: z.string(),
                }),
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, ["staff", "admin"]);
        const body = z.object({
            token: z.string().min(1),
            platform: z.enum(["ios", "android"]).default("ios"),
        }).parse(request.body);
        const registration = await registerDeviceInstallation({
            userId: viewer.uid,
            token: body.token,
            platform: body.platform,
            appId: ADMIN_IOS_APP_ID,
        });
        logger.info("admin_device_installation_register_via_admin_route", {
            userId: viewer.uid,
            appId: ADMIN_IOS_APP_ID,
            platform: body.platform,
            installationId: registration.id,
        });
        return {
            ...registration,
            adminAppId: ADMIN_IOS_APP_ID,
        };
    });

    app.get("/v1/admin/push-registration", {
        schema: {
            tags: ["Admin"],
            response: {
                200: z.object({
                    adminAppId: z.string(),
                    customerAppId: z.string(),
                    adminInstallationCount: z.number().int().nonnegative(),
                    customerInstallationCount: z.number().int().nonnegative(),
                    pushReadyInstallationCount: z.number().int().nonnegative(),
                    activeInstallationCount: z.number().int().nonnegative(),
                    registeredAppIds: z.array(z.string()),
                }),
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, ["staff", "admin"]);
        const adminStats = await countActiveDeviceInstallations(viewer.uid, [ADMIN_IOS_APP_ID]);
        const customerStats = await countActiveDeviceInstallations(viewer.uid, [CUSTOMER_IOS_APP_ID]);
        const pushReadyStats = await countActiveDeviceInstallations(viewer.uid, [ADMIN_IOS_APP_ID, CUSTOMER_IOS_APP_ID]);
        const allStats = await countActiveDeviceInstallations(viewer.uid);
        const payload = {
            adminAppId: ADMIN_IOS_APP_ID,
            customerAppId: CUSTOMER_IOS_APP_ID,
            adminInstallationCount: adminStats.matchedInstallationCount,
            customerInstallationCount: customerStats.matchedInstallationCount,
            pushReadyInstallationCount: pushReadyStats.matchedInstallationCount,
            activeInstallationCount: allStats.activeInstallationCount,
            registeredAppIds: allStats.appIds,
        };
        logger.info("admin_push_registration_status", {
            userId: viewer.uid,
            ...payload,
        });
        return payload;
    });

    app.post("/v1/admin/push-registration/test", {
        schema: {
            tags: ["Admin"],
            response: {
                200: z.object({
                    orderId: z.string(),
                    adminAppId: z.string(),
                    adminInstallationCount: z.number().int().nonnegative(),
                    customerInstallationCount: z.number().int().nonnegative(),
                    pushReadyInstallationCount: z.number().int().nonnegative(),
                    successCount: z.number().int().nonnegative(),
                    failureCount: z.number().int().nonnegative(),
                    usedFallbackPush: z.boolean(),
                    delivered: z.boolean(),
                    reason: z.string(),
                }),
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, ["staff", "admin"]);
        const orderId = `test_${Date.now()}`;
        const title = "Шинэ захиалга (тест)";
        const body = "Тест мэдэгдэл — захиалга нээхийг шалгана уу.";
        const payload = buildAdminNewOrderPayload({ id: orderId, total: 1 } as Order);
        const targetedAppIds = [ADMIN_IOS_APP_ID, CUSTOMER_IOS_APP_ID];
        const scopeUserIds = await expandUserIdsBySharedPhone(viewer.uid);
        const adminStats = await countActiveDeviceInstallations(viewer.uid, [ADMIN_IOS_APP_ID], scopeUserIds);
        const customerStats = await countActiveDeviceInstallations(viewer.uid, [CUSTOMER_IOS_APP_ID], scopeUserIds);
        const pushReadyStats = await countActiveDeviceInstallations(viewer.uid, targetedAppIds, scopeUserIds);

        let push = await sendPushNotification({
            userId: viewer.uid,
            title,
            body,
            type: "system",
            payload,
            appIds: targetedAppIds,
            userIds: scopeUserIds,
        });
        let usedFallbackPush = false;
        let successCount = asNumber((push as { successCount?: number }).successCount, 0);
        const skippedByPreference = Boolean((push as { skippedByPreference?: boolean }).skippedByPreference);
        if (successCount === 0 && !skippedByPreference) {
            usedFallbackPush = true;
            const fallbackPush = await sendPushNotification({
                userId: viewer.uid,
                title,
                body,
                type: "system",
                payload,
                userIds: scopeUserIds,
            });
            successCount = asNumber((fallbackPush as { successCount?: number }).successCount, 0);
        }

        const reason = pushReadyStats.matchedInstallationCount === 0
            ? "no_push_ready_installation"
            : (successCount === 0 ? "push_delivery_failed" : "ok");
        const result = {
            orderId,
            adminAppId: ADMIN_IOS_APP_ID,
            adminInstallationCount: adminStats.matchedInstallationCount,
            customerInstallationCount: customerStats.matchedInstallationCount,
            pushReadyInstallationCount: pushReadyStats.matchedInstallationCount,
            successCount,
            failureCount: asNumber((push as { failureCount?: number }).failureCount, 0),
            usedFallbackPush,
            delivered: successCount > 0,
            reason,
        };
        logger.info("admin_new_order_test_push", {
            userId: viewer.uid,
            ...result,
        });
        return result;
    });

    app.get("/v1/me", {
        schema: {
            tags: ["Profile"],
            response: {
                200: UserProfileSchema,
            },
        },
    }, async (request) => {
        const viewer = requireViewer(request);
        const snapshot = await db.collection(COLLECTIONS.users).doc(viewer.uid).get();
        if (!snapshot.exists) {
            notFound("Profile not found");
        }
        return mapUserProfile(snapshot.id, snapshot.data() || {});
    });

    app.put("/v1/me", {
        schema: {
            tags: ["Profile"],
            body: UpsertProfileRequestSchema,
            response: {
                200: UserProfileSchema,
            },
        },
    }, async (request) => {
        const viewer = requireViewer(request);
        const body = UpsertProfileRequestSchema.parse(request.body);
        const ref = db.collection(COLLECTIONS.users).doc(viewer.uid);
        await ref.set({
            ...body,
            updatedAt: serverTimestamp(),
        }, { merge: true });
        const snapshot = await ref.get();
        return mapUserProfile(snapshot.id, snapshot.data() || {});
    });

    app.delete("/v1/me", {
        schema: {
            tags: ["Profile"],
            response: {
                200: SuccessResponseSchema,
                401: ErrorResponseSchema,
            },
        },
    }, async (request) => {
        const viewer = requireViewer(request);
        await deleteCustomerAccountData(viewer.uid);
        try {
            await auth.deleteUser(viewer.uid);
        } catch (error) {
            if (!isAuthUserNotFoundError(error)) {
                throw error;
            }
        }
        return { ok: true as const };
    });

    app.put("/v1/me/addresses", {
        schema: {
            tags: ["Profile"],
            body: UpdateAddressesRequestSchema,
            response: {
                200: z.array(z.object({
                    id: z.string(),
                    city: z.string(),
                    district: z.string(),
                    districtId: z.number().int().positive().nullable().optional(),
                    khoroo: z.string(),
                    horooId: z.number().int().positive().nullable().optional(),
                    building: z.string(),
                    apartment: z.string(),
                    phone: z.string().nullable().optional(),
                    notes: z.string().nullable().optional(),
                    isDefault: z.boolean(),
                    formatted: z.string().optional(),
                })),
            },
        },
    }, async (request) => {
        const viewer = requireViewer(request);
        const body = UpdateAddressesRequestSchema.parse(request.body);
        await db.collection(COLLECTIONS.users).doc(viewer.uid).set({
            addresses: body.addresses,
            updatedAt: serverTimestamp(),
        }, { merge: true });
        return body.addresses;
    });

    app.get("/v1/catalog/home", {
        schema: {
            tags: ["Catalog"],
            response: {
                200: CatalogHomeWithRatingsResponseSchema,
            },
        },
    }, async (request, reply) => {
        reply.header("Cache-Control", "public, max-age=60, s-maxage=300");

        const thumbnailBaseUrl = resolveExternalBaseUrl(request, "/v1/catalog/home");
        // Only the serialized response contains host-specific thumbnail links.
        const payload = await cachedAsync(
            homePayloadCache,
            "__home__",
            homePayloadFromSnapshotOrBuild,
            "catalog.home.stale_refresh_failed",
            {
                ttlMs: HOME_PAYLOAD_CACHE_TTL_MS,
                staleMs: HOME_PAYLOAD_CACHE_STALE_MS,
                waitForRefresh: request.headers[CATALOG_WARM_HEADER] === "1",
            },
        );
        const build = () => homePayloadWithThumbnailProxyUrls(homePayloadWithLiveSales({
            ...payload,
            takeover: publicHomeTakeover(payload.takeover),
            live: publicHomeLive(payload.live),
        }), thumbnailBaseUrl);
        // A takeover or sale can expire while the source is still cached.
        if (payload.takeover?.endsAt || payload.featuredProducts.some(hasSaleTimer)
            || payload.newArrivals.some(hasSaleTimer) || payload.saleProducts.some(hasSaleTimer)
            || payload.homeSections.some((section) => section.products.some(hasSaleTimer))) return build();
        return sendHome(reply, payload, thumbnailBaseUrl, build);
    });

    app.get("/v1/catalog/products", {
        schema: {
            tags: ["Catalog"],
            querystring: z.object({
                categoryId: z.string().optional(),
                limit: z.coerce.number().int().min(1).max(500).optional(),
            }),
            response: {
                200: z.array(CatalogProductSchema),
            },
        },
    }, async (request, reply) => {
        reply.header("Cache-Control", "public, max-age=60, s-maxage=300");
        const query = request.query as { categoryId?: string; limit?: number };
        const thumbnailBaseUrl = resolveExternalBaseUrl(request, "/v1/catalog/products");
        const limit = publicCatalogClientLimit(query.limit);
        const products = await listPublicCatalogProducts(query.categoryId, limit, {
            waitForRefresh: request.headers[CATALOG_WARM_HEADER] === "1",
        });
        const build = () => productsWithThumbnailProxyUrls(products, thumbnailBaseUrl);
        if (query.categoryId === "sale") return build().filter(isProductOnSale);
        if (query.categoryId || limit !== PUBLIC_CATALOG_MAX_LIMIT || products.some(hasSaleTimer)) return build();
        return sendCatalog(reply, products, thumbnailBaseUrl, build);
    });

    app.get("/v1/catalog/products/:productId", {
        schema: {
            tags: ["Catalog"],
            params: z.object({ productId: z.string().min(1) }),
            response: {
                200: CatalogProductSchema,
            },
        },
    }, async (request) => {
        const { productId } = request.params as { productId: string };
        const thumbnailBaseUrl = resolveExternalBaseUrl(request, `/v1/catalog/products/${productId}`);
        return productWithThumbnailProxyUrls(await getPublicCatalogProduct(productId), thumbnailBaseUrl);
    });

    app.get("/v1/catalog/products/:productId/similar", {
        schema: {
            tags: ["Catalog"],
            params: z.object({ productId: z.string().min(1) }),
            response: {
                200: z.array(CatalogProductSchema),
            },
        },
    }, async (request, reply) => {
        reply.header("Cache-Control", "public, max-age=60, s-maxage=300");
        const { productId } = request.params as { productId: string };
        const thumbnailBaseUrl = resolveExternalBaseUrl(request, `/v1/catalog/products/${productId}/similar`);
        return productsWithThumbnailProxyUrls(await listSimilarCatalogProducts(productId), thumbnailBaseUrl);
    });

    app.get("/v1/catalog/categories", {
        schema: {
            tags: ["Catalog"],
            response: {
                200: z.array(CategorySchema),
            },
        },
    }, async (request, reply) => {
        reply.header("Cache-Control", "public, max-age=300, s-maxage=600");
        return listPublicCatalogCategories(request.headers[CATALOG_WARM_HEADER] === "1");
    });

    app.get("/v1/catalog/campaigns", {
        schema: {
            tags: ["Catalog"],
            response: {
                200: z.array(CampaignSchema),
            },
        },
    }, async (_request, reply) => {
        reply.header("Cache-Control", "public, max-age=120, s-maxage=300");
        return listPublicCatalogCampaigns();
    });

    app.get("/v1/search/config", {
        schema: {
            tags: ["Search"],
            response: {
                200: SearchConfigSchema,
            },
        },
    }, async (_request, reply) => {
        reply.header("Cache-Control", "public, max-age=60, s-maxage=300");
        return cachedAsync(searchConfigCache, "__search_config__", async () => {
            const snapshot = await mobileSettingsRef().get();
            const data = snapshot.data() || {};
            const appConfigDefaults = currentAppConfigDefaults();
            return SearchConfigResponseSchema.parse({
                appId: asString(data.algoliaAppId, appConfigDefaults.algoliaAppId),
                searchApiKey: asString(data.algoliaSearchApiKey, appConfigDefaults.algoliaSearchApiKey),
                indexName: getSearchIndexName(),
            });
        }, "search.config.stale_refresh_failed");
    });

    app.get("/v1/search", {
        schema: {
            tags: ["Search"],
            querystring: z.object({
                q: z.string().min(1).max(200),
            }),
            response: {
                200: z.array(CatalogProductSchema),
            },
        },
    }, async (request) => {
        const { q } = request.query as { q: string };
        const thumbnailBaseUrl = resolveExternalBaseUrl(request, "/v1/search");
        const [products, categories] = await Promise.all([
            listPublicCatalogProducts(undefined, PUBLIC_CATALOG_MAX_LIMIT),
            listPublicCatalogCategories(),
        ]);
        return productsWithThumbnailProxyUrls(searchCatalog(products, q, categories), thumbnailBaseUrl);
    });

    app.get("/v1/delivery/metadata/boxfox", {
        schema: {
            tags: ["Delivery"],
            response: {
                200: BoxfoxGeoMetadataSchema,
            },
        },
    }, async (_request, reply) => {
        reply.header("Cache-Control", "public, max-age=3600, s-maxage=21600");
        return getMetadataGeo();
    });

    app.get("/v1/orders", {
        schema: {
            tags: ["Orders"],
            querystring: OrderListQuerySchema,
            response: {
                200: z.array(OrderResponseSchema),
            },
        },
    }, async (request) => {
        const viewer = requireViewer(request);
        const query = OrderListQuerySchema.parse(request.query);
        const snapshot = await db.collection(COLLECTIONS.orders)
            .where("userId", "==", viewer.uid)
            .orderBy("createdAt", "desc")
            .get();
        return snapshot.docs
            .filter((doc) => {
                const data = doc.data() || {};
                const isArchived = hasCustomerArchivedOrder(data);
                return query.archived === true ? isArchived : !isArchived;
            })
            .map((doc) => mapOrder(doc.id, doc.data() || {}));
    });

    app.get("/v1/orders/:orderId", {
        schema: {
            tags: ["Orders"],
            params: z.object({ orderId: z.string().min(1) }),
            response: {
                200: OrderResponseSchema,
            },
        },
    }, async (request) => {
        const viewer = requireViewer(request);
        const { orderId } = request.params as { orderId: string };
        const snapshot = await db.collection(COLLECTIONS.orders).doc(orderId).get();
        if (!snapshot.exists) {
            notFound("Order not found");
        }
        if (snapshot.get("userId") !== viewer.uid) {
            forbidden();
        }
        return mapOrder(snapshot.id, snapshot.data() || {});
    });

    app.get("/v1/orders/:orderId/timeline", {
        schema: {
            tags: ["Orders"],
            params: z.object({ orderId: z.string().min(1) }),
            response: {
                200: OrderTimelineResponseSchema,
            },
        },
    }, async (request) => {
        const viewer = requireViewer(request);
        const { orderId } = request.params as { orderId: string };
        const snapshot = await db.collection(COLLECTIONS.orders).doc(orderId).get();
        if (!snapshot.exists) {
            notFound("Order not found");
        }
        const order = mapOrder(snapshot.id, snapshot.data() || {});
        if (order.userId !== viewer.uid && viewer.role !== "staff" && viewer.role !== "admin") {
            forbidden();
        }

        const eventsSnapshot = await db.collection(COLLECTIONS.orderEvents)
            .where("orderId", "==", orderId)
            .get();
        return buildOrderTimeline(order, eventsSnapshot.docs);
    });

    app.post("/v1/orders/:orderId/cancel", {
        schema: {
            tags: ["Orders"],
            params: z.object({ orderId: z.string().min(1) }),
            response: {
                200: OrderResponseSchema,
            },
        },
    }, async (request) => {
        const viewer = requireViewer(request);
        const { orderId } = request.params as { orderId: string };
        const idempotencyKey = request.headers["idempotency-key"]?.toString();
        if (!idempotencyKey?.trim()) {
            badRequest("idempotency_key_required", "Idempotency-Key header is required");
        }

        return withIdempotency(idempotencyKey, "order:cancel", viewer.uid, async () => {
            const orderRef = db.collection(COLLECTIONS.orders).doc(orderId);
            const snapshot = await orderRef.get();
            if (!snapshot.exists) {
                notFound("Order not found");
            }
            if (snapshot.get("userId") !== viewer.uid) {
                forbidden();
            }

            const currentOrder = mapOrder(snapshot.id, snapshot.data() || {});
            if (currentOrder.status === "cancelled") {
                return currentOrder;
            }
            if (currentOrder.paymentMethod !== "qpay") {
                badRequest("order_cancel_not_supported", "Only unpaid QPay orders can be cancelled here");
            }
            if (currentOrder.paymentStatus === "paid" || currentOrder.paymentStatus === "refunded") {
                conflict("order_already_paid", "Paid orders cannot be cancelled from checkout");
            }

            const invoiceId = asString((snapshot.get("paymentSession") as Record<string, unknown> | undefined)?.invoiceId);
            if (!invoiceId) {
                conflict("qpay_invoice_missing", "QPay invoice is missing");
            }
            // A deleted invoice QPay no longer knows was closed by an earlier
            // cancel that did not finish, so it is safe to finish it now.
            const result = await closeUnpaidQPayOrder(orderId, {
                actorUid: viewer.uid,
                reason: "customer_cancelled",
                missingInvoiceIsClosed: true,
            });
            if (result.outcome === "paid") {
                conflict("order_already_paid", "Payment was already completed");
            }
            return result.order;
        });
    });

    app.post("/v1/orders/:orderId/archive", {
        schema: {
            tags: ["Orders"],
            params: z.object({ orderId: z.string().min(1) }),
            response: {
                200: SuccessResponseSchema,
            },
        },
    }, async (request) => {
        const viewer = requireViewer(request);
        const { orderId } = request.params as { orderId: string };
        const orderRef = db.collection(COLLECTIONS.orders).doc(orderId);
        const snapshot = await orderRef.get();
        if (!snapshot.exists) {
            notFound("Order not found");
        }
        if (snapshot.get("userId") !== viewer.uid) {
            forbidden();
        }
        if (asString(snapshot.get("status")) !== "delivered") {
            badRequest("order_archive_not_allowed", "Only delivered orders can be hidden from history");
        }

        await orderRef.set({
            customerArchivedAt: serverTimestamp(),
            updatedAt: serverTimestamp(),
        }, { merge: true });

        return { ok: true };
    });

    app.post("/v1/orders/:orderId/unarchive", {
        schema: {
            tags: ["Orders"],
            params: z.object({ orderId: z.string().min(1) }),
            response: {
                200: SuccessResponseSchema,
            },
        },
    }, async (request) => {
        const viewer = requireViewer(request);
        const { orderId } = request.params as { orderId: string };
        const orderRef = db.collection(COLLECTIONS.orders).doc(orderId);
        const snapshot = await orderRef.get();
        if (!snapshot.exists) {
            notFound("Order not found");
        }
        if (snapshot.get("userId") !== viewer.uid) {
            forbidden();
        }

        await orderRef.set({
            customerArchivedAt: null,
            updatedAt: serverTimestamp(),
        }, { merge: true });

        return { ok: true };
    });

    app.post("/v1/orders/checkout/qpay", {
        schema: {
            tags: ["Orders"],
            body: QPayCheckoutRequestSchema,
            response: {
                200: OrderResponseSchema,
            },
        },
    }, async (request) => {
        const viewer = requireViewer(request);
        await assertCheckoutRateLimit(viewer.uid);
        const body = QPayCheckoutRequestSchema.parse(request.body);
        const checkoutRequestHash = hashValue(canonicalJsonStringify(body));
        const idempotencyKey = request.headers["idempotency-key"]?.toString();
        if (!idempotencyKey?.trim()) {
            badRequest("idempotency_key_required", "Idempotency-Key header is required");
        }

        return withIdempotency(idempotencyKey, "checkout:qpay", viewer.uid, ({ operationId }) => withCustomerCheckoutLease(viewer.uid, async (keepLease) => {
            if (body.deliveryOption === "delivery" && !body.deliveryAddress) {
                badRequest("delivery_address_required", "Delivery address is required");
            }

            const metadata = body.deliveryOption === "delivery" ? await getMetadataGeo() : null;
            if (body.deliveryAddress && metadata) {
                assertAddressCompatible(body.deliveryAddress as unknown as Record<string, unknown>, metadata);
            }

            const orderId = operationId || newId();
            const orderRef = db.collection(COLLECTIONS.orders).doc(orderId);
            const paymentRef = db.collection(COLLECTIONS.payments).doc(orderId);
            const createdAt = new Date().toISOString();
            let orderSnapshot = await orderRef.get();
            let orderItems: Order["items"];
            let subtotal: number;
            let deliveryFee: number;
            let total: number;

            if (orderSnapshot.exists) {
                if (orderSnapshot.get("userId") !== viewer.uid) {
                    forbidden();
                }
                const storedRequestHash = asString(orderSnapshot.get("checkoutRequestHash"));
                if (storedRequestHash && storedRequestHash !== checkoutRequestHash) {
                    conflict("idempotency_payload_mismatch", "Idempotency-Key was already used for a different checkout");
                }
                const existingOrder = mapOrder(orderSnapshot.id, orderSnapshot.data() || {});
                const existingSession = existingOrder.paymentSession;
                if (existingSession?.invoiceId) {
                    return existingOrder;
                }
                if (existingOrder.paymentStatus === "expired" || existingOrder.paymentStatus === "failed" || existingOrder.status === "cancelled") {
                    conflict("checkout_recovery_required", "This checkout can no longer create a payment invoice");
                }
                await closeEarlierQPayOrders(viewer.uid, orderId);
                orderItems = existingOrder.items;
                subtotal = existingOrder.subtotal;
                deliveryFee = existingOrder.deliveryFee;
                total = existingOrder.total;
            } else {
                // Check the new cart first (counting stock the earlier orders
                // hold), so an invalid cart never cancels a valid old checkout.
                const earlierOrders = await findEarlierQPayOrders(viewer.uid, orderId);
                orderItems = await resolveCheckoutProducts(body.items, heldStockOf(earlierOrders));
                const couponCheck = {
                    subtotal: calculateOrderTotals(orderItems, body.deliveryOption).subtotal,
                    deliveryOption: body.deliveryOption,
                };
                // Coupons held by the earlier orders count as free: those
                // orders are closed below, which gives the coupons back.
                const coupons = await loadRequestedCoupons(viewer.uid, body.couponIds, {
                    ...couponCheck,
                    releasableOrderIds: new Set([orderId, ...earlierOrders.map((order) => order.orderId)]),
                });
                const totals = priceWithCoupons(calculateOrderTotals(orderItems, body.deliveryOption), coupons);
                subtotal = totals.subtotal;
                deliveryFee = totals.deliveryFee;
                total = totals.total;
                const phone = await resolveViewerPhone(viewer.uid, viewer.phone);
                await closeEarlierQPayOrders(viewer.uid, orderId, earlierOrders);
                const pendingPaymentSession = {
                    provider: "qpay",
                    status: "pending",
                    invoiceId: null,
                    qrText: null,
                    qrImage: null,
                    deepLinks: [],
                    paidAmount: null,
                    expiresAt: paymentExpiresAt(createdAt),
                    updatedAt: createdAt,
                };
                const inventoryAdjusted = await db.runTransaction(async (transaction) => {
                    const reserveCoupons = await prepareCouponReservation(transaction, viewer.uid, orderId, coupons, couponCheck);
                    const didAdjustInventory = await decrementOrderInventory(transaction, orderItems);
                    reserveCoupons();
                    transaction.set(orderRef, {
                        id: orderId,
                        userId: viewer.uid,
                        phone,
                        items: orderItems,
                        deliveryOption: body.deliveryOption,
                        deliveryAddress: body.deliveryAddress || null,
                        notes: body.notes || null,
                        subtotal,
                        deliveryFee,
                        // Only orders with coupons get these fields, so orders
                        // from old apps are stored exactly as before.
                        ...(totals.appliedCoupons.length > 0
                            ? { discount: totals.discount, appliedCoupons: totals.appliedCoupons }
                            : {}),
                        total,
                        status: "pending",
                        paymentStatus: "pending",
                        paymentMethod: "qpay",
                        paymentSession: pendingPaymentSession,
                        inventoryReserved: true,
                        checkoutRequestHash,
                        createdAt: serverTimestamp(),
                        updatedAt: serverTimestamp(),
                    });
                    transaction.set(paymentRef, {
                        orderId,
                        provider: "qpay",
                        status: "pending",
                        invoiceId: null,
                        amount: total,
                        paidAmount: null,
                        createdAt: serverTimestamp(),
                        updatedAt: serverTimestamp(),
                    });
                    return didAdjustInventory;
                });
                if (inventoryAdjusted) {
                    invalidateCatalogCache();
                }
                invalidateAdminDashboardCache();
                orderSnapshot = await orderRef.get();
            }

            await keepLease();
            const invoice = await createQPayInvoice({
                orderId,
                amount: total,
                description: `REFLEX захиалга #${orderId.slice(0, 8).toUpperCase()}`,
            });

            const paymentSession = {
                provider: "qpay",
                status: "awaiting_payment",
                invoiceId: invoice.invoiceId,
                qrText: invoice.qrText,
                qrImage: invoice.qrImage,
                deepLinks: invoice.deepLinks,
                paidAmount: null,
                expiresAt: (orderSnapshot.get("paymentSession") as Record<string, unknown> | undefined)?.expiresAt
                    || paymentExpiresAt(createdAt),
                updatedAt: createdAt,
            };
            await db.runTransaction(async (transaction) => {
                const latest = await transaction.get(orderRef);
                if (!latest.exists) {
                    notFound("Order not found");
                }
                if (asString(latest.get("paymentStatus")) === "paid" || asString(latest.get("status")) === "cancelled") {
                    conflict("checkout_state_changed", "Checkout state changed while creating the invoice");
                }
                transaction.set(orderRef, {
                    paymentStatus: "awaiting_payment",
                    paymentSession,
                    updatedAt: serverTimestamp(),
                }, { merge: true });
                transaction.set(paymentRef, {
                    status: "awaiting_payment",
                    invoiceId: invoice.invoiceId,
                    qrText: invoice.qrText,
                    qrImage: invoice.qrImage,
                    deepLinks: invoice.deepLinks,
                    updatedAt: serverTimestamp(),
                }, { merge: true });
            });

            await writeOrderEvent(orderId, "checkout_created", {
                deliveryOption: body.deliveryOption,
                total,
            });

            const snapshot = await orderRef.get();
            return mapOrder(snapshot.id, snapshot.data() || {});
        }), {
            operationIdFactory: newId,
            requestHash: checkoutRequestHash,
            validateCachedResponse: (order) => validateCachedCheckout(order, viewer.uid, checkoutRequestHash),
        });
    });

    app.post("/v1/orders/pickup", {
        schema: {
            tags: ["Orders"],
            body: PickupOrderRequestSchema,
            response: {
                200: OrderResponseSchema,
            },
        },
    }, async (request) => {
        const viewer = requireViewer(request);
        await assertCheckoutRateLimit(viewer.uid);
        const body = PickupOrderRequestSchema.parse(request.body);
        const checkoutRequestHash = hashValue(canonicalJsonStringify(body));
        const idempotencyKey = request.headers["idempotency-key"]?.toString();
        if (!idempotencyKey?.trim()) {
            badRequest("idempotency_key_required", "Idempotency-Key header is required");
        }
        return withIdempotency(idempotencyKey, "checkout:pickup", viewer.uid, async ({ operationId }) => {
            const orderId = operationId || newId();
            const orderRef = db.collection(COLLECTIONS.orders).doc(orderId);
            const existingSnapshot = await orderRef.get();
            if (existingSnapshot.exists) {
                if (existingSnapshot.get("userId") !== viewer.uid) {
                    forbidden();
                }
                const storedRequestHash = asString(existingSnapshot.get("checkoutRequestHash"));
                if (storedRequestHash && storedRequestHash !== checkoutRequestHash) {
                    conflict("idempotency_payload_mismatch", "Idempotency-Key was already used for a different checkout");
                }
                return mapOrder(existingSnapshot.id, existingSnapshot.data() || {});
            }

            const orderItems = await resolveCheckoutProducts(body.items);
            const totals = calculateOrderTotals(orderItems, "pickup");
            const phone = await resolveViewerPhone(viewer.uid, viewer.phone);
            const creation = await db.runTransaction(async (transaction) => {
                const currentSnapshot = await transaction.get(orderRef);
                if (currentSnapshot.exists) {
                    return { created: false, inventoryAdjusted: false };
                }
                const didAdjustInventory = await decrementOrderInventory(transaction, orderItems);
                transaction.set(orderRef, {
                    id: orderId,
                    userId: viewer.uid,
                    phone,
                    items: orderItems,
                    deliveryOption: "pickup",
                    deliveryAddress: null,
                    notes: body.notes || null,
                    subtotal: totals.subtotal,
                    deliveryFee: totals.deliveryFee,
                    total: totals.total,
                    status: "confirmed",
                    paymentStatus: "pending",
                    paymentMethod: "pickup",
                    paymentSession: null,
                    inventoryReserved: true,
                    checkoutRequestHash,
                    createdAt: serverTimestamp(),
                    updatedAt: serverTimestamp(),
                });
                return { created: true, inventoryAdjusted: didAdjustInventory };
            });
            if (!creation.created) {
                const snapshot = await orderRef.get();
                if (!snapshot.exists || snapshot.get("userId") !== viewer.uid) {
                    conflict("checkout_state_changed", "Checkout state changed while creating the order");
                }
                return mapOrder(snapshot.id, snapshot.data() || {});
            }
            if (creation.inventoryAdjusted) {
                invalidateCatalogCache();
            }
            invalidateAdminDashboardCache();
            await writeOrderEvent(orderId, "pickup_created", { total: totals.total });
            const snapshot = await orderRef.get();
            const order = mapOrder(snapshot.id, snapshot.data() || {});
            await notifyOrderStatus(order, "confirmed");
            await safelyNotifyAdminsOfNewOrder(order);
            return order;
        }, {
            operationIdFactory: newId,
            requestHash: checkoutRequestHash,
            validateCachedResponse: (order) => validateCachedCheckout(order, viewer.uid, checkoutRequestHash),
        });
    });

    app.get("/v1/coupons", {
        schema: {
            tags: ["Coupons"],
            response: {
                200: z.array(CouponSchema),
            },
        },
    }, async (request, reply) => {
        // claimStatus depends on who asks, so no shared caching.
        reply.header("Cache-Control", "private, no-store");
        const now = Date.now();
        const [couponsSnapshot, claims] = await Promise.all([
            db.collection(COLLECTIONS.coupons).where("active", "==", true).get(),
            request.viewer ? listCustomerClaims(request.viewer.uid) : Promise.resolve([]),
        ]);
        const claimByCouponId = new Map(claims.map((claim) => [claim.couponId, claim]));
        return couponsSnapshot.docs
            .map((doc) => mapCoupon(doc.id, doc.data() || {}))
            .filter((coupon) => isCouponLive(coupon, now))
            .sort((left, right) => left.minSubtotal - right.minSubtotal || left.id.localeCompare(right.id))
            .map((coupon) => toPublicCoupon(coupon, claimByCouponId.get(coupon.id) ?? null));
    });

    app.post("/v1/coupons/:couponId/claim", {
        schema: {
            tags: ["Coupons"],
            params: z.object({ couponId: z.string().min(1) }),
            response: {
                200: CouponSchema,
            },
        },
    }, async (request) => {
        const viewer = requireViewer(request);
        const { couponId } = request.params as { couponId: string };
        // Claiming twice returns the first claim. The claim and the
        // claimedCount bump commit together, so totalLimit holds under races.
        return db.runTransaction(async (transaction) => {
            const ref = couponRef(couponId);
            const claimRef = couponClaimRef(couponId, viewer.uid);
            const [couponSnapshot, claimSnapshot] = await Promise.all([transaction.get(ref), transaction.get(claimRef)]);
            if (!couponSnapshot.exists) {
                throw couponError("coupon_not_found", couponId);
            }
            const coupon = mapCoupon(couponId, couponSnapshot.data() || {});
            if (claimSnapshot.exists) {
                return toPublicCoupon(coupon, mapCouponClaim(claimSnapshot.data() || {}));
            }
            if (!isCouponLive(coupon)) {
                throw couponError("coupon_not_active", couponId);
            }
            if (isCouponSoldOut(coupon)) {
                throw couponError("coupon_sold_out", couponId);
            }
            const claim = { couponId, userId: viewer.uid, usedCount: 0, reservedOrderId: null, usedOrderIds: [] };
            transaction.set(claimRef, { ...claim, claimedAt: serverTimestamp(), updatedAt: serverTimestamp() });
            transaction.set(ref, { claimedCount: coupon.claimedCount + 1, updatedAt: serverTimestamp() }, { merge: true });
            return toPublicCoupon({ ...coupon, claimedCount: coupon.claimedCount + 1 }, claim);
        });
    });

    app.get("/v1/me/coupons", {
        schema: {
            tags: ["Coupons"],
            response: {
                200: z.array(CouponSchema),
            },
        },
    }, async (request) => {
        const viewer = requireViewer(request);
        const now = Date.now();
        return (await listCustomerCoupons(viewer.uid))
            .filter(({ coupon, claim }) => isCouponLive(coupon, now) && claim.usedCount < coupon.perCustomerLimit)
            .sort((left, right) => Date.parse(left.coupon.endsAt) - Date.parse(right.coupon.endsAt))
            .map(({ coupon, claim }) => toPublicCoupon(coupon, claim));
    });

    // Cart price before checkout, with the customer's coupons. Without
    // couponIds it picks the best claimed ones; send appliedCoupons' ids on
    // to checkout. Prices only: stock is checked at checkout.
    app.post("/v1/orders/quote", {
        schema: {
            tags: ["Orders"],
            body: OrderQuoteRequestSchema,
            response: {
                200: OrderQuoteResponseSchema,
            },
        },
    }, async (request) => {
        const viewer = requireViewer(request);
        const body = OrderQuoteRequestSchema.parse(request.body);
        const [cartTotals, earlierOrders] = await Promise.all([
            quoteCartTotals(body.items, body.deliveryOption),
            findEarlierQPayOrders(viewer.uid, ""),
        ]);
        const check = {
            subtotal: cartTotals.subtotal,
            deliveryOption: body.deliveryOption,
            // Checkout closes these orders first, which frees their coupons.
            releasableOrderIds: new Set(earlierOrders.map((order) => order.orderId)),
        };
        const coupons = body.couponIds
            ? await loadRequestedCoupons(viewer.uid, body.couponIds, check)
            : pickBestCoupons(
                (await listCustomerCoupons(viewer.uid))
                    .filter(({ coupon, claim }) => couponProblem(coupon, claim, check) == null)
                    .map(({ coupon }) => coupon),
                cartTotals.subtotal,
            );
        return priceWithCoupons(cartTotals, coupons);
    });

    app.get("/v1/orders/:orderId/payment-status", {
        schema: {
            tags: ["Orders"],
            params: z.object({ orderId: z.string().min(1) }),
            response: {
                200: OrderResponseSchema,
            },
        },
    }, async (request) => {
        const viewer = requireViewer(request);
        const { orderId } = request.params as { orderId: string };
        const orderRef = db.collection(COLLECTIONS.orders).doc(orderId);
        const snapshot = await orderRef.get();
        if (!snapshot.exists) {
            notFound("Order not found");
        }
        if (snapshot.get("userId") !== viewer.uid) {
            forbidden();
        }

        const orderData = snapshot.data() || {};
        if (asString(orderData.paymentStatus) === "paid") {
            return mapOrder(snapshot.id, orderData);
        }

        const paymentSession = orderData.paymentSession as Record<string, unknown> | undefined;
        const invoiceId = paymentSession ? asString(paymentSession.invoiceId) : "";
        if (!invoiceId) {
            return mapOrder(snapshot.id, orderData);
        }

        const closureReason = qpayClosureReason(orderData);
        if (closureReason) {
            return (await finishQPayClosure(orderId, closureReason)).order;
        }

        const payment = await checkQPayInvoiceState(invoiceId);
        if (payment.isPaid) {
            return finalizePaidOrder(orderId, payment.paidAmount);
        }
        // Deleted at QPay (cancelled, or replaced by a newer checkout): the
        // stored order is the answer.
        if (payment.missing) {
            return mapOrder(snapshot.id, orderData);
        }

        const updated = await orderRef.get();
        return mapOrder(updated.id, updated.data() || {});
    });

    app.get("/v1/reviews", {
        schema: {
            tags: ["Reviews"],
            querystring: z.object({
                productId: z.string().min(1),
            }),
            response: {
                200: z.array(ProductReviewSchema),
            },
        },
    }, async (request) => {
        const { productId } = request.query as { productId: string };
        const snapshot = await db.collection(COLLECTIONS.reviews)
            .where("productId", "==", productId)
            .where("status", "==", "approved")
            .orderBy("createdAt", "desc")
            .get();
        return snapshot.docs.map((doc) => mapReview(doc.id, doc.data() || {}));
    });

    app.post("/v1/reviews", {
        schema: {
            tags: ["Reviews"],
            body: ReviewSubmissionSchema,
            response: {
                200: ProductReviewSchema,
            },
        },
    }, async (request) => {
        const viewer = requireViewer(request);
        const body = ReviewSubmissionSchema.parse(request.body);
        const existing = await db.collection(COLLECTIONS.reviews)
            .where("productId", "==", body.productId)
            .where("userId", "==", viewer.uid)
            .limit(1)
            .get();

        if (!existing.empty) {
            badRequest("review_exists", "You have already reviewed this product");
        }

        const deliveredOrders = await db.collection(COLLECTIONS.orders)
            .where("userId", "==", viewer.uid)
            .where("status", "==", "delivered")
            .get();
        const isVerifiedPurchase = deliveredOrders.docs.some((doc) => {
            const items = Array.isArray(doc.get("items")) ? doc.get("items") : [];
            return items.some((item: Record<string, unknown>) => asString(item.productId) === body.productId);
        });

        const reviewId = customerProductReviewId(viewer.uid, body.productId);
        const payload = {
            id: reviewId,
            productId: body.productId,
            userId: viewer.uid,
            userName: body.userName,
            rating: body.rating,
            title: body.title || null,
            comment: body.comment || null,
            status: "pending",
            isVerifiedPurchase,
            createdAt: serverTimestamp(),
            updatedAt: serverTimestamp(),
        };
        const reviewRef = db.collection(COLLECTIONS.reviews).doc(reviewId);
        try {
            await reviewRef.create(payload);
        } catch (error) {
            if (isAlreadyExistsError(error)) {
                badRequest("review_exists", "You have already reviewed this product");
            }
            throw error;
        }
        invalidateAdminDashboardCache();
        const snapshot = await reviewRef.get();
        return mapReview(snapshot.id, snapshot.data() || {});
    });

    app.post("/v1/feedback", {
        schema: {
            tags: ["Feedback"],
            body: AppFeedbackSubmissionSchema,
            response: {
                200: AppFeedbackSchema,
            },
        },
    }, async (request) => {
        const viewer = requireViewer(request);
        const body = AppFeedbackSubmissionSchema.parse(request.body);
        const feedbackId = newId();
        await db.collection(COLLECTIONS.feedback).doc(feedbackId).set({
            id: feedbackId,
            userId: viewer.uid,
            ...body,
            createdAt: serverTimestamp(),
        });
        invalidateAdminDashboardCache();
        return AppFeedbackSchema.parse({
            id: feedbackId,
            userId: viewer.uid,
            ...body,
            createdAt: new Date().toISOString(),
        });
    });

    app.post("/v1/stock-alerts", {
        schema: {
            tags: ["Stock alerts"],
            body: StockAlertRequestSchema,
            response: {
                200: StockAlertSchema,
            },
        },
    }, async (request) => {
        const viewer = requireViewer(request);
        const body = StockAlertRequestSchema.parse(request.body);
        const productSnapshot = await db.collection(COLLECTIONS.products).doc(body.productId).get();
        if (!productSnapshot.exists) {
            notFound("Product not found");
        }
        const sizes = Array.isArray(productSnapshot.get("sizes"))
            ? (productSnapshot.get("sizes") as unknown[]).map((entry) => asString(entry))
            : [];
        if (!sizes.includes(body.size)) {
            badRequest("product_size_invalid", `Product ${body.productId} does not support size ${body.size}`);
        }

        // One alert per user/product/size: re-subscribing reactivates the
        // existing doc (keeping its original createdAt) and clears triggeredAt.
        const ref = db.collection(COLLECTIONS.stockAlerts).doc(stockAlertDocId(viewer.uid, body.productId, body.size));
        const existing = await ref.get();
        await ref.set({
            userId: viewer.uid,
            productId: body.productId,
            size: body.size,
            status: "active",
            triggeredAt: null,
            createdAt: existing.exists ? existing.get("createdAt") || serverTimestamp() : serverTimestamp(),
            updatedAt: serverTimestamp(),
        }, { merge: true });
        const snapshot = await ref.get();
        return mapStockAlert(snapshot.id, snapshot.data() || {});
    });

    app.delete("/v1/stock-alerts", {
        schema: {
            tags: ["Stock alerts"],
            body: StockAlertRequestSchema,
            response: {
                200: SuccessResponseSchema,
            },
        },
    }, async (request) => {
        const viewer = requireViewer(request);
        const body = StockAlertRequestSchema.parse(request.body);
        const ref = db.collection(COLLECTIONS.stockAlerts).doc(stockAlertDocId(viewer.uid, body.productId, body.size));
        const snapshot = await ref.get();
        if (snapshot.exists) {
            await ref.set({
                status: "inactive",
                updatedAt: serverTimestamp(),
            }, { merge: true });
        }
        return { ok: true as const };
    });

    app.get("/v1/stock-alerts", {
        schema: {
            tags: ["Stock alerts"],
            response: {
                200: z.array(StockAlertListItemSchema),
            },
        },
    }, async (request) => {
        const viewer = requireViewer(request);
        const snapshot = await db.collection(COLLECTIONS.stockAlerts)
            .where("userId", "==", viewer.uid)
            .get();
        // Active alerts plus ones triggered in the last two weeks: a user who
        // opens the app after a restock push must still see the triggered
        // alert instead of it silently disappearing from the list.
        const triggeredCutoffMs = Date.now() - STOCK_ALERT_TRIGGERED_VISIBLE_MS;
        return snapshot.docs
            .map((doc) => mapStockAlert(doc.id, doc.data() || {}))
            .filter((alert) => alert.status === "active" || (
                alert.status === "triggered"
                && alert.triggeredAt !== null
                && Date.parse(alert.triggeredAt) >= triggeredCutoffMs
            ));
    });

    app.get("/v1/notifications", {
        schema: {
            tags: ["Notifications"],
            response: {
                200: z.array(NotificationRecordSchema),
            },
        },
    }, async (request) => {
        const viewer = requireViewer(request);
        return listNotifications(viewer.uid);
    });

    app.post("/v1/notifications/:notificationId/read", {
        schema: {
            tags: ["Notifications"],
            params: z.object({ notificationId: z.string().min(1) }),
            response: {
                200: NotificationRecordSchema,
            },
        },
    }, async (request) => {
        const viewer = requireViewer(request);
        const { notificationId } = request.params as { notificationId: string };
        const record = await markNotificationRead(viewer.uid, notificationId);
        if (!record) {
            notFound("Notification not found");
        }
        return record;
    });

    app.get("/v1/notifications/preferences", {
        schema: {
            tags: ["Notifications"],
            response: {
                200: NotificationPreferenceSchema,
            },
        },
    }, async (request) => {
        const viewer = requireViewer(request);
        return getNotificationPreferences(viewer.uid);
    });

    app.patch("/v1/notifications/preferences", {
        schema: {
            tags: ["Notifications"],
            body: NotificationPreferenceUpdateSchema,
            response: {
                200: NotificationPreferenceSchema,
            },
        },
    }, async (request) => {
        const viewer = requireViewer(request);
        const body = NotificationPreferenceUpdateSchema.parse(request.body);
        return updateNotificationPreferences(viewer.uid, body);
    });

    app.post("/v1/notifications/installations", {
        schema: {
            tags: ["Notifications"],
            body: DeviceInstallationRequestSchema,
            response: {
                200: z.object({
                    id: z.string(),
                    tokenHash: z.string(),
                    isActive: z.boolean(),
                }),
            },
        },
    }, async (request) => {
        const viewer = requireViewer(request);
        const body = DeviceInstallationRequestSchema.parse(request.body);
        logger.info("device_installation_register", {
            userId: viewer.uid,
            platform: body.platform,
            appId: body.appId,
            viewerRole: viewer.role,
        });
        const registration = await registerDeviceInstallation({
            userId: viewer.uid,
            token: body.token,
            platform: body.platform,
            appId: body.appId,
        });
        const mirrored = await mirrorAdminDeviceInstallationForStaff({
            userId: viewer.uid,
            role: viewer.role,
            token: body.token,
            platform: body.platform,
            sourceAppId: body.appId,
        });
        if (mirrored) {
            logger.info("admin_device_installation_mirrored_from_customer", {
                userId: viewer.uid,
                sourceAppId: body.appId,
                adminAppId: ADMIN_IOS_APP_ID,
                installationId: mirrored.id,
            });
        }
        return registration;
    });

    app.delete("/v1/notifications/installations/:installationId", {
        schema: {
            tags: ["Notifications"],
            params: z.object({ installationId: z.string().min(1) }),
            response: {
                200: z.object({ deactivated: z.boolean() }),
            },
        },
    }, async (request) => {
        const viewer = requireViewer(request);
        const { installationId } = request.params as { installationId: string };
        return deactivateDeviceInstallation(viewer.uid, installationId);
    });

    app.get("/v1/admin/dashboard", {
        schema: {
            tags: ["Admin"],
            response: {
                200: AdminDashboardSchema,
            },
        },
    }, async (request) => {
        requireRole(request, ["admin"]);
        return cachedAsync(
            adminDashboardCache,
            "__dashboard__",
            async () => {
                const [
                    productsSnapshot,
                    ordersSnapshot,
                    paymentsSnapshot,
                    deliverySnapshot,
                    reviewsSnapshot,
                    feedbackSnapshot,
                ] = await Promise.all([
                    db.collection(COLLECTIONS.products).get(),
                    db.collection(COLLECTIONS.orders).get(),
                    db.collection(COLLECTIONS.payments).get(),
                    db.collection(COLLECTIONS.deliveryJobs).get(),
                    db.collection(COLLECTIONS.reviews).get(),
                    db.collection(COLLECTIONS.feedback).orderBy("createdAt", "desc").limit(200).get(),
                ]);

                const productStatuses = productsSnapshot.docs.map((doc) => resolveProductStatus(doc.data() || {}));
                const activeProducts = productStatuses.filter((status) => status === "active").length;
                const draftProducts = productStatuses.filter((status) => status === "draft").length;
                const archivedProducts = productStatuses.filter((status) => status === "archived").length;

                const ordersByStatus = orderStatusCounts();
                let grossRevenue = 0;
                let paidRevenue = 0;
                let refundedRevenue = 0;
                for (const doc of ordersSnapshot.docs) {
                    const status = asString(doc.get("status"), "pending") as keyof typeof ordersByStatus;
                    if (status in ordersByStatus) {
                        ordersByStatus[status] += 1;
                    }
                    const total = asNumber(doc.get("total"), 0);
                    grossRevenue += total;
                    const paymentStatus = asString(doc.get("paymentStatus"), "pending");
                    if (paymentStatus === "paid") paidRevenue += total;
                    if (paymentStatus === "refunded") refundedRevenue += total;
                }

                const paymentsByStatus = paymentStatusCounts();
                for (const doc of paymentsSnapshot.docs) {
                    const status = asString(doc.get("status"), "pending") as keyof typeof paymentsByStatus;
                    if (status in paymentsByStatus) {
                        paymentsByStatus[status] += 1;
                    }
                }

                const deliveriesByStatus = deliveryStatusCounts();
                for (const doc of deliverySnapshot.docs) {
                    const status = asString(doc.get("status"), "pending") as keyof typeof deliveriesByStatus;
                    if (status in deliveriesByStatus) {
                        deliveriesByStatus[status] += 1;
                    }
                }

                const reviews = reviewStatusCounts();
                for (const doc of reviewsSnapshot.docs) {
                    const status = asString(doc.get("status"), "pending") as keyof typeof reviews;
                    if (status in reviews) {
                        reviews[status] += 1;
                    }
                }

                const feedbackItems = feedbackSnapshot.docs.map((doc) => mapAppFeedback(doc.id, doc.data() || {}));
                const orderRecords = ordersSnapshot.docs.map((doc) => doc.data() || {});
                const productInsights = computeProductInsights({
                    products: productsSnapshot.docs.map((doc) => ({ id: doc.id, data: doc.data() || {} })),
                    orders: orderRecords,
                    reviews: reviewsSnapshot.docs.map((doc) => doc.data() || {}),
                });
                const [exchangeRates, macroIndicators] = await Promise.all([
                    getMarketExchangeRates(),
                    getMacroIndicators(),
                ]);
                const marketInsights = {
                    storeTrend: computeStoreTrend(orderRecords),
                    exchangeRates: exchangeRates?.rates ?? [],
                    ratesFetchedAt: exchangeRates?.fetchedAt ?? null,
                    ratesSource: exchangeRates?.source ?? null,
                    macro: macroIndicators?.indicators ?? [],
                    macroSource: macroIndicators?.source ?? null,
                };
                return AdminDashboardSchema.parse({
                    activeProducts,
                    draftProducts,
                    archivedProducts,
                    ordersByStatus,
                    paymentsByStatus,
                    deliveriesByStatus,
                    revenue: {
                        gross: grossRevenue,
                        paid: paidRevenue,
                        refunded: refundedRevenue,
                    },
                    reviews,
                    feedback: summarizeFeedback(feedbackItems),
                    productInsights,
                    marketInsights,
                });
            },
            "admin.dashboard.stale_refresh_failed",
            {
                ttlMs: ADMIN_DASHBOARD_CACHE_TTL_MS,
                staleMs: ADMIN_DASHBOARD_CACHE_STALE_MS,
            },
        );
    });

    app.post("/v1/admin/markets/search", {
        schema: { tags: ["Admin"], body: Search },
    }, async request => {
        const viewer = requireRole(request, CATALOG_ROLES);
        assertRateLimit("market-search", viewer.uid, { max: 12, windowMs: 60_000 });
        return search(Search.parse(request.body));
    });

    app.post("/v1/admin/markets/detail", {
        schema: { tags: ["Admin"], body: z.object({ link: z.string().max(2048) }) },
    }, async request => {
        const viewer = requireRole(request, CATALOG_ROLES);
        assertRateLimit("market-detail", viewer.uid, { max: 60, windowMs: 60_000 });
        const { key } = listingIdentity((request.body as { link: string }).link);
        const { actorUid, tokens, ...entry } = await getEntry(key);
        return entry;
    });

    app.post("/v1/admin/markets/leads", {
        schema: { tags: ["Admin"], body: LeadBatch },
    }, async request => {
        const viewer = requireRole(request, CATALOG_ROLES);
        requireCatalog();
        return withAdminIdempotency(request, viewer.uid, "admin:markets:leads", async () => {
            assertRateLimit("market-leads", viewer.uid, { max: 12, windowMs: 60_000 });
            return saveLeads(LeadBatch.parse(request.body), viewer.uid);
        });
    });

    app.post("/v1/admin/markets/feed", {
        schema: { tags: ["Admin"], body: Feed },
    }, async request => {
        const viewer = requireRole(request, ["admin"]);
        return withAdminIdempotency(request, viewer.uid, "admin:markets:feed", async () => {
            assertRateLimit("market-feed", viewer.uid, { max: 20, windowMs: 60_000 });
            return ingest(Feed.parse(request.body).offers, viewer.uid);
        });
    });

    app.post("/v1/admin/markets/index-images", {
        schema: { tags: ["Admin"], body: z.object({}) },
    }, async request => {
        const viewer = requireRole(request, ["admin"]);
        return withAdminIdempotency(request, viewer.uid, "admin:markets:index", async () => {
            assertRateLimit("market-index", viewer.uid, { max: 4, windowMs: 60_000 });
            return indexPhotos();
        });
    });

    app.post("/v1/admin/markets/import", {
        schema: { tags: ["Admin"], body: MarketImportSchema, response: { 200: AdminCatalogProductSchema } },
    }, async request => {
        const viewer = requireRole(request, CATALOG_ROLES);
        const body = MarketImportSchema.parse(request.body);
        return withAdminIdempotency(request, viewer.uid, "admin:markets:import", async () => {
            assertRateLimit("market-import", viewer.uid, { max: 20, windowMs: 60_000 });
            const product = await importMarketProduct(body, viewer.uid);
            invalidateAdminDashboardCache();
            await writeAuditLog({ actorUid: viewer.uid, actorRole: viewer.role, action: "market_imported",
                targetType: "product", targetId: product.id });
            return product;
        });
    });

    app.get("/v1/admin/products", {
        schema: {
            tags: ["Admin"],
            querystring: AdminCollectionListQuerySchema,
            response: {
                // Supplier management is visible only to staff.
                200: z.array(AdminCatalogProductSchema),
            },
        },
    }, async (request) => {
        requireRole(request, ["staff", "admin"]);
        const query = AdminCollectionListQuerySchema.parse(request.query);
        return listAdminProducts(query.limit);
    });

    app.post("/v1/admin/products", {
        schema: {
            tags: ["Admin"],
            body: AdminProductMutationSchema,
            response: {
                200: CatalogProductSchema,
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, ["staff", "admin"]);
        const body = AdminProductMutationSchema.parse(request.body);
        const productId = newId();
        return withAdminIdempotency(request, viewer.uid, "admin:product:create", async () => {
            await assertPrimaryImageUniqueness(undefined, body);
            const ref = db.collection(COLLECTIONS.products).doc(productId);
            await setDocumentWithAuditTimestamps(ref, normalizeProductDocument(body));
            const snapshot = await ref.get();
            const product = mapProduct(snapshot.id, snapshot.data() || {});
            await invalidateCatalogContent();
            await upsertAlgoliaProduct(product);
            await writeAuditLog({
                actorUid: viewer.uid,
                actorRole: viewer.role,
                action: "product_created",
                targetType: "product",
                targetId: productId,
                payload: body,
            });
            return product;
        });
    });

    app.put("/v1/admin/products/:productId", {
        schema: {
            tags: ["Admin"],
            params: z.object({ productId: z.string().min(1) }),
            body: AdminProductUpdateSchema,
            response: {
                200: CatalogProductSchema,
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, ["staff", "admin"]);
        const { productId } = request.params as { productId: string };
        const body = AdminProductUpdateSchema.parse(request.body);
        return withAdminIdempotency(request, viewer.uid, "admin:product:upsert", async ({ operationId }) => {
            await assertPrimaryImageUniqueness(productId, body);
            const ref = db.collection(COLLECTIONS.products).doc(productId);
            const { expectedStock, expectedUpdatedAt, ...mutation } = body;
            if (mutation.status === "active" && mutation.preorder) await refreshBeforePublication(productId);
            // Indexing, restock notices or audit logging can fail after stock commits.
            // Persist the receipt atomically so replaying the operation never reapplies its delta.
            const receipt = db.collection(COLLECTIONS.opsState).doc("product_edit_" + operationId);
            const { previousStock, savedStock } = await db.runTransaction(async (transaction) => {
                const previousSnapshot = await transaction.get(ref);
                if (!previousSnapshot.exists) {
                    notFound("Product not found");
                }
                const previousStock = ProductMutationSchema.shape.stock.parse(previousSnapshot.get("stock"));
                const applied = await transaction.get(receipt);
                if (applied.exists) {
                    return {
                        previousStock: ProductMutationSchema.shape.stock.parse(applied.get("previousStock")),
                        savedStock: ProductMutationSchema.shape.stock.parse(applied.get("savedStock")),
                    };
                }
                checkEditorVersion(expectedUpdatedAt, previousSnapshot);
                if (previousSnapshot.get("preorderInventory")) {
                    if (!mutation.preorder || !isDeepStrictEqual(mutation.colors, previousSnapshot.get("colors")) || mutation.salePrice != null
                        || mutation.price !== previousSnapshot.get("price")
                        || !isDeepStrictEqual(mutation.sizes, previousSnapshot.get("sizes"))
                        || !isDeepStrictEqual(mutation.stock, expectedStock ?? previousStock)) {
                        conflict("supplier_managed_product", "Keep the preorder, synced price, variants and stock");
                    }
                    if (mutation.status === "active") {
                        assertFreshSupplierStock(previousSnapshot.data() || {});
                        await verifyMarketObservation(transaction, productId, previousSnapshot.get("preorderInventory.syncedAt"));
                    }
                    if (mutation.status !== previousSnapshot.get("status")) {
                        setSupplierSync(transaction, productId, mutation.status === "active");
                    }
                }
                // Admin builds before 2.0 send no expectedStock; they keep the
                // old last-write-wins save so live phones can still edit stock.
                // With expectedStock, a metadata-only save keeps live stock and
                // a stock edit applies only the admin's change on top of it.
                const savedStock = expectedStock == null
                    ? mutation.stock
                    : isDeepStrictEqual(mutation.stock, expectedStock)
                        ? previousStock
                        : rebaseStockOnLive(previousStock, mutation.stock, expectedStock);
                transaction.update(ref, {
                    ...normalizeProductDocument(mutation),
                    stock: savedStock,
                    createdAt: previousSnapshot.get("createdAt") || serverTimestamp(),
                    updatedAt: serverTimestamp(),
                });
                transaction.set(receipt, { productId, previousStock, savedStock, createdAt: serverTimestamp() });
                return { previousStock, savedStock };
            });
            const snapshot = await ref.get();
            const product = mapProduct(snapshot.id, snapshot.data() || {});
            await invalidateCatalogContent();
            const restocked = restockedSizes(previousStock, savedStock);
            if (restocked.length > 0) {
                await triggerStockAlertsForRestock(product, restocked);
            }
            await upsertAlgoliaProduct(product);
            await writeAuditLog({
                actorUid: viewer.uid,
                actorRole: viewer.role,
                action: "product_upserted",
                targetType: "product",
                targetId: productId,
                payload: body,
            });
            return product;
        }, { operationIdFactory: newId });
    });

    app.delete("/v1/admin/products/:productId", {
        schema: {
            tags: ["Admin"],
            params: z.object({ productId: z.string().min(1) }),
            response: {
                200: SuccessResponseSchema,
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, CATALOG_ROLES);
        const { productId } = request.params as { productId: string };
        return withAdminIdempotency(request, viewer.uid, "admin:product:delete", async () => {
            const ref = db.collection(COLLECTIONS.products).doc(productId);
            const snapshot = await ref.get();
            if (!snapshot.exists) {
                await cleanupDeletedProductReferences(productId);
                await invalidateCatalogContent();
                return { ok: true as const };
            }

            if (snapshot.get("preorderInventory")) {
                conflict("supplier_product_linked", "Archive imported products to keep their purchase history");
            }
            const storageObjectsDeleted = await deleteStorageBackedMediaUrls(
                [
                    ...extractImageUrls(snapshot.get("images")),
                    asString(snapshot.get("videoUrl") || snapshot.get("videoURL")),
                ].filter(Boolean),
                { deleteProductThumbnails: true },
            );

            await ref.delete();
            await cleanupDeletedProductReferences(productId);
            await invalidateCatalogContent();
            await deleteAlgoliaProduct(productId);
            await writeAuditLog({
                actorUid: viewer.uid,
                actorRole: viewer.role,
                action: "product_deleted",
                targetType: "product",
                targetId: productId,
                payload: {
                    storageObjectsDeleted,
                },
            });
            return { ok: true as const };
        });
    });

    app.get("/v1/admin/categories", {
        schema: {
            tags: ["Admin"],
            querystring: AdminCollectionListQuerySchema,
            response: {
                200: z.array(CategorySchema),
            },
        },
    }, async (request) => {
        requireRole(request, ["staff", "admin"]);
        const query = AdminCollectionListQuerySchema.parse(request.query);
        let ref = db.collection(COLLECTIONS.categories).orderBy("sortOrder", "asc");
        if (query.limit != null) {
            ref = ref.limit(normalizeListLimit(query.limit, 500, 500));
        }
        const snapshot = await ref.get();
        return snapshot.docs.map((doc) => mapCategory(doc.id, doc.data() || {}));
    });

    app.post("/v1/admin/categories", {
        schema: {
            tags: ["Admin"],
            body: CategoryMutationSchema,
            response: {
                200: CategorySchema,
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, CATALOG_ROLES);
        const body = CategoryMutationSchema.parse(request.body);
        const categoryId = newId();
        return withAdminIdempotency(request, viewer.uid, "admin:category:create", async () => {
            const ref = db.collection(COLLECTIONS.categories).doc(categoryId);
            await setDocumentWithAuditTimestamps(ref, body);
            const snapshot = await ref.get();
            const category = mapCategory(snapshot.id, snapshot.data() || {});
            await invalidateCatalogContent();
            await writeAuditLog({
                actorUid: viewer.uid,
                actorRole: viewer.role,
                action: "category_created",
                targetType: "category",
                targetId: categoryId,
                payload: body,
            });
            return category;
        });
    });

    app.put("/v1/admin/categories/:categoryId", {
        schema: {
            tags: ["Admin"],
            params: z.object({ categoryId: z.string().min(1) }),
            body: AdminCategoryUpsertSchema,
            response: {
                200: CategorySchema,
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, CATALOG_ROLES);
        const { categoryId } = request.params as { categoryId: string };
        const { createOnly, expectedUpdatedAt, ...body } = AdminCategoryUpsertSchema.parse(request.body);
        return withAdminIdempotency(request, viewer.uid, "admin:category:upsert", async () => {
            const ref = db.collection(COLLECTIONS.categories).doc(categoryId);
            if (createOnly) {
                try {
                    await ref.create({ ...body, createdAt: serverTimestamp(), updatedAt: serverTimestamp() });
                } catch (error) {
                    if (isAlreadyExistsError(error)) {
                        conflict("category_exists", "A category with this id already exists");
                    }
                    throw error;
                }
            } else {
                await setDocumentWithAuditTimestamps(ref, body, expectedUpdatedAt);
            }
            const snapshot = await ref.get();
            const category = mapCategory(snapshot.id, snapshot.data() || {});
            await invalidateCatalogContent();
            await writeAuditLog({
                actorUid: viewer.uid,
                actorRole: viewer.role,
                action: createOnly ? "category_created" : "category_upserted",
                targetType: "category",
                targetId: categoryId,
                payload: body,
            });
            return category;
        });
    });

    app.delete("/v1/admin/categories/:categoryId", {
        schema: {
            tags: ["Admin"],
            params: z.object({ categoryId: z.string().min(1) }),
            response: {
                200: SuccessResponseSchema,
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, CATALOG_ROLES);
        const { categoryId } = request.params as { categoryId: string };
        return withAdminIdempotency(request, viewer.uid, "admin:category:delete", async () => {
            await db.collection(COLLECTIONS.categories).doc(categoryId).delete();
            const productsUpdated = await cleanupDeletedCategoryReferences(categoryId);
            await invalidateCatalogContent();
            await writeAuditLog({
                actorUid: viewer.uid,
                actorRole: viewer.role,
                action: "category_deleted",
                targetType: "category",
                targetId: categoryId,
                payload: {
                    productsUpdated,
                },
            });
            return { ok: true as const };
        });
    });

    app.get("/v1/admin/campaigns", {
        schema: {
            tags: ["Admin"],
            querystring: AdminCollectionListQuerySchema,
            response: {
                200: z.array(CampaignSchema),
            },
        },
    }, async (request) => {
        requireRole(request, CATALOG_ROLES);
        const query = AdminCollectionListQuerySchema.parse(request.query);
        let ref = db.collection(COLLECTIONS.campaigns).orderBy("sortOrder", "asc");
        if (query.limit != null) {
            ref = ref.limit(normalizeListLimit(query.limit, 500, 500));
        }
        const snapshot = await ref.get();
        return snapshot.docs.map((doc) => mapCampaign(doc.id, doc.data() || {}));
    });

    app.post("/v1/admin/campaigns", {
        schema: {
            tags: ["Admin"],
            body: CampaignMutationSchema,
            response: {
                200: CampaignSchema,
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, CATALOG_ROLES);
        const body = CampaignMutationSchema.parse(request.body);
        const campaignId = newId();
        return withAdminIdempotency(request, viewer.uid, "admin:campaign:create", async () => {
            const ref = db.collection(COLLECTIONS.campaigns).doc(campaignId);
            await setDocumentWithAuditTimestamps(ref, body);
            const snapshot = await ref.get();
            const campaign = mapCampaign(snapshot.id, snapshot.data() || {});
            await invalidateCatalogContent();
            await writeAuditLog({
                actorUid: viewer.uid,
                actorRole: viewer.role,
                action: "campaign_created",
                targetType: "campaign",
                targetId: campaignId,
                payload: body,
            });
            return campaign;
        });
    });

    app.put("/v1/admin/campaigns/:campaignId", {
        schema: {
            tags: ["Admin"],
            params: z.object({ campaignId: z.string().min(1) }),
            body: AdminCampaignUpdateSchema,
            response: {
                200: CampaignSchema,
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, CATALOG_ROLES);
        const { campaignId } = request.params as { campaignId: string };
        const { expectedUpdatedAt, ...body } = AdminCampaignUpdateSchema.parse(request.body);
        return withAdminIdempotency(request, viewer.uid, "admin:campaign:upsert", async () => {
            const ref = db.collection(COLLECTIONS.campaigns).doc(campaignId);
            await setDocumentWithAuditTimestamps(ref, body, expectedUpdatedAt);
            const snapshot = await ref.get();
            const campaign = mapCampaign(snapshot.id, snapshot.data() || {});
            await invalidateCatalogContent();
            await writeAuditLog({
                actorUid: viewer.uid,
                actorRole: viewer.role,
                action: "campaign_upserted",
                targetType: "campaign",
                targetId: campaignId,
                payload: body,
            });
            return campaign;
        });
    });

    app.delete("/v1/admin/campaigns/:campaignId", {
        schema: {
            tags: ["Admin"],
            params: z.object({ campaignId: z.string().min(1) }),
            response: {
                200: SuccessResponseSchema,
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, CATALOG_ROLES);
        const { campaignId } = request.params as { campaignId: string };
        return withAdminIdempotency(request, viewer.uid, "admin:campaign:delete", async () => {
            const ref = db.collection(COLLECTIONS.campaigns).doc(campaignId);
            const snapshot = await ref.get();
            const storageObjectsDeleted = snapshot.exists
                ? await deleteStorageBackedMediaUrls([
                    asString(snapshot.get("imageUrl") || snapshot.get("imageURL")),
                    asString(snapshot.get("videoUrl") || snapshot.get("videoURL")),
                ].filter(Boolean))
                : 0;
            await ref.delete();
            await cleanupDeletedCampaignReferences(campaignId);
            await invalidateCatalogContent();
            await writeAuditLog({
                actorUid: viewer.uid,
                actorRole: viewer.role,
                action: "campaign_deleted",
                targetType: "campaign",
                targetId: campaignId,
                payload: {
                    storageObjectsDeleted,
                },
            });
            return { ok: true as const };
        });
    });

    // Manual sales (shop, Instagram, other sites). See lib/manual-sales.ts.
    app.get("/v1/admin/manual-sales", {
        schema: {
            tags: ["Admin"],
            querystring: ManualSaleListQuerySchema,
            response: {
                200: z.array(ManualSaleSchema),
            },
        },
    }, async (request) => {
        await requireSalesRecorder(request);
        const query = ManualSaleListQuerySchema.parse(request.query);
        const snapshot = await db.collection(COLLECTIONS.manualSales)
            .orderBy("createdAt", "desc")
            .limit(query.limit)
            .get();
        return snapshot.docs.map((doc) => mapManualSale(doc.id, doc.data() || {}));
    });

    // Saves the sale and takes its items out of stock in one transaction, so
    // it can't sell the last piece that an app checkout just reserved.
    app.post("/v1/admin/manual-sales", {
        schema: {
            tags: ["Admin"],
            body: ManualSaleMutationSchema,
            response: {
                200: ManualSaleSchema,
            },
        },
    }, async (request) => {
        const { viewer, name } = await requireSalesRecorder(request);
        const body = ManualSaleMutationSchema.parse(request.body);
        if (body.channel === "other" && !body.channelName) {
            badRequest("manual_sale_channel_name_required", "Name the site for an \"other\" sale");
        }
        return withAdminIdempotency(request, viewer.uid, "admin:manual-sale:create", async ({ operationId }) => {
            // Same id on a retry (see withAdminIdempotency), so a sale that
            // committed before a later step failed is not recorded twice.
            const saleId = operationId ?? newId();
            const ref = manualSaleRef(saleId);
            await db.runTransaction(async (transaction) => {
                if ((await transaction.get(ref)).exists) {
                    return;
                }
                const productIds = [...new Set(body.items.map((item) => item.productId))];
                const products = await Promise.all(productIds.map((productId) => transaction.get(db.collection(COLLECTIONS.products).doc(productId))));
                const productsById = new Map(products.map((snapshot) => [snapshot.id, snapshot]));
                const items = body.items.map((item) => {
                    const product = productsById.get(item.productId);
                    if (!product?.exists) {
                        notFound(`Product ${item.productId} was not found`);
                    }
                    const data = product.data() || {};
                    if (data.preorderInventory) badRequest("supplier_managed_product", "Use the preorder flow for imported products");
                    const colors = Array.isArray(data.colors) ? data.colors.map((color) => asString(color)) : [];
                    if (item.color && colors.length > 0 && !colors.includes(item.color)) {
                        badRequest("manual_sale_unknown_color", `Product ${item.productId} has no color ${item.color}`);
                    }
                    return {
                        ...item,
                        color: item.color ?? null,
                        productName: asString(data.name, item.productId),
                        productImageUrl: firstProductImageUrl(data) || null,
                    };
                });
                // Reads products again inside the same transaction, then writes
                // stock; it throws product_out_of_stock when a size runs short.
                await adjustOrderInventory(transaction, items, "reserve");
                addSoldCounts(transaction, products, items, 1);
                transaction.set(ref, {
                    items,
                    channel: body.channel,
                    channelName: body.channel === "other" ? body.channelName ?? null : null,
                    paymentMethod: body.paymentMethod,
                    note: body.note || null,
                    total: manualSaleTotal(items),
                    soldByUid: viewer.uid,
                    soldByName: name,
                    voidedAt: null,
                    voidedByUid: null,
                    createdAt: serverTimestamp(),
                    updatedAt: serverTimestamp(),
                });
            });
            invalidateCatalogCache();
            const snapshot = await ref.get();
            await writeAuditLog({
                actorUid: viewer.uid,
                actorRole: viewer.role,
                action: "manual_sale_created",
                targetType: "manual_sale",
                targetId: saleId,
                payload: body,
            });
            return mapManualSale(saleId, snapshot.data() || {});
        }, { operationIdFactory: newId });
    });

    // Undo for a wrong entry, admins only: puts the stock back and keeps the
    // record (struck through in the app, left out of the sheet).
    app.post("/v1/admin/manual-sales/:saleId/void", {
        schema: {
            tags: ["Admin"],
            params: z.object({ saleId: z.string().min(1) }),
            response: {
                200: ManualSaleSchema,
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, ["admin"]);
        const { saleId } = request.params as { saleId: string };
        return withAdminIdempotency(request, viewer.uid, "admin:manual-sale:void", async () => {
            const ref = manualSaleRef(saleId);
            const items = await db.runTransaction(async (transaction) => {
                const sale = await transaction.get(ref);
                if (!sale.exists) {
                    notFound("Sale not found");
                }
                if (sale.get("voidedAt")) {
                    conflict("manual_sale_already_voided", "This sale was already undone");
                }
                const saleItems = mapManualSale(saleId, sale.data() || {}).items;
                const productIds = [...new Set(saleItems.map((item) => item.productId))];
                const products = await Promise.all(productIds.map((productId) => transaction.get(db.collection(COLLECTIONS.products).doc(productId))));
                await adjustOrderInventory(transaction, saleItems, "release");
                addSoldCounts(transaction, products, saleItems, -1);
                transaction.set(ref, {
                    voidedAt: serverTimestamp(),
                    voidedByUid: viewer.uid,
                    updatedAt: serverTimestamp(),
                }, { merge: true });
                return saleItems;
            });
            invalidateCatalogCache();
            await triggerStockAlertsForReleasedItems(items);
            const snapshot = await ref.get();
            await writeAuditLog({
                actorUid: viewer.uid,
                actorRole: viewer.role,
                action: "manual_sale_voided",
                targetType: "manual_sale",
                targetId: saleId,
                payload: {},
            });
            return mapManualSale(saleId, snapshot.data() || {});
        });
    });

    app.get("/v1/admin/coupons", {
        schema: {
            tags: ["Admin"],
            response: {
                200: z.array(AdminCouponSchema),
            },
        },
    }, async (request) => {
        requireRole(request, CATALOG_ROLES);
        const snapshot = await db.collection(COLLECTIONS.coupons).get();
        return snapshot.docs
            .map((doc) => mapCoupon(doc.id, doc.data() || {}))
            .sort((left, right) => Date.parse(right.createdAt) - Date.parse(left.createdAt));
    });

    app.post("/v1/admin/coupons", {
        schema: {
            tags: ["Admin"],
            body: CouponMutationSchema,
            response: {
                200: AdminCouponSchema,
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, CATALOG_ROLES);
        const body = CouponMutationSchema.parse(request.body);
        const couponId = newId();
        return withAdminIdempotency(request, viewer.uid, "admin:coupon:create", async () => {
            const ref = couponRef(couponId);
            await setDocumentWithAuditTimestamps(ref, { ...body, claimedCount: 0 });
            const snapshot = await ref.get();
            await writeAuditLog({
                actorUid: viewer.uid,
                actorRole: viewer.role,
                action: "coupon_created",
                targetType: "coupon",
                targetId: couponId,
                payload: body,
            });
            return mapCoupon(couponId, snapshot.data() || {});
        });
    });

    // Full replace of the editable fields; claimedCount is kept.
    app.put("/v1/admin/coupons/:couponId", {
        schema: {
            tags: ["Admin"],
            params: z.object({ couponId: z.string().min(1) }),
            body: CouponMutationSchema,
            response: {
                200: AdminCouponSchema,
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, CATALOG_ROLES);
        const { couponId } = request.params as { couponId: string };
        const body = CouponMutationSchema.parse(request.body);
        return withAdminIdempotency(request, viewer.uid, "admin:coupon:update", async () => {
            const ref = couponRef(couponId);
            await db.runTransaction(async (transaction) => {
                const snapshot = await transaction.get(ref);
                if (!snapshot.exists) {
                    notFound("Coupon not found");
                }
                transaction.set(ref, { ...body, updatedAt: serverTimestamp() }, { merge: true });
            });
            const snapshot = await ref.get();
            await writeAuditLog({
                actorUid: viewer.uid,
                actorRole: viewer.role,
                action: "coupon_updated",
                targetType: "coupon",
                targetId: couponId,
                payload: body,
            });
            return mapCoupon(couponId, snapshot.data() || {});
        });
    });

    // Claims stay, so open orders that hold this coupon still settle. Turning
    // a coupon off (active: false) is the gentler choice.
    app.delete("/v1/admin/coupons/:couponId", {
        schema: {
            tags: ["Admin"],
            params: z.object({ couponId: z.string().min(1) }),
            response: {
                200: SuccessResponseSchema,
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, CATALOG_ROLES);
        const { couponId } = request.params as { couponId: string };
        return withAdminIdempotency(request, viewer.uid, "admin:coupon:delete", async () => {
            await couponRef(couponId).delete();
            await writeAuditLog({
                actorUid: viewer.uid,
                actorRole: viewer.role,
                action: "coupon_deleted",
                targetType: "coupon",
                targetId: couponId,
                payload: {},
            });
            return { ok: true as const };
        });
    });

    app.get("/v1/admin/home-settings", {
        schema: {
            tags: ["Admin"],
            response: {
                200: HomeSettingsSchema,
            },
        },
    }, async (request) => {
        requireRole(request, CATALOG_ROLES);
        const snapshot = await homeSettingsRef().get();
        const settings = mapHomeSettings(snapshot.data() || {});
        if (settings.homeSections.length > 0) {
            return settings;
        }

        const [products, categoriesSnapshot] = await Promise.all([
            listPublicCatalogProducts(undefined, PUBLIC_CATALOG_MAX_LIMIT),
            db.collection(COLLECTIONS.categories).orderBy("sortOrder", "asc").get(),
        ]);
        const categories = categoriesSnapshot.docs.map((doc) => mapCategory(doc.id, doc.data() || {}));
        return {
            ...settings,
            homeSections: defaultHomeSectionSettings(settings, categories, products),
        };
    });

    app.put("/v1/admin/home-settings", {
        schema: {
            tags: ["Admin"],
            body: HomeSettingsMutationSchema,
            response: {
                200: HomeSettingsSchema,
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, CATALOG_ROLES);
        const body = HomeSettingsMutationSchema.parse(request.body);
        return withAdminIdempotency(request, viewer.uid, "admin:home-settings:update", async () => {
            await setDocumentWithAuditTimestamps(homeSettingsRef(), body);
            await invalidateCatalogContent();
            await writeAuditLog({
                actorUid: viewer.uid,
                actorRole: viewer.role,
                action: "home_settings_updated",
                targetType: "appSettings",
                targetId: "home",
                payload: body,
            });
            const snapshot = await homeSettingsRef().get();
            return mapHomeSettings(snapshot.data() || {});
        });
    });

    // v2 home config (campaign card + takeover). Admins always read the raw
    // stored values; the customer home route applies the active/expiry rules.
    app.get("/v1/admin/home-config", {
        schema: {
            tags: ["Admin"],
            response: {
                200: HomeConfigSchema,
            },
        },
    }, async (request) => {
        requireRole(request, CATALOG_ROLES);
        const snapshot = await homeSettingsRef().get();
        return mapHomeConfig(snapshot.data() || {});
    });

    app.put("/v1/admin/home-config", {
        schema: {
            tags: ["Admin"],
            body: HomeConfigMutationSchema,
            response: {
                200: HomeConfigSchema,
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, CATALOG_ROLES);
        const body = HomeConfigMutationSchema.parse(request.body);
        return withAdminIdempotency(request, viewer.uid, "admin:home-config:update", async () => {
            await homeSettingsRef().set({
                homeCampaign: body.campaign,
                homeTakeover: body.takeover,
                // Key-optional: an admin app that doesn't know about `live`
                // must not clear a stored live config.
                ...(body.live !== undefined ? { homeLive: body.live } : {}),
                updatedAt: serverTimestamp(),
            }, { merge: true });
            await invalidateCatalogContent();
            await writeAuditLog({
                actorUid: viewer.uid,
                actorRole: viewer.role,
                action: "home_config_updated",
                targetType: "appSettings",
                targetId: "home",
                payload: body,
            });
            const snapshot = await homeSettingsRef().get();
            return mapHomeConfig(snapshot.data() || {});
        });
    });

    // The mobile apps read version gating from Firebase Remote Config, so the
    // admin screen must publish there too — the Firestore doc alone reaches
    // nobody. Best-effort: a Remote Config outage must not fail the save.
    async function publishAppVersionRemoteConfig(
        config: { minimumAppVersion: string; latestAppVersion: string; forceUpdate: boolean },
        log?: { warn?: (payload: unknown, message?: string) => void },
    ) {
        try {
            const template = await remoteConfig.getTemplate();
            template.parameters.minimumAppVersion = {
                ...template.parameters.minimumAppVersion,
                defaultValue: { value: config.minimumAppVersion },
            };
            template.parameters.latestAppVersion = {
                ...template.parameters.latestAppVersion,
                defaultValue: { value: config.latestAppVersion },
            };
            template.parameters.forceUpdate = {
                ...template.parameters.forceUpdate,
                defaultValue: { value: String(config.forceUpdate) },
            };
            await remoteConfig.publishTemplate(template);
        } catch (error) {
            log?.warn?.({ err: error }, "Failed to publish app version config to Remote Config");
            logger.warn("remote_config_publish_failed", {
                message: error instanceof Error ? error.message : String(error),
            });
        }
    }

    app.get("/v1/admin/app-config/mobile", {
        schema: {
            tags: ["Admin"],
            response: {
                200: MobileAppConfigSchema,
            },
        },
    }, async (request) => {
        requireRole(request, ["admin"]);
        const snapshot = await mobileSettingsRef().get();
        return mapMobileAppConfig(snapshot.data() || {});
    });

    app.put("/v1/admin/app-config/mobile", {
        schema: {
            tags: ["Admin"],
            body: MobileAppConfigMutationSchema,
            response: {
                200: MobileAppConfigSchema,
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, ["admin"]);
        const body = MobileAppConfigMutationSchema.parse(request.body);
        return withAdminIdempotency(request, viewer.uid, "admin:mobile-app-config:update", async () => {
            await setDocumentWithAuditTimestamps(mobileSettingsRef(), body);
            invalidateSearchConfigCache();
            await publishAppVersionRemoteConfig(body, request.log);
            await writeAuditLog({
                actorUid: viewer.uid,
                actorRole: viewer.role,
                action: "mobile_app_config_updated",
                targetType: "appSettings",
                targetId: "mobile",
                payload: body,
            });
            const snapshot = await mobileSettingsRef().get();
            return mapMobileAppConfig(snapshot.data() || {});
        });
    });

    app.get("/v1/admin/feedback", {
        schema: {
            tags: ["Admin"],
            querystring: AdminFeedbackQuerySchema,
            response: {
                200: AdminFeedbackListResponseSchema,
            },
        },
    }, async (request) => {
        requireRole(request, ["admin"]);
        const query = AdminFeedbackQuerySchema.parse(request.query);
        let ref = db.collection(COLLECTIONS.feedback).orderBy("createdAt", "desc").limit(query.limit);
        if (query.type) {
            ref = db.collection(COLLECTIONS.feedback)
                .where("type", "==", query.type)
                .orderBy("createdAt", "desc")
                .limit(query.limit) as typeof ref;
        } else if (query.userId) {
            ref = db.collection(COLLECTIONS.feedback)
                .where("userId", "==", query.userId)
                .orderBy("createdAt", "desc")
                .limit(query.limit) as typeof ref;
        }

        const [snapshot, summary] = await Promise.all([
            ref.get(),
            loadFeedbackSummary(query.userId),
        ]);
        let items = snapshot.docs.map((doc) => mapAppFeedback(doc.id, doc.data() || {}));
        if (query.userId && !query.type) {
            items = items.filter((item) => item.userId === query.userId);
        } else if (query.type && query.userId) {
            items = items.filter((item) => item.userId === query.userId);
        }

        return AdminFeedbackListResponseSchema.parse({
            items,
            summary,
        });
    });

    app.get("/v1/admin/audit-logs", {
        schema: {
            tags: ["Admin"],
            querystring: AdminAuditLogQuerySchema,
            response: {
                200: z.array(AuditLogRecordSchema),
            },
        },
    }, async (request) => {
        requireRole(request, ["admin"]);
        const query = AdminAuditLogQuerySchema.parse(request.query);
        let ref = db.collection(COLLECTIONS.auditLogs).orderBy("createdAt", "desc").limit(query.limit);
        if (query.actorUid) {
            ref = db.collection(COLLECTIONS.auditLogs)
                .where("actorUid", "==", query.actorUid)
                .orderBy("createdAt", "desc")
                .limit(query.limit) as typeof ref;
        } else if (query.targetType) {
            ref = db.collection(COLLECTIONS.auditLogs)
                .where("targetType", "==", query.targetType)
                .orderBy("createdAt", "desc")
                .limit(query.limit) as typeof ref;
        }

        const snapshot = await ref.get();
        let items = snapshot.docs.map((doc) => mapAuditLogRecord(doc.id, doc.data() || {}));
        if (query.targetType && !query.actorUid) {
            items = items.filter((item) => item.targetType === query.targetType);
        } else if (query.actorUid && query.targetType) {
            items = items.filter((item) => item.targetType === query.targetType);
        }
        return items;
    });

    app.post("/v1/admin/notifications/send", {
        schema: {
            tags: ["Admin"],
            body: AdminNotificationRequestSchema,
            response: {
                200: AdminNotificationResponseSchema,
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, ["admin"]);
        const body = AdminNotificationRequestSchema.parse(request.body);
        return withAdminIdempotency(request, viewer.uid, "admin:notification:send", async () => {
            const recipientUserIds = body.audience === "all"
                ? (await db.collection(COLLECTIONS.users).get()).docs.map((doc) => doc.id)
                : [body.userId!];

            if (recipientUserIds.length === 0) {
                badRequest("no_notification_recipients", "No notification recipients found");
            }

            let firstNotification: Awaited<ReturnType<typeof createNotification>> | null = null;
            let successCount = 0;
            let failureCount = 0;
            let skippedByPreferenceCount = 0;

            for (const recipientUserId of recipientUserIds) {
                const notification = await createNotification({
                    userId: recipientUserId,
                    type: body.type,
                    title: body.title,
                    body: body.body,
                    payload: body.payload,
                });
                if (!firstNotification) {
                    firstNotification = notification;
                }

                const push = await sendPushNotification({
                    userId: recipientUserId,
                    title: body.title,
                    body: body.body,
                    type: body.type,
                    payload: body.payload,
                });
                successCount += asNumber((push as { successCount?: number }).successCount, 0);
                failureCount += asNumber((push as { failureCount?: number }).failureCount, 0);
                if (Boolean((push as { skippedByPreference?: boolean }).skippedByPreference)) {
                    skippedByPreferenceCount += 1;
                }
            }

            await writeAuditLog({
                actorUid: viewer.uid,
                actorRole: viewer.role,
                action: "notification_sent",
                targetType: "notification",
                targetId: firstNotification?.id || newId(),
                payload: {
                    ...body,
                    recipientCount: recipientUserIds.length,
                    skippedByPreferenceCount,
                },
            });
            return AdminNotificationResponseSchema.parse({
                notification: firstNotification,
                successCount,
                failureCount,
                skippedByPreference: skippedByPreferenceCount > 0,
                recipientCount: recipientUserIds.length,
                skippedByPreferenceCount,
            });
        });
    });

    app.post("/v1/admin/media/upload-url", {
        schema: {
            tags: ["Admin"],
            body: SignedUploadRequestSchema,
            response: {
                200: SignedUploadResponseSchema,
            },
        },
    }, async (request) => {
        requireRole(request, ["staff", "admin"]);
        const body = SignedUploadRequestSchema.parse(request.body);
        const fileExtension = body.fileName.split(".").pop() || "bin";
        const objectPath = `${body.folder}/${newId()}.${fileExtension}`;
        const thumbnailPath = thumbnailObjectPathFor(objectPath);
        const downloadToken = newId();
        const expires = Date.now() + (15 * 60_000);
        const uploadUrl = (() => {
            const baseUrl = resolveExternalBaseUrl(request, "/v1/admin/media/upload-url");
            const params = new URLSearchParams({
                objectPath,
                contentType: body.contentType,
                downloadToken,
            });
            return `${baseUrl}/v1/admin/media/upload?${params.toString()}`;
        })();
        const publicUrl = buildFirebaseMediaDownloadUrl(storage.bucket().name, objectPath, downloadToken);
        const thumbnailUrl = thumbnailPath
            ? buildFirebaseMediaDownloadUrl(storage.bucket().name, thumbnailPath, downloadToken)
            : null;

        return SignedUploadResponseSchema.parse({
            objectPath,
            uploadUrl,
            publicUrl,
            thumbnailUrl,
            expiresAt: new Date(expires).toISOString(),
        });
    });

    app.put("/v1/admin/media/upload", {
        bodyLimit: ADMIN_MEDIA_UPLOAD_BODY_LIMIT,
        schema: {
            tags: ["Admin"],
            querystring: AdminMediaUploadProxyQuerySchema,
            response: {
                200: SuccessResponseSchema,
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, ["staff", "admin"]);

        const query = AdminMediaUploadProxyQuerySchema.parse(request.query);
        requirePublicMediaObjectPath(query.objectPath);
        const contentType = (query.contentType || readRequestHeader(request.headers, "content-type") || "")
            .split(";")[0]
            .trim()
            .toLowerCase();
        if (!ADMIN_MEDIA_UPLOAD_CONTENT_TYPES.has(contentType)) {
            throw new HttpError(415, "media_type_unsupported", "Only JPEG, PNG, WebP, HEIC images and MP4 or QuickTime videos can be uploaded");
        }
        const body = Buffer.isBuffer(request.body)
            ? request.body
            : typeof request.body === "string"
                ? Buffer.from(request.body)
                : Buffer.alloc(0);
        if (!body.length) {
            badRequest("media_upload_empty", "Uploaded media payload is empty");
        }

        const file = storage.bucket().file(query.objectPath);
        const [alreadyExists] = await file.exists();
        if (alreadyExists) {
            conflict("media_object_exists", "Media object already exists");
        }

        await file.save(body, {
            resumable: false,
            metadata: {
                contentType,
                metadata: query.downloadToken
                    ? {
                        firebaseStorageDownloadTokens: query.downloadToken,
                    }
                    : undefined,
            },
        });

        const thumbnailPath = thumbnailObjectPathFor(query.objectPath);
        const isImageUpload = contentType.startsWith("image/");
        if (thumbnailPath && isImageUpload) {
            try {
                const thumbnailBuffer = await sharp(body)
                    .rotate()
                    .resize({
                        width: PRODUCT_THUMBNAIL_MAX_DIMENSION,
                        height: PRODUCT_THUMBNAIL_MAX_DIMENSION,
                        fit: "inside",
                        withoutEnlargement: true,
                    })
                    .jpeg({
                        quality: PRODUCT_THUMBNAIL_QUALITY,
                        mozjpeg: true,
                    })
                    .toBuffer();

                await storage.bucket().file(thumbnailPath).save(thumbnailBuffer, {
                    resumable: false,
                    metadata: {
                        contentType: "image/jpeg",
                        metadata: query.downloadToken
                            ? {
                                firebaseStorageDownloadTokens: query.downloadToken,
                            }
                            : undefined,
                    },
                });
            } catch {
                request.log.warn({ objectPath: query.objectPath }, "failed_to_generate_product_thumbnail");
            }
        }

        await writeAuditLog({
            actorUid: viewer.uid,
            actorRole: viewer.role,
            action: "media_uploaded",
            targetType: "media",
            targetId: query.objectPath,
            payload: { contentType, bytes: body.length },
        });
        return { ok: true as const };
    });

    app.get("/v1/media/thumbnail", {
        schema: {
            tags: ["Media"],
            querystring: PublicMediaQuerySchema,
        },
    }, async (request, reply) => {
        const query = PublicMediaQuerySchema.parse(request.query);
        if (!isPublicMediaObjectPath(query.objectPath)) {
            notFound("Media not found");
        }

        const thumbnailPath = thumbnailObjectPathFor(query.objectPath);
        if (!thumbnailPath) {
            notFound("Thumbnail not found");
        }

        reply.header("Cache-Control", "public, max-age=86400, s-maxage=86400");
        const downloadUrl = await getOrCreateProductThumbnailDownloadUrl(query.objectPath);
        return reply.redirect(downloadUrl);
    });

    app.get("/v1/media", {
        schema: {
            tags: ["Media"],
            querystring: PublicMediaQuerySchema,
        },
    }, async (request, reply) => {
        const query = PublicMediaQuerySchema.parse(request.query);
        if (!isPublicMediaObjectPath(query.objectPath)) {
            notFound("Media not found");
        }

        const file = storage.bucket().file(query.objectPath);
        const [exists] = await file.exists();
        if (!exists) {
            notFound("Media not found");
        }

        const [metadata] = await file.getMetadata().catch(() => [{} as Record<string, unknown>]);
        const metadataRecord = ((metadata as { metadata?: unknown }).metadata ?? {}) as Record<string, unknown>;
        let downloadToken = asString(metadataRecord.firebaseStorageDownloadTokens);
        if (!downloadToken) {
            downloadToken = newId();
            await file.setMetadata({
                metadata: {
                    ...metadataRecord,
                    firebaseStorageDownloadTokens: downloadToken,
                },
            });
        }

        reply.header("Cache-Control", "public, max-age=60");
        return reply.redirect(buildFirebaseMediaDownloadUrl(storage.bucket().name, query.objectPath, downloadToken));
    });

    app.delete("/v1/admin/media", {
        schema: {
            tags: ["Admin"],
            querystring: AdminMediaDeleteQuerySchema,
            response: {
                200: SuccessResponseSchema,
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, ["admin"]);
        const query = AdminMediaDeleteQuerySchema.parse(request.query);
        const bucket = storage.bucket();
        const objectPath = query.objectPath || storageObjectPathFromUrl(query.url || "", bucket.name);
        if (!objectPath) {
            badRequest("media_path_invalid", "Unable to resolve storage object path");
        }
        requirePublicMediaObjectPath(objectPath);

        try {
            await bucket.file(objectPath).delete({ ignoreNotFound: true });
            const thumbnailPath = thumbnailObjectPathFor(objectPath);
            if (thumbnailPath) {
                await bucket.file(thumbnailPath).delete({ ignoreNotFound: true });
            }
        } catch {
            badRequest("media_delete_failed", "Unable to delete media asset");
        }

        await writeAuditLog({
            actorUid: viewer.uid,
            actorRole: viewer.role,
            action: "media_deleted",
            targetType: "media",
            targetId: objectPath,
            payload: { objectPath },
        });
        return { ok: true as const };
    });

    app.post("/v1/admin/orders/:orderId/boxfox-cancellation", {
        schema: {
            tags: ["Admin"],
            params: z.object({ orderId: z.string().min(1) }),
            body: BoxfoxCancellationProof,
            response: { 200: SuccessResponseSchema },
        },
    }, async request => {
        const viewer = requireRole(request, ["admin"]);
        const { orderId } = request.params as { orderId: string };
        const proof = BoxfoxCancellationProof.parse(request.body);
        return withAdminIdempotency(request, viewer.uid, "admin:boxfox:confirm-cancellation", async () => {
            const order = await db.collection(COLLECTIONS.orders).doc(orderId).get();
            if (!order.exists) notFound("Order not found");
            await cancelOrderDelivery(orderId, order.get("deliveryJob") || {}, { ...proof, verifiedBy: viewer.uid });
            return { ok: true as const };
        });
    });

    app.patch("/v1/admin/orders/:orderId/status", {
        schema: {
            tags: ["Admin"],
            params: z.object({ orderId: z.string().min(1) }),
            body: AdminOrderStatusSchema,
            response: {
                200: OrderResponseSchema,
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, ["staff", "admin"]);
        const { orderId } = request.params as { orderId: string };
        const body = AdminOrderStatusSchema.parse(request.body);
        if (body.expected && body.paymentStatus) {
            badRequest("invalid_payment_update", "Conditional fulfillment cannot change payment status");
        }
        if (viewer.role !== "admin" && body.paymentStatus != null) {
            forbidden("Only admins can change payment status");
        }
        return withAdminIdempotency(request, viewer.uid, "admin:order:status", async () => {
            const ref = db.collection(COLLECTIONS.orders).doc(orderId);
            if (body.paymentStatus === "refunded") {
                const settlement = await confirmOrderRefund(orderId, body.status);
                const { order } = settlement;
                if (order.status === "cancelled" && order.deliveryJob && order.deliveryJob.status !== "cancelled") {
                    await cancelOrderDelivery(orderId, order.deliveryJob);
                }
                await syncSoldCount(orderId);
                if (settlement.newlyConfirmed) {
                    await writeOrderEvent(orderId, "refund_confirmed", {
                        status: order.status,
                        paymentStatus: order.paymentStatus,
                        actorUid: viewer.uid,
                        amount: order.refundRequest?.amount,
                        externalReference: order.refundRequest?.externalReference,
                    });
                    if (order.status !== settlement.previousStatus) {
                        await notifyOrderStatus(order, order.status);
                    }
                    await writeAuditLog({
                        actorUid: viewer.uid,
                        actorRole: viewer.role,
                        action: "refund_confirmed",
                        targetType: "order",
                        targetId: orderId,
                        payload: order.refundRequest || {},
                    });
                }
                invalidateAdminDashboardCache();
                const updated = await ref.get();
                return mapOrder(updated.id, updated.data() || {});
            }
            const snapshot = await ref.get();
            if (!snapshot.exists) {
                notFound("Order not found");
            }

            checkOrderVersion(body.expected, snapshot.data() || {});
            let expected = body.expected;
            const previousStatus = asString(snapshot.get("status"), "pending");
            if (asString(snapshot.get("paymentStatus")) === "refunded" && body.paymentStatus) {
                conflict("payment_status_terminal", "Refunded payments cannot be reopened");
            }
            assertOrderStatusTransition(previousStatus, body.status);

            const qpay = snapshot.get("paymentMethod") === "qpay";
            const markPaid = body.paymentStatus === "paid" && snapshot.get("paymentStatus") !== "paid";
            const cancellingUnpaidQPay = body.status === "cancelled" && qpay
                && !["paid", "refunded"].includes(asString(snapshot.get("paymentStatus")));
            const paymentRef = db.collection(COLLECTIONS.payments).doc(orderId);
            let closedInvoiceId: string | undefined;
            if (cancellingUnpaidQPay) {
                if (hasDispatchedInventory(snapshot.data() || {})) {
                    conflict("order_dispatched", "Dispatched goods require a return before cancellation");
                }
                const invoiceId = asString(snapshot.data()?.paymentSession?.invoiceId);
                const paymentInvoice = asString((await paymentRef.get()).get("invoiceId"));
                if (paymentInvoice && paymentInvoice !== invoiceId) {
                    conflict("qpay_invoice_mismatch", "The saved QPay invoice does not match the order");
                }
                if (markPaid && !invoiceId) {
                    conflict("qpay_payment_not_verified", "QPay has not verified this order as paid");
                }
                if (invoiceId) {
                    const payment = await closeQPayInvoice(snapshot, invoiceId, {
                        missingInvoiceIsClosed: true, staffCancel: true, requirePaid: markPaid,
                    });
                    if (payment.isPaid) {
                        const settled = await finalizePaidOrder(orderId, payment.paidAmount, {
                            cancelOrder: true,
                            expectedInvoiceId: invoiceId,
                            expected,
                        });
                        if (expected) expected = { status: settled.status, paymentStatus: settled.paymentStatus };
                        if (settled.paymentStatus !== "paid") {
                            conflict("payment_amount_mismatch", "QPay did not return a positive payment amount");
                        }
                    } else {
                        closedInvoiceId = invoiceId;
                    }
                }
            } else if (markPaid) {
                if (qpay) {
                    const payment = await verifyQPayPaymentForOrder(orderId, {});
                    if (!payment.isPaid) {
                        conflict("qpay_payment_not_verified", "QPay has not verified this order as paid");
                    }
                    const finalizedOrder = await finalizePaidOrder(orderId, payment.paidAmount);
                    if (finalizedOrder.paymentStatus !== "paid") {
                        conflict("payment_amount_mismatch", "Paid amount does not cover the order total");
                    }
                } else {
                    await finalizePaidOrder(orderId, null, { allowMissingAmount: true });
                }
            }

            const transition = await db.runTransaction(async (transaction) => {
                const current = await transaction.get(ref);
                if (!current.exists) {
                    notFound("Order not found");
                }
                const orderData = current.data() || {};
                const currentStatus = asString(orderData.status, "pending");
                const currentPaymentStatus = asString(orderData.paymentStatus, "pending");
                checkOrderVersion(expected, orderData);
                if (body.expected && (body.status === "shipped" || body.status === "delivered")
                    && (currentStatus === "pending" || currentStatus === "confirmed")
                    && orderHasPreorderItems(mapOrder(orderId, orderData))) {
                    conflict("ub_arrival_required", "Confirm receipt before shipping a preorder");
                }
                assertOrderStatusTransition(currentStatus, body.status);
                if (currentPaymentStatus === "refunded" && body.paymentStatus) {
                    conflict("payment_status_terminal", "Refunded payments cannot be reopened");
                }
                if (currentPaymentStatus === "paid" && body.paymentStatus && body.paymentStatus !== "paid") {
                    conflict("payment_status_terminal", "Paid payments require refund settlement");
                }
                if (body.status === "cancelled" && hasDispatchedInventory(orderData)) {
                    conflict("order_dispatched", "Dispatched goods require a return before cancellation");
                }
                // A webhook may have confirmed fulfillment during the provider calls.
                // Staff must see that payment before cancelling a now-paid order.
                if (cancellingUnpaidQPay && !markPaid && currentPaymentStatus === "paid" && currentStatus !== "cancelled") {
                    conflict("payment_status_changed", "Payment was confirmed during cancellation; refresh the order");
                }
                if (body.paymentStatus === "paid" && currentPaymentStatus !== "paid") {
                    conflict("payment_status_changed", "Payment changed during the status update; retry after refreshing the order");
                }
                const closeUnpaid = body.status === "cancelled" && orderData.paymentMethod === "qpay"
                    && currentPaymentStatus !== "paid" && currentPaymentStatus !== "refunded";
                const invoiceId = asString(orderData.paymentSession?.invoiceId);
                if (closeUnpaid && invoiceId && (invoiceId !== closedInvoiceId || orderData.qpayCancellationReceipt?.invoiceId === invoiceId)) {
                    conflict("checkout_state_changed", "QPay invoice changed during cancellation");
                }
                const nextPaymentStatus = closeUnpaid
                    ? (body.paymentStatus === "failed" ? "failed" : "expired")
                    : body.paymentStatus || currentPaymentStatus;
                if (
                    asString(orderData.paymentMethod) === "qpay"
                    && nextPaymentStatus !== "paid"
                    && body.status !== "pending"
                    && body.status !== "cancelled"
                ) {
                    conflict("unpaid_order_fulfillment_forbidden", "QPay orders must be paid before fulfillment");
                }
                // The payment may have completed before staff opened this order,
                // or while an explicit paid + cancelled request was verifying it.
                let cancellationRefund: z.infer<typeof RefundRequestSchema> | undefined;
                let priorConfirmedRefund: z.infer<typeof RefundRequestSchema> | undefined;
                if (body.status === "cancelled" && orderData.paymentMethod === "qpay" && currentPaymentStatus === "paid") {
                    const payment = await transaction.get(paymentRef);
                    const received = asNumber(payment.get("paidAmount"),
                        asNumber(orderData.paymentSession?.paidAmount, asNumber(orderData.total)));
                    if (received <= 0 && asNumber(orderData.total) > 0) {
                        conflict("payment_amount_mismatch", "A paid cancellation requires a positive receipt");
                    }
                    const existing = orderData.refundRequest || payment.get("refundRequest");
                    const existingAmount = existing?.amount ?? asNumber(orderData.total);
                    if (received > 0 && !existing) {
                        cancellationRefund = automaticQPayRefund(orderId, received, "QPay payment on a cancelled order");
                    } else if (existing && existingAmount < received && currentStatus !== "cancelled") {
                        // Preserve settled money and its bank reference. Only the
                        // remaining balance can be requested on cancellation.
                        if (existing.status === "confirmed" && existing.externalReference && !orderData.priorConfirmedRefund) {
                            priorConfirmedRefund = RefundRequestSchema.parse({ ...existing, amount: existingAmount });
                            cancellationRefund = automaticQPayRefund(orderId, received - existingAmount, "Remaining QPay balance on a cancelled order");
                        } else if (existing.status === "requested" && !existing.externalReference && existing.requestedBy === "system:qpay") {
                            cancellationRefund = automaticQPayRefund(orderId, received, "QPay payment on a cancelled order");
                        } else {
                            conflict("refund_amount_conflict", "Confirm the existing partial refund before cancellation");
                        }
                    }
                }
                const refundUpdate = {
                    ...(cancellationRefund ? { refundRequest: cancellationRefund } : {}),
                    ...(priorConfirmedRefund ? { priorConfirmedRefund } : {}),
                };
                const orderUpdate: Record<string, unknown> = {
                    status: body.status,
                    ...refundUpdate,
                    paymentStatus: nextPaymentStatus,
                    ...deletedCustomerOrderDataPatch(orderData.userId, body.status),
                    updatedAt: serverTimestamp(),
                };
                if ((body.paymentStatus || closeUnpaid) && orderData.paymentSession) {
                    orderUpdate.paymentSession = {
                        ...orderData.paymentSession,
                        status: nextPaymentStatus,
                        updatedAt: serverTimestamp(),
                    };
                }
                const coupons = await prepareOrderCouponSettlement(transaction, orderId, orderData);
                let releasedItems: unknown = null;
                if (body.status === "cancelled" && !needsBoxfoxCancellation(orderData) && hasReservedInventory(orderData)) {
                    if (await incrementOrderInventory(transaction, orderData)) {
                        releasedItems = orderData.items;
                    }
                    orderUpdate.inventoryReserved = false;
                }
                if (!orderData.marketStockSettled && ["processing", "shipped", "delivered"].includes(body.status)
                    && Array.isArray(orderData.items) && orderData.items.some(item => item.managedPreorder)) {
                    await adjustOrderInventory(transaction, orderData.items.filter(item => item.managedPreorder), "received");
                    orderUpdate.marketStockSettled = true;
                }
                // A paid order keeps its used coupon; an unpaid one gives it back.
                if (body.status === "cancelled" && nextPaymentStatus !== "paid") {
                    coupons.release();
                }
                transaction.set(ref, orderUpdate, { merge: true });
                if (body.paymentStatus || closeUnpaid || cancellationRefund) {
                    transaction.set(paymentRef, {
                        ...refundUpdate,
                        status: nextPaymentStatus,
                        updatedAt: serverTimestamp(),
                    }, { merge: true });
                }
                return {
                    previousStatus: currentStatus,
                    cancellationRefund,
                    nextPaymentStatus,
                    releasedItems,
                    deliveryJob: orderData.deliveryJob as Record<string, unknown> | undefined,
                };
            });
            if (transition.cancellationRefund) {
                await recordAutomaticRefund(transition.cancellationRefund);
            }
            if (transition.releasedItems) {
                invalidateCatalogCache();
                await triggerStockAlertsForReleasedItems(transition.releasedItems);
            }
            if (body.status === "cancelled" && transition.deliveryJob) {
                await cancelOrderDelivery(orderId, transition.deliveryJob);
            }
            await syncSoldCount(orderId);

            const updated = await ref.get();
            const order = mapOrder(updated.id, updated.data() || {});
            await writeOrderEvent(orderId, "order_status_updated", {
                status: body.status,
                paymentStatus: transition.nextPaymentStatus,
                actorUid: viewer.uid,
                refundConfirmed: false,
            });
            // Preorder orders skip the courier dispatch at payment; advancing
            // to processing/shipped is the "goods arrived" signal, so queue the
            // delivery job now. queueBoxfoxOrderSync is a no-op for jobs that
            // are already queued or further along.
            if (
                (body.status === "processing" || body.status === "shipped")
                && orderHasPreorderItems(order)
                && order.deliveryOption === "delivery"
                && order.paymentStatus === "paid"
                && currentBoxfoxConfig().enabled
            ) {
                await queueBoxfoxOrderSync(orderId);
            }
            if (body.status !== transition.previousStatus) {
                await notifyOrderStatus(order, body.status);
            }
            await writeAuditLog({
                actorUid: viewer.uid,
                actorRole: viewer.role,
                action: "order_status_updated",
                targetType: "order",
                targetId: orderId,
                payload: body,
            });
            invalidateAdminDashboardCache();
            return order;
        });
    });

    app.get("/v1/admin/orders", {
        schema: {
            tags: ["Admin"],
            querystring: AdminCollectionListQuerySchema,
            response: {
                200: z.array(OrderResponseSchema),
            },
        },
    }, async (request) => {
        requireRole(request, ["staff", "admin"]);
        const query = AdminCollectionListQuerySchema.parse(request.query);
        let ref = db.collection(COLLECTIONS.orders).orderBy("createdAt", "desc");
        if (query.limit != null) {
            ref = ref.limit(normalizeListLimit(query.limit, 500, 500));
        }
        const snapshot = await ref.get();
        return snapshot.docs.map((doc) => mapOrder(doc.id, doc.data() || {}));
    });

    app.get("/v1/admin/orders/:orderId", {
        schema: {
            tags: ["Admin"],
            params: z.object({ orderId: z.string().min(1).regex(/^[^/]+$/) }),
            response: { 200: OrderResponseSchema },
        },
    }, async (request) => {
        requireRole(request, ["staff", "admin"]);
        const { orderId } = request.params as { orderId: string };
        const snapshot = await db.collection(COLLECTIONS.orders).doc(orderId).get();
        if (!snapshot.exists) throw new HttpError(404, "order_not_found", "Order not found");
        return mapOrder(snapshot.id, snapshot.data() || {});
    });

    app.post("/v1/admin/orders/:orderId/refund-request", {
        schema: {
            tags: ["Admin"],
            params: z.object({ orderId: z.string().min(1) }),
            body: RefundRequestMutationSchema,
            response: {
                200: RefundRequestSchema,
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, ["staff", "admin"]);
        const { orderId } = request.params as { orderId: string };
        const body = RefundRequestMutationSchema.parse(request.body);
        return withAdminIdempotency(request, viewer.uid, "admin:order:refund-request", async () => {
            const orderRef = db.collection(COLLECTIONS.orders).doc(orderId);
            const paymentRef = db.collection(COLLECTIONS.payments).doc(orderId);
            const result = await db.runTransaction(async (transaction) => {
                const snapshot = await transaction.get(orderRef);
                if (!snapshot.exists) {
                    notFound("Order not found");
                }

                const existingRefundRequest = snapshot.get("refundRequest");
                if (existingRefundRequest && typeof existingRefundRequest === "object") {
                    const refundRequest = RefundRequestSchema.parse(existingRefundRequest);
                    const externalReference = body.externalReference;
                    if (externalReference && externalReference !== refundRequest.externalReference) {
                        if (snapshot.get("priorConfirmedRefund")?.externalReference === externalReference.trim()) {
                            conflict("refund_reference_conflict", "This settlement reference was already used for a partial refund");
                        }
                        if (refundRequest.status === "confirmed" || refundRequest.externalReference?.trim()) {
                            conflict("refund_reference_conflict", "The refund already has a settlement reference");
                        }
                        if (asString(snapshot.get("paymentStatus")) !== "paid") {
                            badRequest("refund_not_allowed", "Settlement details require a paid order");
                        }
                        if (body.amount != null && body.amount !== (refundRequest.amount ?? asNumber(snapshot.get("total")))) {
                            conflict("refund_amount_conflict", "The existing refund amount cannot be changed");
                        }
                        const updatedRefundRequest = { ...refundRequest, externalReference };
                        const update = { refundRequest: updatedRefundRequest, updatedAt: serverTimestamp() };
                        transaction.set(orderRef, update, { merge: true });
                        transaction.set(paymentRef, update, { merge: true });
                        return { action: "refund_reference_updated" as const, refundRequest: updatedRefundRequest };
                    }
                    return {
                        action: null,
                        refundRequest,
                    };
                }

                const order = mapOrder(snapshot.id, snapshot.data() || {});
                if (order.paymentStatus !== "paid") {
                    badRequest("refund_not_allowed", "Refund requests require a paid order");
                }
                // A reference-only update above can omit the amount. A new request
                // must never turn a client parsing failure into a full refund.
                const refundAmount = body.amount;
                if (refundAmount == null || refundAmount <= 0 || refundAmount > order.total) {
                    badRequest("refund_amount_invalid", "Refund amount must be greater than zero and no more than the order total");
                }

                const refundRequest = RefundRequestSchema.parse({
                    orderId,
                    requestedBy: viewer.uid,
                    reason: body.reason,
                    notes: body.notes ?? null,
                    amount: refundAmount,
                    externalReference: body.externalReference ?? null,
                    status: "requested",
                    createdAt: new Date().toISOString(),
                    confirmedAt: null,
                });

                transaction.set(orderRef, {
                    refundRequest,
                    updatedAt: serverTimestamp(),
                }, { merge: true });
                transaction.set(paymentRef, {
                    refundRequest,
                    updatedAt: serverTimestamp(),
                }, { merge: true });
                return { action: "refund_requested" as const, refundRequest };
            });

            if (!result.action) {
                return result.refundRequest;
            }

            await writeOrderEvent(orderId, result.action, {
                requestedBy: viewer.uid,
                amount: result.refundRequest.amount,
                reason: result.refundRequest.reason,
                externalReference: result.refundRequest.externalReference,
            });
            await writeAuditLog({
                actorUid: viewer.uid,
                actorRole: viewer.role,
                action: result.action,
                targetType: "order",
                targetId: orderId,
                payload: result.refundRequest,
            });
            return result.refundRequest;
        });
    });

    app.get("/v1/admin/users", {
        schema: {
            tags: ["Admin"],
            querystring: AdminCollectionListQuerySchema,
            response: {
                200: z.array(AdminUserProfileSchema),
            },
        },
    }, async (request) => {
        requireRole(request, ["admin"]);
        const query = AdminCollectionListQuerySchema.parse(request.query);
        let ref = db.collection(COLLECTIONS.users).orderBy("createdAt", "desc");
        if (query.limit != null) {
            ref = ref.limit(normalizeListLimit(query.limit, 500, 500));
        }
        const snapshot = await ref.get();
        return snapshot.docs.map((doc) => {
            const profile = mapUserProfile(doc.id, doc.data() || {});
            return AdminUserProfileSchema.parse({ ...profile, canRecordSales: canRecordSales(profile.role, doc.data()) });
        });
    });

    // Turns "record sales" on or off for one worker. Admins always can.
    app.patch("/v1/admin/users/:userId/sales-access", {
        schema: {
            tags: ["Admin"],
            params: z.object({ userId: z.string().min(1) }),
            body: SalesAccessMutationSchema,
            response: {
                200: SuccessResponseSchema,
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, ["admin"]);
        const { userId } = request.params as { userId: string };
        const body = SalesAccessMutationSchema.parse(request.body);
        return withAdminIdempotency(request, viewer.uid, "admin:user:sales-access", async () => {
            const userRef = db.collection(COLLECTIONS.users).doc(userId);
            const snapshot = await userRef.get();
            if (!snapshot.exists) {
                notFound("User not found");
            }
            if (body.canRecordSales && asString(snapshot.get("role")) !== "staff") {
                badRequest("sales_access_staff_only", "Only workers need this switch; admins can always record sales");
            }
            await userRef.set({ canRecordSales: body.canRecordSales, updatedAt: serverTimestamp() }, { merge: true });
            await writeAuditLog({
                actorUid: viewer.uid,
                actorRole: viewer.role,
                action: "user_sales_access_updated",
                targetType: "user",
                targetId: userId,
                payload: body,
            });
            return { ok: true as const };
        });
    });

    app.patch("/v1/admin/users/:userId/role", {
        schema: {
            tags: ["Admin"],
            params: z.object({ userId: z.string().min(1) }),
            body: UserRoleMutationSchema,
            response: {
                200: SuccessResponseSchema,
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, ["admin"]);
        const { userId } = request.params as { userId: string };
        const body = UserRoleMutationSchema.parse(request.body);
        if (userId === viewer.uid && body.role !== "admin") {
            badRequest("self_role_change_forbidden", "You cannot remove your own admin access");
        }
        return withAdminIdempotency(request, viewer.uid, "admin:user:role", async () => {
            const roleVersion = Date.now();
            const userRecord = await auth.getUser(userId);
            const userRef = db.collection(COLLECTIONS.users).doc(userId);
            // Removing staff also drops their allowlist entry; otherwise the
            // next admin session bootstrap would grant the role right back.
            let removedAllowlistPhone: string | null = null;
            if (body.role === "customer") {
                const phone = userRecord.phoneNumber || asString((await userRef.get()).get("phone"));
                const normalizedPhone = phone ? normalizePhone(phone) : "";
                if (normalizedPhone && (await allowlistRef(normalizedPhone).get()).exists) {
                    await allowlistRef(normalizedPhone).delete();
                    removedAllowlistPhone = normalizedPhone;
                }
            }
            await auth.setCustomUserClaims(userId, {
                ...(userRecord.customClaims || {}),
                role: body.role,
                roleVersion,
            });
            await auth.revokeRefreshTokens(userId);
            await userRef.set({
                role: body.role,
                roleVersion,
                // A new role starts without "record sales"; an admin turns it on again.
                canRecordSales: false,
                updatedAt: serverTimestamp(),
            }, { merge: true });
            await writeAuditLog({
                actorUid: viewer.uid,
                actorRole: viewer.role,
                action: "user_role_updated",
                targetType: "user",
                targetId: userId,
                payload: { ...body, removedAllowlistPhone },
            });
            return { ok: true as const };
        });
    });

    app.patch("/v1/admin/reviews/:reviewId", {
        schema: {
            tags: ["Admin"],
            params: z.object({ reviewId: z.string().min(1) }),
            body: ReviewModerationSchema,
            response: {
                200: ProductReviewSchema,
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, ["admin"]);
        const { reviewId } = request.params as { reviewId: string };
        const body = ReviewModerationSchema.parse(request.body);
        return withAdminIdempotency(request, viewer.uid, "admin:review:moderate", async () => {
            const ref = db.collection(COLLECTIONS.reviews).doc(reviewId);
            let snapshot = await ref.get();
            if (!snapshot.exists) {
                notFound("Review not found");
            }

            await ref.set({
                status: body.status,
                updatedAt: serverTimestamp(),
                moderatedBy: viewer.uid,
            }, { merge: true });
            snapshot = await ref.get();
            const productId = asString(snapshot.get("productId"));
            if (productId) {
                await recomputeProductRatingAggregate(productId);
            }
            await writeAuditLog({
                actorUid: viewer.uid,
                actorRole: viewer.role,
                action: "review_moderated",
                targetType: "review",
                targetId: reviewId,
                payload: body,
            });
            invalidateAdminDashboardCache();
            return mapReview(snapshot.id, snapshot.data() || {});
        });
    });

    app.get("/v1/admin/reviews", {
        schema: {
            tags: ["Admin"],
            querystring: AdminReviewQuerySchema,
            response: {
                200: z.array(ProductReviewSchema),
            },
        },
    }, async (request) => {
        requireRole(request, ["admin"]);
        const query = AdminReviewQuerySchema.parse(request.query);
        let ref = db.collection(COLLECTIONS.reviews)
            .orderBy("createdAt", "desc")
            .limit(normalizeListLimit(query.limit, 500, 500));
        if (query.status) {
            ref = db.collection(COLLECTIONS.reviews)
                .where("status", "==", query.status)
                .orderBy("createdAt", "desc")
                .limit(normalizeListLimit(query.limit, 500, 500)) as typeof ref;
        }
        const snapshot = await ref.get();
        return snapshot.docs.map((doc) => mapReview(doc.id, doc.data() || {}));
    });

    app.post("/v1/admin/maintenance/reindex-search", {
        schema: {
            tags: ["Admin"],
            response: {
                200: z.object({ indexed: z.number().int().nonnegative() }),
            },
        },
    }, async (request) => {
        requireRole(request, ["admin"]);
        const snapshot = await db.collection(COLLECTIONS.products).where("status", "==", "active").get();
        for (const doc of snapshot.docs) {
            const product = mapProduct(doc.id, doc.data() || {});
            await upsertAlgoliaProduct(product);
        }
        return { indexed: snapshot.size };
    });

    app.post("/v1/admin/maintenance/find-duplicate-products", {
        schema: {
            tags: ["Admin"],
            response: {
                200: DuplicateProductReportSchema,
            },
        },
    }, async (request) => {
        requireRole(request, ["admin"]);
        return buildDuplicateProductReport();
    });

    app.post("/v1/admin/maintenance/delete-duplicate-products", {
        schema: {
            tags: ["Admin"],
            body: DeleteDuplicateProductsRequestSchema,
            response: {
                200: DeleteDuplicateProductsResponseSchema,
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, ["admin"]);
        const body = DeleteDuplicateProductsRequestSchema.parse(request.body);
        return withAdminIdempotency(request, viewer.uid, "admin:maintenance:delete-duplicate-products", async () => {
            let deleted = 0;
            let storageObjectsDeleted = 0;

            // Preflight every candidate before removing any files or records.
            const candidates = [];
            for (const productId of new Set(body.productIds)) {
                const snapshot = await db.collection(COLLECTIONS.products).doc(productId).get();
                if (snapshot.exists && snapshot.get("preorderInventory")) {
                    conflict("supplier_product_linked", "Archive imported products to preserve their inventory history");
                }
                candidates.push(snapshot);
            }
            for (const snapshot of candidates) {
                const productId = snapshot.id;
                const ref = db.collection(COLLECTIONS.products).doc(productId);
                if (!snapshot.exists) {
                    continue;
                }

                if (body.deleteStorageObjects) {
                    storageObjectsDeleted += await deleteStorageBackedMediaUrls(
                        [
                            ...extractImageUrls(snapshot.get("images")),
                            asString(snapshot.get("videoUrl") || snapshot.get("videoURL")),
                        ].filter(Boolean),
                        { deleteProductThumbnails: true },
                    );
                }

                await ref.delete();
                await cleanupDeletedProductReferences(productId);
                await deleteAlgoliaProduct(productId);
                deleted += 1;
            }

            if (deleted > 0) {
                await invalidateCatalogContent();
            }

            await writeAuditLog({
                actorUid: viewer.uid,
                actorRole: viewer.role,
                action: "duplicate_products_deleted",
                targetType: "product",
                targetId: deleted > 0 ? body.productIds[0] : "none",
                payload: {
                    productIds: body.productIds,
                    deleted,
                    storageObjectsDeleted,
                },
            });

            return {
                deleted,
                storageObjectsDeleted,
            };
        });
    });

    app.post("/v1/admin/maintenance/seed", {
        schema: {
            tags: ["Admin"],
            body: SeedManifestSchema,
            response: {
                200: SeedJobResultSchema,
            },
        },
    }, async (request) => {
        const viewer = requireRole(request, ["admin"]);
        const body = SeedManifestSchema.parse(request.body);
        return withAdminIdempotency(request, viewer.uid, "admin:maintenance:seed", async () => {
            const result = await applySeedManifest(body);
            await invalidateCatalogContent();
            await writeAuditLog({
                actorUid: viewer.uid,
                actorRole: viewer.role,
                action: "seed_applied",
                targetType: "opsState",
                targetId: "seed",
                payload: result,
            });
            return result;
        });
    });

    app.post("/v1/admin/maintenance/sync-delivery-metadata", {
        schema: {
            tags: ["Admin"],
            response: {
                200: z.object({
                    duuregCount: z.number().int().nonnegative(),
                    horooCount: z.number().int().nonnegative(),
                }),
            },
        },
    }, async (request) => {
        requireRole(request, ["admin"]);
        const metadata = await fetchBoxfoxGeoMetadata();
        await boxfoxMetadataRef().set({
            ...metadata,
            updatedAt: serverTimestamp(),
        }, { merge: true });
        return {
            duuregCount: metadata.duuregList.length,
            horooCount: metadata.horooList.length,
        };
    });

    app.post("/v1/admin/maintenance/reconcile-payments", {
        schema: {
            tags: ["Admin"],
            response: {
                200: z.object({
                    checked: z.number().int().nonnegative(),
                    finalized: z.number().int().nonnegative(),
                    expired: z.number().int().nonnegative(),
                }),
            },
        },
    }, async (request) => {
        requireRole(request, ["admin"]);
        return reconcilePendingPayments(25);
    });

    // Runs the nightly Google Sheet export now (see lib/sales-sheet.ts).
    app.post("/v1/admin/maintenance/sync-sales-sheet", {
        schema: {
            tags: ["Admin"],
            response: {
                200: SalesSheetSyncResultSchema,
            },
        },
    }, async (request) => {
        requireRole(request, ["admin"]);
        const spreadsheetId = getSalesSheetId();
        if (!spreadsheetId) {
            badRequest("sales_sheet_not_configured", "Google Sheet тохируулаагүй байна (SALES_SHEET_ID).");
        }
        return syncSalesSheet(spreadsheetId);
    });

    app.post("/v1/webhooks/qpay", {
        schema: {
            tags: ["Webhooks"],
            body: z.record(z.any()),
            response: {
                200: QPayWebhookResponseSchema,
            },
        },
    }, async (request) => {
        assertSharedSecret(request.headers, getQPayWebhookSecret(), "QPay webhook");
        const body = request.body as Record<string, unknown>;
        const fingerprint = await reserveWebhookFingerprint("qpay", body);
        const invoiceId = asString(body.invoice_id || body.invoiceId);
        const orderIdFromPayload = asString(body.sender_invoice_no || body.orderId);

        let orderId = orderIdFromPayload;
        if (!orderId && invoiceId) {
            const paymentSnapshot = await db.collection(COLLECTIONS.payments)
                .where("invoiceId", "==", invoiceId)
                .limit(1)
                .get();
            if (!paymentSnapshot.empty) {
                orderId = paymentSnapshot.docs[0].id;
            }
        }

        if (fingerprint.duplicate) {
            const snapshot = await db.collection(COLLECTIONS.opsState).doc(fingerprint.refId).get();
            const status = asString(snapshot.get("status"), "processed");
            if (status !== "processed" && status !== "ignored") {
                conflict("webhook_in_progress", "A matching webhook is already being processed");
            }
            return QPayWebhookResponseSchema.parse({
                received: true,
                orderId: asString(snapshot.get("orderId")) || orderId || null,
                duplicate: true,
                status: status === "ignored" ? "ignored" : "processed",
            });
        }

        try {
            let status: "processed" | "ignored" = "ignored";
            if (orderId) {
                const verification = await verifyQPayPaymentForOrder(orderId, body);
                if (verification.isPaid) {
                    const order = await finalizePaidOrder(orderId, verification.paidAmount);
                    status = order.paymentStatus === "paid" ? "processed" : "ignored";
                    if (status === "ignored") {
                        request.log?.warn?.({ orderId }, "QPay payment amount is below the order total; deferring fulfillment");
                    }
                } else {
                    // Not confirmed paid by QPay yet; the 1-minute reconciler
                    // will finalize once payment/check reports paid.
                    request.log?.warn?.({ orderId }, "QPay webhook payment not verified; deferring to reconciler");
                }
            }
            await completeWebhookFingerprint(fingerprint, {
                orderId: orderId || null,
                status: status === "ignored" ? "received" : "processed",
            });
            return QPayWebhookResponseSchema.parse({
                received: true,
                orderId: orderId || null,
                duplicate: false,
                status,
            });
        } catch (error) {
            await failWebhookFingerprint(fingerprint, {
                orderId: orderId || null,
                errorMessage: error instanceof Error ? error.message : String(error),
            });
            throw error;
        }
    });

    app.post("/v1/webhooks/boxfox", {
        schema: {
            tags: ["Webhooks"],
            body: z.record(z.any()),
            response: {
                200: BoxfoxWebhookResponseSchema,
            },
        },
    }, async (request) => {
        assertSharedSecret(request.headers, getBoxfoxWebhookSecret(), "Boxfox webhook");
        const body = request.body as Record<string, unknown>;
        const fingerprint = await reserveWebhookFingerprint("boxfox", body);
        const remoteId = asString(body.remoteId || body.remote_id) || extractOrderIdFromBoxfoxRow(body) || "";
        if (fingerprint.duplicate) {
            const snapshot = await db.collection(COLLECTIONS.opsState).doc(fingerprint.refId).get();
            const status = asString(snapshot.get("status"), "processed");
            if (status !== "processed" && status !== "ignored") {
                conflict("webhook_in_progress", "A matching webhook is already being processed");
            }
            return BoxfoxWebhookResponseSchema.parse({
                received: true,
                orderId: asString(snapshot.get("orderId")) || remoteId || null,
                duplicate: true,
                status: status === "ignored" ? "ignored" : "processed",
            });
        }

        try {
            if (remoteId) {
                const deliveryStatus = normalizeBoxfoxDeliveryStatus(body.status || body.statName || body.state);
                const ref = db.collection(COLLECTIONS.orders).doc(remoteId);
                const orderSnapshot = await ref.get();
                if (!orderSnapshot.exists) {
                    const status = "ignored";
                    await completeWebhookFingerprint(fingerprint, {
                        orderId: remoteId,
                        status,
                    });
                    request.log?.warn?.({ remoteId }, "Ignoring Boxfox webhook for unknown order");
                    return BoxfoxWebhookResponseSchema.parse({
                        received: true,
                        orderId: remoteId,
                        duplicate: false,
                        status,
                    });
                }
                const order = mapOrder(orderSnapshot.id, orderSnapshot.data() || {});
                if (!canApplyBoxfoxWebhookToOrder(order)) {
                    const status = "ignored";
                    await completeWebhookFingerprint(fingerprint, {
                        orderId: remoteId,
                        status,
                    });
                    request.log?.warn?.({ remoteId, orderStatus: order.status, paymentStatus: order.paymentStatus, deliveryOption: order.deliveryOption }, "Ignoring Boxfox webhook for ineligible order");
                    return BoxfoxWebhookResponseSchema.parse({
                        received: true,
                        orderId: remoteId,
                        duplicate: false,
                        status,
                    });
                }
                const handoff = buildOrderHandoffSnapshot(
                    order,
                    handoffStatusFromDeliveryStatus(deliveryStatus, "boxfox_webhook"),
                    (order.deliveryJob as Record<string, unknown> | null | undefined)?.handoff as Record<string, unknown> | null | undefined,
                );
                const jobPatch = {
                    status: deliveryStatus,
                    attempts: asNumber(body.attempts, 1),
                    lastError: body.lastError ? asString(body.lastError) : null,
                    nextRetryAt: null,
                    processingLeaseUntil: null,
                    handoff,
                };
                // Re-check the order and write both delivery-job copies in one
                // transaction, so a webhook racing an admin cancel can't
                // overwrite the cancelled job with courier progress.
                const jobRef = db.collection(COLLECTIONS.deliveryJobs).doc(remoteId);
                const applied = await db.runTransaction(async (transaction) => {
                    const [current, existingJob] = await Promise.all([transaction.get(ref), transaction.get(jobRef)]);
                    if (!current.exists || asString(current.get("status")) === "cancelled") {
                        return false;
                    }
                    // A status callback cannot replace a verified cancellation handle.
                    const stored = [existingJob.get("externalId"), current.get("deliveryJob")?.externalId]
                        .map(value => asString(value)).filter(Boolean);
                    if (wouldRegressBoxfoxProgress(existingJob, deliveryStatus, "provider")) return false;
                    const pinnedV3 = existingJob.get("boxfoxVersion") === 3 || existingJob.get("v3Submitted") === true;
                    const callbackId = asString(body.sid || body.externalId);
                    const legacySid = /^\d+$/.test(stored[0]) ? asString(body.sid) : "";
                    const handle = stored.find(id => id.startsWith("v3:")) || (pinnedV3 ? "" : legacySid) || stored[0] || callbackId;
                    const externalId = pinnedV3 && handle && !handle.startsWith("v3:") ? "v3:" + handle : handle;
                    const transition = await deliveryTransition(transaction, "boxfox_webhook", current, existingJob, deliveryStatus);
                    transaction.set(ref, {
                        ...transition?.patch,
                        deliveryJob: { provider: "boxfox", ...jobPatch, externalId, updatedAt: serverTimestamp() },
                        updatedAt: serverTimestamp(),
                    }, { merge: true });
                    transaction.set(jobRef, {
                        orderId: remoteId,
                        provider: "boxfox",
                        ...jobPatch,
                        externalId,
                        ...(pinnedV3 && !stored.length && externalId ? { callbackOnly: true } : {}),
                        ...(deliveryStatus === "failed_terminal" ? { courierReturned: true } : {}),
                        createdAt: existingJob.exists ? existingJob.get("createdAt") || serverTimestamp() : serverTimestamp(),
                        updatedAt: serverTimestamp(),
                    }, { merge: true });
                    return { externalId, transition };
                });
                if (!applied) {
                    const status = "ignored";
                    await completeWebhookFingerprint(fingerprint, {
                        orderId: remoteId,
                        status,
                    });
                    request.log?.warn?.({ remoteId }, "Ignoring stale Boxfox progress or a cancelled order");
                    return BoxfoxWebhookResponseSchema.parse({
                        received: true,
                        orderId: remoteId,
                        duplicate: false,
                        status,
                    });
                }
                await notifyDeliveryTransition(remoteId, applied.transition);
                await writeOrderEvent(remoteId, "delivery_status_webhook", {
                    status: deliveryStatus,
                    externalId: applied.externalId,
                });
            }

            const status = remoteId ? "processed" : "ignored";
            await completeWebhookFingerprint(fingerprint, {
                orderId: remoteId || null,
                status,
            });
            return BoxfoxWebhookResponseSchema.parse({
                received: true,
                orderId: remoteId || null,
                duplicate: false,
                status,
            });
        } catch (error) {
            await failWebhookFingerprint(fingerprint, {
                orderId: remoteId || null,
                errorMessage: error instanceof Error ? error.message : String(error),
            });
            throw error;
        }
    });

    app.setNotFoundHandler(async (_request, reply) => {
        reply.code(404).send({
            error: "Not found",
            code: "not_found",
        });
    });
}

// A provider outage can keep the oldest invoices open indefinitely. Advance
// through each queue across runs, then wrap to retry orders still outstanding.
async function nextQPayBatch(query: FirebaseFirestore.Query, queue: string, limit: number) {
    const cursor = db.collection(COLLECTIONS.opsState).doc(`qpay_cursor_${queue}`);
    const lastId = asString((await cursor.get()).get("orderId"));
    const last = lastId ? await db.collection(COLLECTIONS.orders).doc(lastId).get() : null;
    // A document cursor also breaks ties between identical creation times.
    const page = query.limit(limit + 1);
    let result = await (last?.exists ? page.startAfter(last) : page).get();
    if (last?.exists && result.empty) result = await page.get();
    const orders = result.docs.slice(0, limit);
    const nextId = result.size > limit ? orders.at(-1)?.id : null;
    if (nextId || lastId) await cursor.set({ orderId: nextId ?? null });
    return orders;
}

export async function reconcilePendingPayments(limit = 100) {
    // Expire local holds before a slow provider or a legacy invoice backlog
    // can exhaust the scheduled invocation's time budget.
    const pickupSnapshot = await db.collection(COLLECTIONS.orders)
        .where("paymentMethod", "==", "pickup")
        .where("paymentStatus", "==", "pending")
        .orderBy("createdAt", "asc")
        .limit(limit)
        .get();

    let finalized = 0;
    let expired = 0;
    const pickupHoldMs = 24 * 60 * 60 * 1000;
    for (const doc of pickupSnapshot.docs) {
        try {
            const order = mapOrder(doc.id, doc.data() || {});
            if (Date.now() - new Date(order.createdAt).getTime() >= pickupHoldMs) {
                await expireUnpaidOrder(order.id);
                expired += 1;
            }
        } catch (error) {
            logger.error("payments.reconciliation.order_failed", {
                orderId: doc.id,
                paymentMethod: "pickup",
                error: error instanceof Error ? error.message : String(error),
            });
        }
    }

    const active = db.collection(COLLECTIONS.orders)
        .where("paymentMethod", "==", "qpay")
        .where("paymentStatus", "in", ["pending", "awaiting_payment"])
        .orderBy("createdAt", "asc");
    // Failed invoices can still hold stock. Keep these and legacy expiries
    // out of the active payment batch and stop fetching them once closed.
    const unsettled = db.collection(COLLECTIONS.orders)
        .where("paymentMethod", "==", "qpay")
        .where("paymentStatus", "in", ["expired", "failed"])
        .where("status", "==", "pending");
    const [activeOrders, unsettledOrders] = await Promise.all([
        nextQPayBatch(active, "active", limit),
        nextQPayBatch(unsettled, "unsettled", limit),
    ]);
    for (const doc of [...activeOrders, ...unsettledOrders]) {
        try {
            const order = mapOrder(doc.id, doc.data() || {});
            const session = order.paymentSession;
            if (!session?.invoiceId) {
                if (order.paymentStatus === "expired" || isPaymentExpired(order.createdAt)) {
                    await expireUnpaidOrder(order.id);
                    expired += 1;
                }
                continue;
            }
            const closureReason = qpayClosureReason(doc.data() || {});
            if (closureReason) {
                const { outcome, order: closedOrder } = await finishQPayClosure(order.id, closureReason);
                if (outcome === "closed") expired += 1;
                if (closedOrder.paymentStatus === "paid") finalized += 1;
                continue;
            }
            const payment = await checkQPayInvoice(session.invoiceId);
            if (payment.isPaid) {
                const updatedOrder = await finalizePaidOrder(order.id, payment.paidAmount);
                if (updatedOrder.paymentStatus === "paid") {
                    finalized += 1;
                }
            }
        } catch (error) {
            logger.error("payments.reconciliation.order_failed", {
                orderId: doc.id,
                paymentMethod: "qpay",
                error: error instanceof Error ? error.message : String(error),
            });
        }
    }

    return { checked: activeOrders.length + unsettledOrders.length + pickupSnapshot.size, finalized, expired };
}

// Ends timed sales whose saleEndsAt has passed. Runs from the
// warmCatalogHome job; withLiveSale covers the minutes between runs.
// 1. A transaction per product clears salePrice and saleEndsAt (Firestore is
//    the source of truth). A stale saleEndsAt with no salePrice is cleared
//    too, so the query stops picking it up.
// 2. Then the product is read fresh and pushed to Algolia like an admin edit
//    (deleted products lose their record). If that push fails, the record
//    keeps its past saleEndsAt, which apps read as no sale; the next admin
//    edit or reindex fixes it.
// Ends timed sales whose saleEndsAt passed: Firestore first (the source of
// truth), then the fresh product goes to Algolia. A failed Algolia push leaves
// `searchSyncPending` set, so the next run (every 5 minutes) retries it. Each
// product is isolated, so one failure never stops the rest.
export async function endExpiredSales(now = new Date()) {
    const products = db.collection(COLLECTIONS.products);
    const [expired, pending] = await Promise.all([
        products.where("saleEndsAt", "<=", now.toISOString()).get(),
        products.where("searchSyncPending", "==", true).get(),
    ]);
    const refs = new Map([...expired.docs, ...pending.docs].map((doc) => [doc.id, doc.ref]));
    let ended = 0;
    for (const [productId, ref] of refs) {
        try {
            const didEnd = await db.runTransaction(async (transaction) => {
                const current = await transaction.get(ref);
                const endsAtMs = Date.parse(isoTimestamp(current.get("saleEndsAt"), ""));
                if (!current.exists || !Number.isFinite(endsAtMs) || endsAtMs > now.getTime()) {
                    return false;
                }
                transaction.set(ref, {
                    salePrice: null,
                    saleEndsAt: null,
                    searchSyncPending: true,
                    updatedAt: serverTimestamp(),
                }, { merge: true });
                return true;
            });
            if (didEnd) {
                ended += 1;
            }
        } catch (error) {
            logger.error("catalog.sale_end.failed", { productId, error });
            continue;
        }
        try {
            const fresh = await ref.get();
            if (!fresh.exists) {
                await deleteAlgoliaProduct(productId);
                continue;
            }
            await upsertAlgoliaProduct(mapProduct(fresh.id, fresh.data() || {}));
            if (fresh.get("searchSyncPending") === true) {
                await ref.set({ searchSyncPending: false }, { merge: true });
            }
        } catch (error) {
            logger.error("catalog.sale_end.algolia_failed", { productId, error });
        }
    }
    if (ended > 0) {
        await invalidateCatalogContent();
        logger.info("catalog.sale_end.ended", { ended });
    }
    return ended;
}

export async function refreshCatalogHomeSnapshot() {
    invalidateCatalogCache();
    await buildAndPersistCatalogHomePayload();
}

async function refreshSupplierProduct(id: string, listings?: Map<string, Promise<SupplierProduct>>) {
    const { product, previousStock } = await syncSupplierProduct(id, listings);
    if (product.status === "active") {
        await invalidateCatalogContent();
        if (previousStock) await triggerStockAlertsForRestock(product, restockedSizes(previousStock, product.stock));
        await upsertAlgoliaProduct(product);
    }
    return product;
}

export async function syncMarketCatalog(marketKey?: string) {
    const ids = marketKey ? await directSourceIds(marketKey) : await scheduledSourceIds();
    const listings = new Map<string, Promise<SupplierProduct>>();
    for (let i = 0; i < ids.length; i += 4) {
        await Promise.all(ids.slice(i, i + 4).map(async (id) => {
            try {
                await refreshSupplierProduct(id, listings);
            } catch (error) {
                logger.warn("markets.sync_failed", { id, code: error instanceof HttpError ? error.code : "unknown" });
            }
        }));
    }
}

export async function syncBoxfoxMetadataJob() {
    if (!currentBoxfoxConfig().enabled) {
        return { duuregCount: 0, horooCount: 0 };
    }
    const metadata = await fetchBoxfoxGeoMetadata();
    await boxfoxMetadataRef().set({
        ...metadata,
        updatedAt: serverTimestamp(),
    }, { merge: true });
    return {
        duuregCount: metadata.duuregList.length,
        horooCount: metadata.horooList.length,
    };
}

export async function syncBoxfoxDeliveryStatuses() {
    if (!currentBoxfoxConfig().enabled) {
        return { scanned: 0, updated: 0 };
    }
    const [jobs, external] = await Promise.all([
        db.collection(COLLECTIONS.deliveryJobs)
            .where("provider", "==", "boxfox")
            .where("status", "in", ["pending", "sent", "failed_retryable"])
            .get(),
        listBoxfoxOrders(),
    ]);

    const list = external.list || [];
    let updated = 0;
    for (const doc of jobs.docs) {
        const match = list.find((entry) => extractOrderIdFromBoxfoxRow(entry) === doc.id);
        if (!match || match.ambiguous) continue;
        const version = doc.get("boxfoxVersion") ?? (asString(doc.get("externalId")).startsWith("v3:") ? 3 : 1);
        if (version !== (currentBoxfoxConfig().useV3 ? 3 : 1)) continue;
        const status = normalizeBoxfoxDeliveryStatus(match.status || match.statName || match.state);
        const orderSnapshot = await db.collection(COLLECTIONS.orders).doc(doc.id).get();
        const order = orderSnapshot.exists
            ? mapOrder(orderSnapshot.id, orderSnapshot.data() || {})
            : null;
        const handoff = order
            ? buildOrderHandoffSnapshot(
                order,
                handoffStatusFromDeliveryStatus(status, "boxfox_reconciled"),
                (doc.get("handoff") as Record<string, unknown> | undefined)
                    || (order.deliveryJob as Record<string, unknown> | null | undefined)?.handoff as Record<string, unknown> | null | undefined,
            )
            : null;
        const applied = await commitBoxfoxWorkerResult(doc.id, {
            provider: "boxfox",
            status,
            externalId: asString(match.sid || match.id),
            attempts: asNumber(doc.get("attempts"), 1),
            lastError: doc.get("lastError") || null,
            nextRetryAt: null,
            processingLeaseUntil: null,
            handoff,
            updatedAt: serverTimestamp(),
        }, "provider");
        if (!applied) continue;
        await notifyDeliveryTransition(doc.id, applied.transition);
        await writeOrderEvent(doc.id, "delivery_status_reconciled", {
            status,
            externalId: asString(match.sid || match.id),
        });
        updated += 1;
    }

    return { scanned: jobs.size, updated };
}

export async function retryFailedBoxfoxDeliveries() {
    if (!currentBoxfoxConfig().enabled) {
        return { scanned: 0, retried: 0, recovered: 0 };
    }

    const now = new Date().toISOString();
    const version = currentBoxfoxConfig().useV3 ? 3 : 1;
    const queue = db.collection(COLLECTIONS.deliveryJobs).where("provider", "==", "boxfox");
    const [queued, retries] = await Promise.all([
        eligibleBoxfoxJobs(queue.where("status", "==", "queued"), version),
        eligibleBoxfoxJobs(queue.where("status", "==", "failed_retryable").where("nextRetryAt", "<=", now), version),
    ]);

    const seen = new Set<string>();
    const jobs = [...queued, ...retries].filter((doc) => {
        if (seen.has(doc.id)) {
            return false;
        }
        seen.add(doc.id);
        return true;
    });

    let recovered = 0;
    for (const doc of jobs) {
        const claimed = await claimBoxfoxDeliveryJob(doc.id, BOXFOX_JOB_PROCESSING_LEASE_MS);
        if (!claimed) {
            continue;
        }

        const orderSnapshot = await db.collection(COLLECTIONS.orders).doc(doc.id).get();
        if (!orderSnapshot.exists) {
            await doc.ref.set({
                status: "failed_terminal",
                lastError: "Order not found",
                nextRetryAt: null,
                processingLeaseUntil: null,
                updatedAt: serverTimestamp(),
            }, { merge: true });
            continue;
        }

        const order = mapOrder(orderSnapshot.id, orderSnapshot.data() || {});
        if (order.deliveryOption !== "delivery" || order.paymentStatus !== "paid" || order.status === "cancelled") {
            const externalId = asString(doc.get("externalId")) || null;
            const attempts = asNumber(doc.get("attempts"));
            const terminalStatus: "cancelled" | "failed_terminal" = order.status === "cancelled" ? "cancelled" : "failed_terminal";
            const handoff = buildOrderHandoffSnapshot(
                order,
                handoffStatusFromDeliveryStatus(terminalStatus),
                (doc.get("handoff") as Record<string, unknown> | undefined)
                    || (order.deliveryJob as Record<string, unknown> | null | undefined)?.handoff as Record<string, unknown> | null | undefined,
            );
            const deliveryJob = {
                provider: "boxfox",
                status: terminalStatus,
                externalId,
                attempts,
                lastError: order.status === "cancelled" ? null : "Order is not eligible for delivery sync",
                nextRetryAt: null,
                processingLeaseUntil: null,
                handoff,
                updatedAt: serverTimestamp(),
            };
            await commitBoxfoxWorkerResult(order.id, deliveryJob, "local");
            continue;
        }

        const attemptNumber = claimed.attempts + 1;
        try {
            if (await sendOrderToBoxfox(order.id, order, attemptNumber, claimed.submitted)) recovered += 1;
        } catch (error) {
            await failBoxfoxOrderSync(order, attemptNumber, error);
        }
    }

    return { scanned: jobs.length, retried: jobs.length, recovered };
}
