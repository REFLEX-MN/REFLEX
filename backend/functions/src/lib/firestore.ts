import {
    AppFeedbackSchema,
    AddressSchema,
    AuditLogRecordSchema,
    CampaignSchema,
    CategorySchema,
    DeliveryJobSchema,
    HomeSectionSettingsSchema,
    HomeSettingsSchema,
    MobileAppConfigSchema,
    NotificationPreferenceSchema,
    NotificationRecordSchema,
    OrderItemSchema,
    OrderSchema,
    PaymentSessionSchema,
    ProductReviewSchema,
    ProductSchema,
    UserProfileSchema,
} from "@reflex/contracts";
import type {
    Address,
    CampaignLinkType,
    DeliveryJob,
    HomeSettings,
    PaymentSession,
    Product,
} from "@reflex/contracts";
import { FieldValue } from "firebase-admin/firestore";
import { z } from "zod";
import { db } from "../firebase";
import { isoTimestamp, nowIso, asBoolean, asNumber, asString, formatAddress, newId } from "./utils";

function normalizeQrImage(raw: unknown) {
    const value = raw ? asString(raw) : "";
    if (!value) return null;
    if (value.startsWith("http://") || value.startsWith("https://") || value.startsWith("data:")) {
        return value;
    }
    return `data:image/png;base64,${value}`;
}

export const COLLECTIONS = {
    users: "users",
    products: "products",
    categories: "categories",
    campaigns: "campaigns",
    appSettings: "appSettings",
    orders: "orders",
    orderEvents: "orderEvents",
    payments: "payments",
    deliveryMetadata: "deliveryMetadata",
    deliveryJobs: "deliveryJobs",
    reviews: "reviews",
    feedback: "feedback",
    deviceInstallations: "deviceInstallations",
    notificationPreferences: "notificationPreferences",
    notifications: "notifications",
    auditLogs: "auditLogs",
    opsState: "opsState",
    adminAllowlist: "adminAllowlist",
    stockAlerts: "stockAlerts",
    coupons: "coupons",
    couponClaims: "couponClaims",
    manualSales: "manualSales",
} as const;

export function serverTimestamp(): FieldValue {
    return FieldValue.serverTimestamp();
}

export function mobileSettingsRef() {
    return db.collection(COLLECTIONS.appSettings).doc("mobile");
}

export function homeSettingsRef() {
    return db.collection(COLLECTIONS.appSettings).doc("home");
}

export function boxfoxMetadataRef() {
    return db.collection(COLLECTIONS.deliveryMetadata).doc("boxfox");
}

export function mapAddress(raw: Record<string, unknown>, id = asString(raw.id) || newId()): Address {
    const district = asString(raw.district);
    const khoroo = asString(raw.khoroo);
    const building = asString(raw.building);
    const apartment = asString(raw.apartment);
    return AddressSchema.parse({
        id,
        city: asString(raw.city) || "Улаанбаатар",
        district,
        districtId: raw.districtId == null ? null : asNumber(raw.districtId),
        khoroo,
        horooId: raw.horooId == null ? null : asNumber(raw.horooId),
        building,
        apartment,
        phone: raw.phone ? asString(raw.phone) : null,
        notes: raw.notes ? asString(raw.notes) : null,
        isDefault: asBoolean(raw.isDefault),
        formatted: formatAddress({ district, khoroo, building, apartment }),
    });
}

export function mapUserProfile(id: string, raw: Record<string, unknown>) {
    const phone = asString(raw.phone) || null;
    return UserProfileSchema.parse({
        id,
        phone,
        fullName: raw.fullName ? asString(raw.fullName) : null,
        email: raw.email ? asString(raw.email) : null,
        avatarUrl: raw.avatarUrl ? asString(raw.avatarUrl) : null,
        role: asString(raw.role, "customer"),
        addresses: Array.isArray(raw.addresses)
            ? raw.addresses.map((entry) => mapAddress((entry as Record<string, unknown>) || {}))
            : [],
        createdAt: isoTimestamp(raw.createdAt),
        updatedAt: isoTimestamp(raw.updatedAt),
    });
}

export function mapCategory(id: string, raw: Record<string, unknown>) {
    const createdAtFallback = raw.updatedAt == null
        ? "1970-01-01T00:00:00.000Z"
        : isoTimestamp(raw.updatedAt, "1970-01-01T00:00:00.000Z");

    return CategorySchema.parse({
        id,
        name: asString(raw.name),
        icon: raw.icon ? asString(raw.icon) : null,
        imageUrl: raw.imageUrl ? asString(raw.imageUrl) : (raw.imageURL ? asString(raw.imageURL) : null),
        sortOrder: asNumber(raw.sortOrder),
        createdAt: isoTimestamp(raw.createdAt, createdAtFallback),
        updatedAt: isoTimestamp(raw.updatedAt, createdAtFallback),
    });
}

// v2.3 preorder ("Урьдчилсан захиалга"): products sold during live streams
// where the goods arrive later. Absent/null = normal product.
export const ProductPreorderSchema = z.object({
    etaMinDays: z.number().int().positive(),
    etaMaxDays: z.number().int().positive(),
}).refine((value) => value.etaMaxDays >= value.etaMinDays, {
    message: "etaMaxDays must be greater than or equal to etaMinDays",
    path: ["etaMaxDays"],
});
export type ProductPreorder = z.infer<typeof ProductPreorderSchema>;

// Lenient read of a stored preorder field: coerces numbers, anything invalid
// reads as null instead of failing the whole product.
export function mapProductPreorder(raw: unknown): ProductPreorder | null {
    if (typeof raw !== "object" || raw == null) {
        return null;
    }
    const record = raw as Record<string, unknown>;
    const parsed = ProductPreorderSchema.safeParse({
        etaMinDays: asNumber(record.etaMinDays),
        etaMaxDays: asNumber(record.etaMaxDays),
    });
    return parsed.success ? parsed.data : null;
}

// Catalog product DTO: the shared ProductSchema plus the v2 review-aggregate
// fields. Kept here (not in @reflex/contracts) so the backend can ship the
// fields before the shared package does; old docs without them read as null/0.
export const CatalogProductSchema = ProductSchema.extend({
    ratingAvg: z.number().nullable().default(null),
    ratingCount: z.number().int().nonnegative().default(0),
    // Units sold in paid orders. Bumped by finalizePaidOrder.
    soldCount: z.number().int().nonnegative().default(0),
    // Always serialized (null when unset). Public reads null it once the
    // sale is over (see withLiveSale in routes.ts).
    saleEndsAt: z.string().datetime().nullable().default(null),
    // v2.2: pin videoUrl to `string | null` (contracts have it key-optional)
    // so it is always serialized and home snapshots persisted before the
    // field existed still parse.
    videoUrl: z.string().url().nullable().default(null),
    // v2.3: preorder ETA window; null and default null for pre-existing docs
    // and snapshots.
    preorder: ProductPreorderSchema.nullable().default(null),
});
export type CatalogProduct = z.infer<typeof CatalogProductSchema>;

export function mapProduct(id: string, raw: Record<string, unknown>) {
    const images = Array.isArray(raw.images)
        ? raw.images.map((entry, index) => {
            if (typeof entry === "string") {
                return { url: entry, thumbnailUrl: null, isVideo: false, sortOrder: index };
            }
            const image = entry as Record<string, unknown>;
            const color = image.color ? asString(image.color).trim() : "";
            return {
                url: asString(image.url),
                thumbnailUrl: image.thumbnailUrl ? asString(image.thumbnailUrl) : null,
                ...(color ? { color } : {}),
                isVideo: asBoolean(image.isVideo),
                sortOrder: asNumber(image.sortOrder, index),
            };
        })
        : [];

    const status = resolveProductStatus(raw);
    const createdAtFallback = raw.updatedAt == null
        ? "1970-01-01T00:00:00.000Z"
        : isoTimestamp(raw.updatedAt, "1970-01-01T00:00:00.000Z");

    const rawCategoryId = raw.categoryId ? asString(raw.categoryId) : null;
    const categoryId = rawCategoryId === "өсгийтэй-задгай-сандал"
        ? "өсгийтэй-ардаа-задгай-сандал"
        : rawCategoryId;

    return CatalogProductSchema.parse({
        id,
        name: asString(raw.name),
        description: asString(raw.description),
        price: asNumber(raw.price),
        salePrice: raw.salePrice == null ? null : asNumber(raw.salePrice),
        saleEndsAt: raw.saleEndsAt ? isoTimestamp(raw.saleEndsAt) : null,
        images,
        videoUrl: raw.videoUrl ? asString(raw.videoUrl) : (raw.videoURL ? asString(raw.videoURL) : null),
        colors: Array.isArray(raw.colors)
            ? raw.colors.map((entry) => asString(entry).trim()).filter(Boolean)
            : [],
        sizes: Array.isArray(raw.sizes) ? raw.sizes.map((entry) => asString(entry)).filter(Boolean) : [],
        stock: typeof raw.stock === "object" && raw.stock != null
            ? Object.entries(raw.stock as Record<string, unknown>).reduce<Record<string, number>>((acc, [key, value]) => {
                acc[key] = asNumber(value);
                return acc;
            }, {})
            : {},
        categoryId,
        featured: asBoolean(raw.featured, asBoolean(raw.isFeatured)),
        isNewArrival: asBoolean(raw.isNewArrival, asBoolean(raw.isNew)),
        status,
        externalUrl: raw.externalUrl ? asString(raw.externalUrl) : null,
        sortOrder: asNumber(raw.sortOrder),
        ratingAvg: raw.ratingAvg == null ? null : Math.round(asNumber(raw.ratingAvg) * 10) / 10,
        ratingCount: raw.ratingCount == null ? 0 : Math.max(0, Math.round(asNumber(raw.ratingCount))),
        soldCount: raw.soldCount == null ? 0 : Math.max(0, Math.round(asNumber(raw.soldCount))),
        preorder: mapProductPreorder(raw.preorder),
        createdAt: isoTimestamp(raw.createdAt, createdAtFallback),
        updatedAt: isoTimestamp(raw.updatedAt),
    });
}

export function resolveProductStatus(raw: Record<string, unknown>): Product["status"] {
    const status = raw.status
        ? asString(raw.status, "draft")
        : asBoolean(raw.active, asBoolean(raw.isActive, false)) ? "active" : "draft";

    return status === "active" || status === "archived"
        ? status
        : "draft";
}

function compareIsoTimestampsDesc(left: string, right: string) {
    return Date.parse(right) - Date.parse(left);
}

export function sortProductsForCatalog<T extends Product>(products: T[]) {
    return [...products].sort((left, right) => {
        if (left.sortOrder !== right.sortOrder) {
            return left.sortOrder - right.sortOrder;
        }

        const createdAtDifference = compareIsoTimestampsDesc(left.createdAt, right.createdAt);
        if (createdAtDifference != 0) {
            return createdAtDifference;
        }

        return left.id.localeCompare(right.id);
    });
}

export function sortProductsForAdminList<T extends Product>(products: T[]) {
    return [...products].sort((left, right) => {
        const createdAtDifference = compareIsoTimestampsDesc(left.createdAt, right.createdAt);
        if (createdAtDifference != 0) {
            return createdAtDifference;
        }

        return left.id.localeCompare(right.id);
    });
}

export function mapCampaign(id: string, raw: Record<string, unknown>) {
    const linkType = asString(raw.linkType, "none");
    const normalizedLinkType: CampaignLinkType = ["none", "product", "category", "collection", "url"].includes(linkType)
        ? linkType as CampaignLinkType
        : "none";

    return CampaignSchema.parse({
        id,
        title: asString(raw.title),
        subtitle: raw.subtitle ? asString(raw.subtitle) : null,
        imageUrl: asString(raw.imageUrl || raw.imageURL),
        videoUrl: raw.videoUrl ? asString(raw.videoUrl) : (raw.videoURL ? asString(raw.videoURL) : null),
        ctaText: raw.ctaText ? asString(raw.ctaText) : null,
        linkType: normalizedLinkType,
        linkId: raw.linkId ? asString(raw.linkId) : null,
        externalUrl: raw.externalUrl ? asString(raw.externalUrl) : null,
        isActive: asBoolean(raw.isActive, true),
        sortOrder: asNumber(raw.sortOrder),
        createdAt: isoTimestamp(raw.createdAt),
        updatedAt: isoTimestamp(raw.updatedAt),
    });
}

export function mapHomeSettings(raw: Record<string, unknown>): HomeSettings {
    const rawSections = Array.isArray(raw.homeSections) ? raw.homeSections : [];
    const homeSections = rawSections.flatMap((entry) => {
        const parsed = HomeSectionSettingsSchema.safeParse(entry);
        return parsed.success ? [parsed.data] : [];
    });

    return HomeSettingsSchema.parse({
        featuredHeader: asString(raw.featuredHeader, "Трэнд"),
        featuredProductIds: Array.isArray(raw.featuredProductIds)
            ? raw.featuredProductIds.map((entry) => asString(entry)).filter(Boolean)
            : [],
        featuredLinkMode: asString(raw.featuredLinkMode, "same_as_hero"),
        featuredHeroCampaignId: raw.featuredHeroCampaignId ? asString(raw.featuredHeroCampaignId) : null,
        featuredCustomCategoryId: raw.featuredCustomCategoryId ? asString(raw.featuredCustomCategoryId) : null,
        showFeaturedSection: asBoolean(raw.showFeaturedSection, true),
        showNewArrivalsSection: asBoolean(raw.showNewArrivalsSection, true),
        showSaleSection: asBoolean(raw.showSaleSection, true),
        showRecentlyViewedSection: asBoolean(raw.showRecentlyViewedSection, true),
        homeSections,
    });
}

export function mapMobileAppConfig(raw: Record<string, unknown>) {
    return MobileAppConfigSchema.parse({
        minimumAppVersion: asString(raw.minimumAppVersion, "1.0.0"),
        latestAppVersion: asString(raw.latestAppVersion, "1.0.0"),
        forceUpdate: asBoolean(raw.forceUpdate, false),
        algoliaAppId: asString(raw.algoliaAppId),
        algoliaSearchApiKey: asString(raw.algoliaSearchApiKey),
        createdAt: isoTimestamp(raw.createdAt),
        updatedAt: isoTimestamp(raw.updatedAt),
    });
}

export function mapPaymentSession(raw: Record<string, unknown>): PaymentSession {
    return PaymentSessionSchema.parse({
        provider: "qpay",
        status: asString(raw.status, "pending"),
        invoiceId: raw.invoiceId ? asString(raw.invoiceId) : null,
        qrText: raw.qrText ? asString(raw.qrText) : null,
        qrImage: normalizeQrImage(raw.qrImage),
        deepLinks: Array.isArray(raw.deepLinks) ? raw.deepLinks : [],
        paidAmount: raw.paidAmount == null ? null : asNumber(raw.paidAmount),
        expiresAt: raw.expiresAt ? isoTimestamp(raw.expiresAt) : null,
        updatedAt: isoTimestamp(raw.updatedAt),
    });
}

export function mapDeliveryJob(raw: Record<string, unknown>): DeliveryJob {
    const handoffRaw = raw.handoff && typeof raw.handoff === "object"
        ? raw.handoff as Record<string, unknown>
        : null;
    return DeliveryJobSchema.parse({
        provider: asString(raw.provider, "boxfox"),
        status: asString(raw.status, "pending"),
        externalId: raw.externalId ? asString(raw.externalId) : null,
        attempts: asNumber(raw.attempts),
        lastError: raw.lastError ? asString(raw.lastError) : null,
        nextRetryAt: raw.nextRetryAt ? isoTimestamp(raw.nextRetryAt) : null,
        handoff: handoffRaw
            ? {
                handoffCode: asString(handoffRaw.handoffCode),
                status: asString(handoffRaw.status, "ready_for_handoff"),
                packedBy: handoffRaw.packedBy ? asString(handoffRaw.packedBy) : null,
                packedAt: handoffRaw.packedAt ? isoTimestamp(handoffRaw.packedAt) : null,
                verifiedAt: handoffRaw.verifiedAt ? isoTimestamp(handoffRaw.verifiedAt) : null,
                lineItems: Array.isArray(handoffRaw.lineItems)
                    ? handoffRaw.lineItems
                        .filter((entry): entry is Record<string, unknown> => typeof entry === "object" && entry !== null)
                        .map((entry) => ({
                            lineCode: asString(entry.lineCode),
                            productId: asString(entry.productId),
                            productName: asString(entry.productName),
                            size: asString(entry.size),
                            quantity: asNumber(entry.quantity, 1),
                        }))
                    : [],
                updatedAt: isoTimestamp(handoffRaw.updatedAt),
            }
            : null,
        updatedAt: isoTimestamp(raw.updatedAt),
    });
}

// v2.3: order items snapshot whether the product was a preorder at purchase
// time (resolveCheckoutProducts writes it); the timeline's waiting stage and
// clients read this snapshot, not the live product doc. Kept local to the
// backend like the other DTO extensions.
export const OrderItemSnapshotSchema = OrderItemSchema.extend({
    preorder: z.boolean().default(false),
});
const OrderRecordSchema = OrderSchema.extend({
    items: z.array(OrderItemSnapshotSchema),
});
export type OrderRecord = z.infer<typeof OrderRecordSchema>;

function mapOrderItems(raw: Record<string, unknown>) {
    if (!Array.isArray(raw.items)) {
        return [];
    }

    return raw.items
        .filter((entry): entry is Record<string, unknown> => typeof entry === "object" && entry !== null)
        .map((entry) => ({
            productId: asString(entry.productId),
            productName: asString(entry.productName),
            productImageUrl: entry.productImageUrl
                ? asString(entry.productImageUrl)
                : (entry.imageUrl ? asString(entry.imageUrl) : (entry.imageURL ? asString(entry.imageURL) : null)),
            lineCode: entry.lineCode ? asString(entry.lineCode) : undefined,
            size: asString(entry.size, "M"),
            color: asString(entry.color).trim() || null,
            unitPrice: asNumber(entry.unitPrice, asNumber(entry.price)),
            quantity: asNumber(entry.quantity, 1),
            preorder: asBoolean(entry.preorder),
        }));
}

function legacyDeliveryAddressFromFlatFields(id: string, raw: Record<string, unknown>): Address | null {
    const district = asString(raw.district);
    const khoroo = asString(raw.khoroo);
    const building = asString(raw.building);
    const apartment = asString(raw.apartment);
    if (!district || !khoroo || !building || !apartment) {
        return null;
    }

    return mapAddress({
        id: `${id}-delivery`,
        city: raw.city,
        district,
        districtId: raw.districtId,
        khoroo,
        horooId: raw.horooId,
        building,
        apartment,
        phone: raw.phone,
        notes: raw.notes,
        isDefault: false,
        formatted: raw.deliveryAddress || raw.address || formatAddress({ district, khoroo, building, apartment }),
    }, `${id}-delivery`);
}

export function mapOrder(id: string, raw: Record<string, unknown>): OrderRecord {
    const deliveryAddress = raw.deliveryAddress && typeof raw.deliveryAddress === "object"
        ? mapAddress(raw.deliveryAddress as Record<string, unknown>, asString((raw.deliveryAddress as Record<string, unknown>).id) || `${id}-delivery`)
        : legacyDeliveryAddressFromFlatFields(id, raw);

    return OrderRecordSchema.parse({
        id,
        userId: asString(raw.userId),
        phone: asString(raw.phone),
        items: mapOrderItems(raw),
        deliveryOption: asString(raw.deliveryOption, "delivery"),
        deliveryAddress,
        notes: raw.notes ? asString(raw.notes) : null,
        subtotal: asNumber(raw.subtotal),
        deliveryFee: asNumber(raw.deliveryFee),
        discount: asNumber(raw.discount),
        appliedCoupons: Array.isArray(raw.appliedCoupons) ? raw.appliedCoupons : [],
        total: asNumber(raw.total),
        status: asString(raw.status, "pending"),
        paymentStatus: asString(raw.paymentStatus, "pending"),
        paymentMethod: asString(raw.paymentMethod, "qpay"),
        paymentSession: raw.paymentSession && typeof raw.paymentSession === "object"
            ? mapPaymentSession(raw.paymentSession as Record<string, unknown>)
            : null,
        refundRequest: raw.refundRequest && typeof raw.refundRequest === "object"
            ? raw.refundRequest as Record<string, unknown>
            : null,
        deliveryJob: raw.deliveryJob && typeof raw.deliveryJob === "object"
            ? mapDeliveryJob(raw.deliveryJob as Record<string, unknown>)
            : null,
        customerArchivedAt: raw.customerArchivedAt ? isoTimestamp(raw.customerArchivedAt) : null,
        createdAt: isoTimestamp(raw.createdAt),
        updatedAt: isoTimestamp(raw.updatedAt),
    });
}

export function mapReview(id: string, raw: Record<string, unknown>) {
    return ProductReviewSchema.parse({
        id,
        productId: asString(raw.productId),
        userId: asString(raw.userId),
        userName: asString(raw.userName),
        rating: asNumber(raw.rating),
        title: raw.title ? asString(raw.title) : null,
        comment: raw.comment ? asString(raw.comment) : null,
        status: asString(raw.status, "pending"),
        isVerifiedPurchase: asBoolean(raw.isVerifiedPurchase),
        createdAt: isoTimestamp(raw.createdAt),
        updatedAt: isoTimestamp(raw.updatedAt),
    });
}

export function mapAppFeedback(id: string, raw: Record<string, unknown>) {
    return AppFeedbackSchema.parse({
        id,
        userId: asString(raw.userId),
        type: asString(raw.type, "general"),
        message: asString(raw.message),
        npsRating: raw.npsRating == null ? null : asNumber(raw.npsRating),
        appVersion: raw.appVersion ? asString(raw.appVersion) : null,
        deviceInfo: raw.deviceInfo ? asString(raw.deviceInfo) : null,
        createdAt: isoTimestamp(raw.createdAt),
    });
}

export function mapNotificationPreferences(userId: string, raw: Record<string, unknown>) {
    return NotificationPreferenceSchema.parse({
        userId,
        orderUpdates: asBoolean(raw.orderUpdates, true),
        promotions: asBoolean(raw.promotions, true),
        newArrivals: asBoolean(raw.newArrivals, false),
        updatedAt: isoTimestamp(raw.updatedAt),
    });
}

export function mapNotificationRecord(id: string, raw: Record<string, unknown>) {
    return NotificationRecordSchema.parse({
        id,
        userId: asString(raw.userId),
        type: asString(raw.type, "system"),
        title: asString(raw.title),
        body: asString(raw.body),
        payload: (raw.payload as Record<string, string>) || {},
        isRead: asBoolean(raw.isRead),
        createdAt: isoTimestamp(raw.createdAt),
    });
}

export function mapAuditLogRecord(id: string, raw: Record<string, unknown>) {
    return AuditLogRecordSchema.parse({
        id,
        actorUid: asString(raw.actorUid),
        actorRole: asString(raw.actorRole, "admin"),
        action: asString(raw.action),
        targetType: asString(raw.targetType),
        targetId: asString(raw.targetId),
        payload: (raw.payload as Record<string, unknown>) || {},
        createdAt: isoTimestamp(raw.createdAt),
    });
}

export async function ensureDefaultHomeSettings() {
    const ref = homeSettingsRef();
    const snapshot = await ref.get();
    if (!snapshot.exists) {
        await ref.set({
            featuredHeader: "Трэнд",
            featuredProductIds: [],
            featuredLinkMode: "same_as_hero",
            featuredHeroCampaignId: null,
            featuredCustomCategoryId: null,
            showFeaturedSection: true,
            showNewArrivalsSection: true,
            showSaleSection: true,
            showRecentlyViewedSection: true,
            homeSections: [],
            createdAt: serverTimestamp(),
            updatedAt: serverTimestamp(),
        });
    }
}

export async function ensureDefaultMobileSettings() {
    const ref = mobileSettingsRef();
    const snapshot = await ref.get();
    if (!snapshot.exists) {
        // Leave Algolia fields unset so env/secret defaults can supply them.
        // Writing "" here used to permanently mask secrets via asString().
        await ref.set({
            minimumAppVersion: "1.0.0",
            latestAppVersion: "1.0.0",
            forceUpdate: false,
            createdAt: serverTimestamp(),
            updatedAt: serverTimestamp(),
        });
    }
}

export function defaultNotificationPreferences(userId: string) {
    return mapNotificationPreferences(userId, {
        userId,
        orderUpdates: true,
        promotions: true,
        newArrivals: false,
        updatedAt: nowIso(),
    });
}
