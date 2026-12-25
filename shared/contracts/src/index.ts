import { z } from "zod";
export { searchCatalog } from "./productSearch";

export const TimestampSchema = z.string().datetime();
export const NullableTimestampSchema = TimestampSchema.nullable();
export const IdSchema = z.string().min(1).max(128);
export const PhoneSchema = z.string().regex(/^(\+976)?\d{8}$/);
export const CurrencyAmountSchema = z.number().int().nonnegative();

export const RoleSchema = z.enum(["customer", "staff", "admin"]);
export const ProductStatusSchema = z.enum(["draft", "active", "archived"]);
export const OrderStatusSchema = z.enum([
    "pending",
    "confirmed",
    "processing",
    "shipped",
    "delivered",
    "cancelled",
]);
export const PaymentStatusSchema = z.enum([
    "pending",
    "awaiting_payment",
    "paid",
    "expired",
    "failed",
    "refunded",
]);
export const DeliveryOptionSchema = z.enum(["delivery", "pickup"]);
export const DeliveryProviderSchema = z.enum(["boxfox"]);
export const DeliveryStatusSchema = z.enum([
    "pending",
    "queued",
    "sent",
    "delivered",
    "failed_retryable",
    "failed_terminal",
    "cancelled",
]);
export const HandoffStatusSchema = z.enum([
    "ready_for_handoff",
    "handed_to_boxfox",
    "in_transit",
    "delivered",
    "issue",
]);
export const ReviewStatusSchema = z.enum(["pending", "approved", "rejected"]);
export const CampaignLinkTypeSchema = z.enum(["none", "product", "category", "collection", "url"]);
export const NotificationTypeSchema = z.enum(["order_update", "promotion", "new_arrival", "system"]);
export const NotificationAudienceSchema = z.enum(["single", "all"]);
export const AppFeedbackTypeSchema = z.enum(["bug", "nps", "feature_request", "general"]);

export const ProductImageSchema = z.object({
    url: z.string().url(),
    thumbnailUrl: z.string().url().nullable().optional(),
    color: z.string().min(1).nullable().optional(),
    isVideo: z.boolean().default(false),
    sortOrder: z.number().int().nonnegative().default(0),
});

export const AddressSchema = z.object({
    id: IdSchema,
    city: z.string().default("Улаанбаатар"),
    district: z.string().min(1),
    districtId: z.number().int().positive().nullable().optional(),
    khoroo: z.string().min(1),
    horooId: z.number().int().positive().nullable().optional(),
    building: z.string().min(1),
    apartment: z.string().min(1),
    phone: PhoneSchema.nullable().optional(),
    notes: z.string().nullable().optional(),
    isDefault: z.boolean().default(false),
    formatted: z.string().optional(),
});

export const CategorySchema = z.object({
    id: IdSchema,
    name: z.string().min(1),
    icon: z.string().nullable().optional(),
    imageUrl: z.string().url().nullable().optional(),
    sortOrder: z.number().int().default(0),
    createdAt: TimestampSchema,
    updatedAt: TimestampSchema,
});

export const ProductSchema = z.object({
    id: IdSchema,
    name: z.string().min(1),
    description: z.string().default(""),
    price: CurrencyAmountSchema,
    salePrice: CurrencyAmountSchema.nullable().optional(),
    // When set, the sale ends at this time. Apps show the flash-sale timer
    // only while it is in the future; after it the product is not on sale.
    saleEndsAt: NullableTimestampSchema.optional(),
    images: z.array(ProductImageSchema).default([]),
    videoUrl: z.string().url().nullable().optional(),
    colors: z.array(z.string().min(1)).default([]),
    sizes: z.array(z.string().min(1)).default([]),
    stock: z.record(z.string(), CurrencyAmountSchema).default({}),
    categoryId: IdSchema.nullable().optional(),
    featured: z.boolean().default(false),
    isNewArrival: z.boolean().default(false),
    status: ProductStatusSchema,
    externalUrl: z.string().url().nullable().optional(),
    sortOrder: z.number().int().default(0),
    createdAt: TimestampSchema,
    updatedAt: TimestampSchema,
});

export const CampaignSchema = z.object({
    id: IdSchema,
    title: z.string().min(1),
    subtitle: z.string().nullable().optional(),
    imageUrl: z.string().url(),
    videoUrl: z.string().url().nullable().optional(),
    ctaText: z.string().nullable().optional(),
    linkType: CampaignLinkTypeSchema,
    linkId: z.string().nullable().optional(),
    externalUrl: z.string().url().nullable().optional(),
    isActive: z.boolean().default(true),
    sortOrder: z.number().int().default(0),
    createdAt: TimestampSchema,
    updatedAt: TimestampSchema,
});

export const HomeSectionKindSchema = z.enum([
    "manual",
    "featured",
    "new_arrivals",
    "sale",
    "recently_viewed",
    "recommended",
    "category",
]);

export const HomeSectionLayoutSchema = z.enum(["horizontal", "showcase"]);
export const HomeSectionLinkModeSchema = z.enum(["none", "all", "category", "new_arrivals", "sale"]);

export const HomeSectionSettingsSchema = z.object({
    id: IdSchema,
    title: z.string().min(1).max(80),
    kind: HomeSectionKindSchema.default("manual"),
    productIds: z.array(IdSchema).default([]),
    categoryId: IdSchema.nullable().optional(),
    linkMode: HomeSectionLinkModeSchema.default("all"),
    linkCategoryId: IdSchema.nullable().optional(),
    layout: HomeSectionLayoutSchema.default("horizontal"),
    isVisible: z.boolean().default(true),
    sortOrder: z.number().int().default(0),
});

export const CatalogHomeSectionSchema = HomeSectionSettingsSchema.extend({
    products: z.array(ProductSchema).default([]),
});

export const HomeSettingsSchema = z.object({
    featuredHeader: z.string().default("Трэнд"),
    featuredProductIds: z.array(IdSchema).default([]),
    featuredLinkMode: z.enum(["same_as_hero", "custom_category", "custom_products"]).default("same_as_hero"),
    featuredHeroCampaignId: z.string().nullable().optional(),
    featuredCustomCategoryId: z.string().nullable().optional(),
    showFeaturedSection: z.boolean().default(true),
    showNewArrivalsSection: z.boolean().default(true),
    showSaleSection: z.boolean().default(true),
    showRecentlyViewedSection: z.boolean().default(true),
    homeSections: z.array(HomeSectionSettingsSchema).default([]),
});

export const UserProfileSchema = z.object({
    id: IdSchema,
    phone: PhoneSchema.nullable().optional(),
    fullName: z.string().nullable().optional(),
    email: z.string().email().nullable().optional(),
    avatarUrl: z.string().url().nullable().optional(),
    role: RoleSchema,
    addresses: z.array(AddressSchema).default([]),
    createdAt: TimestampSchema,
    updatedAt: TimestampSchema,
});

export const QPayDeepLinkSchema = z.object({
    name: z.string().min(1),
    description: z.string().nullable().optional(),
    logo: z.string().url().nullable().optional(),
    link: z.string().min(1),
});

export const PaymentSessionSchema = z.object({
    provider: z.literal("qpay"),
    status: PaymentStatusSchema,
    invoiceId: z.string().nullable().optional(),
    qrText: z.string().nullable().optional(),
    qrImage: z.string().url().nullable().optional(),
    deepLinks: z.array(QPayDeepLinkSchema).default([]),
    paidAmount: CurrencyAmountSchema.nullable().optional(),
    expiresAt: NullableTimestampSchema.optional(),
    updatedAt: TimestampSchema,
});

export const DeliveryJobSchema = z.object({
    provider: DeliveryProviderSchema,
    status: DeliveryStatusSchema,
    externalId: z.string().nullable().optional(),
    attempts: z.number().int().nonnegative().default(0),
    lastError: z.string().nullable().optional(),
    nextRetryAt: NullableTimestampSchema.optional(),
    handoff: z.object({
        handoffCode: z.string().min(1),
        status: HandoffStatusSchema,
        packedBy: z.string().nullable().optional(),
        packedAt: NullableTimestampSchema.optional(),
        verifiedAt: NullableTimestampSchema.optional(),
        lineItems: z.array(z.object({
            lineCode: z.string().min(1),
            productId: IdSchema,
            productName: z.string().min(1),
            size: z.string().min(1),
            quantity: z.number().int().positive(),
        })).default([]),
        updatedAt: TimestampSchema,
    }).nullable().optional(),
    updatedAt: TimestampSchema,
});

export const CouponTypeSchema = z.enum(["amount_off", "free_delivery"]);

// A coupon used on an order. amount is what it saved: the money off the
// subtotal, or the waived delivery fee.
export const AppliedCouponSchema = z.object({
    couponId: IdSchema,
    type: CouponTypeSchema,
    title: z.string().min(1),
    amount: CurrencyAmountSchema,
});

export const OrderItemSchema = z.object({
    productId: IdSchema,
    productName: z.string().min(1),
    productImageUrl: z.string().url().nullable().optional(),
    lineCode: z.string().min(1).optional(),
    size: z.string().min(1),
    color: z.string().trim().min(1).nullable().optional(),
    unitPrice: CurrencyAmountSchema,
    quantity: z.number().int().positive(),
});

export const OrderSchema = z.object({
    id: IdSchema,
    userId: IdSchema,
    phone: PhoneSchema,
    items: z.array(OrderItemSchema),
    deliveryOption: DeliveryOptionSchema,
    deliveryAddress: AddressSchema.nullable().optional(),
    notes: z.string().nullable().optional(),
    subtotal: CurrencyAmountSchema,
    deliveryFee: CurrencyAmountSchema,
    // Coupon money off the subtotal. total = subtotal - discount + deliveryFee.
    discount: CurrencyAmountSchema.default(0),
    appliedCoupons: z.array(AppliedCouponSchema).default([]),
    total: CurrencyAmountSchema,
    status: OrderStatusSchema,
    paymentStatus: PaymentStatusSchema,
    paymentMethod: z.string().default("qpay"),
    paymentSession: PaymentSessionSchema.nullable().optional(),
    refundRequest: z.lazy(() => RefundRequestSchema).nullable().optional(),
    deliveryJob: DeliveryJobSchema.nullable().optional(),
    customerArchivedAt: NullableTimestampSchema.optional(),
    createdAt: TimestampSchema,
    updatedAt: TimestampSchema,
});

export const ProductReviewSchema = z.object({
    id: IdSchema,
    productId: IdSchema,
    userId: IdSchema,
    userName: z.string().min(1),
    rating: z.number().int().min(1).max(5),
    title: z.string().nullable().optional(),
    comment: z.string().nullable().optional(),
    status: ReviewStatusSchema,
    isVerifiedPurchase: z.boolean().default(false),
    createdAt: TimestampSchema,
    updatedAt: TimestampSchema,
});

export const AppFeedbackSchema = z.object({
    id: IdSchema,
    userId: IdSchema,
    type: AppFeedbackTypeSchema,
    message: z.string().min(1),
    npsRating: z.number().int().min(0).max(10).nullable().optional(),
    appVersion: z.string().nullable().optional(),
    deviceInfo: z.string().nullable().optional(),
    createdAt: TimestampSchema,
});

export const NotificationPreferenceSchema = z.object({
    userId: IdSchema,
    orderUpdates: z.boolean().default(true),
    promotions: z.boolean().default(true),
    newArrivals: z.boolean().default(false),
    updatedAt: TimestampSchema,
});

export const NotificationRecordSchema = z.object({
    id: IdSchema,
    userId: IdSchema,
    type: NotificationTypeSchema,
    title: z.string().min(1),
    body: z.string().min(1),
    payload: z.record(z.string()).default({}),
    isRead: z.boolean().default(false),
    createdAt: TimestampSchema,
});

export const DeviceInstallationSchema = z.object({
    id: IdSchema,
    userId: IdSchema,
    tokenHash: z.string().min(1),
    platform: z.enum(["ios", "android"]),
    appId: z.string().min(1),
    isActive: z.boolean().default(true),
    updatedAt: TimestampSchema,
});

export const BootstrapResponseSchema = z.object({
    profile: UserProfileSchema,
    homeSettings: HomeSettingsSchema,
    notificationPreferences: NotificationPreferenceSchema,
    unreadNotificationCount: z.number().int().nonnegative(),
    appConfig: z.object({
        minimumAppVersion: z.string(),
        latestAppVersion: z.string(),
        forceUpdate: z.boolean(),
        algoliaAppId: z.string(),
        algoliaSearchApiKey: z.string(),
    }),
});

// canRecordSales: admins always; a worker only when an admin turned it on
// (users/{uid}.canRecordSales). Admin-only fields stay off UserProfileSchema,
// which the customer apps decode too.
export const AdminSessionResponseSchema = z.object({
    profile: UserProfileSchema,
    canRecordSales: z.boolean().default(false),
});

export const AdminUserProfileSchema = UserProfileSchema.extend({
    canRecordSales: z.boolean().default(false),
});

export const SalesAccessMutationSchema = z.object({
    canRecordSales: z.boolean(),
});

export const SearchConfigResponseSchema = z.object({
    appId: z.string(),
    searchApiKey: z.string(),
    indexName: z.string(),
});

export const CatalogHomeResponseSchema = z.object({
    campaigns: z.array(CampaignSchema),
    featuredProducts: z.array(ProductSchema),
    newArrivals: z.array(ProductSchema),
    saleProducts: z.array(ProductSchema),
    homeSections: z.array(CatalogHomeSectionSchema).default([]),
    categories: z.array(CategorySchema),
    homeSettings: HomeSettingsSchema,
});

export const UpsertProfileRequestSchema = z.object({
    fullName: z.string().trim().min(1).nullable().optional(),
    email: z.string().email().nullable().optional(),
    avatarUrl: z.string().url().nullable().optional(),
});

export const UpdateAddressesRequestSchema = z.object({
    addresses: z.array(AddressSchema).max(10),
});

export const CheckoutItemRequestSchema = z.object({
    productId: IdSchema,
    size: z.string().min(1),
    color: z.string().trim().min(1).nullable().optional(),
    quantity: z.number().int().positive().max(10),
});

export const QPayCheckoutRequestSchema = z.object({
    items: z.array(CheckoutItemRequestSchema).min(1).max(50),
    deliveryOption: DeliveryOptionSchema,
    deliveryAddress: AddressSchema.nullable().optional(),
    notes: z.string().nullable().optional(),
    // Claimed coupons to use: at most one amount_off and one free_delivery.
    // Leave it out (old apps) and checkout works exactly as before.
    couponIds: z.array(IdSchema).max(2).optional(),
});

// Cart price check before checkout. Without couponIds the server picks the
// best claimed coupons for this cart.
export const OrderQuoteRequestSchema = z.object({
    items: z.array(CheckoutItemRequestSchema).min(1).max(50),
    deliveryOption: DeliveryOptionSchema,
    couponIds: z.array(IdSchema).max(2).optional(),
});

export const PickupOrderRequestSchema = z.object({
    items: z.array(CheckoutItemRequestSchema).min(1).max(50),
    notes: z.string().nullable().optional(),
});

export const ReviewSubmissionSchema = z.object({
    productId: IdSchema,
    userName: z.string().min(1),
    rating: z.number().int().min(1).max(5),
    title: z.string().nullable().optional(),
    comment: z.string().nullable().optional(),
});

export const AppFeedbackSubmissionSchema = z.object({
    type: AppFeedbackTypeSchema,
    message: z.string().min(1),
    npsRating: z.number().int().min(0).max(10).nullable().optional(),
    appVersion: z.string().nullable().optional(),
    deviceInfo: z.string().nullable().optional(),
});

export const MobileAppConfigSchema = z.object({
    minimumAppVersion: z.string(),
    latestAppVersion: z.string(),
    forceUpdate: z.boolean(),
    algoliaAppId: z.string(),
    algoliaSearchApiKey: z.string(),
    createdAt: TimestampSchema,
    updatedAt: TimestampSchema,
});

export const MobileAppConfigMutationSchema = MobileAppConfigSchema.omit({
    createdAt: true,
    updatedAt: true,
});

export const AuditLogRecordSchema = z.object({
    id: IdSchema,
    actorUid: IdSchema,
    actorRole: RoleSchema,
    action: z.string().min(1),
    targetType: z.string().min(1),
    targetId: z.string().min(1),
    payload: z.record(z.unknown()).default({}),
    createdAt: TimestampSchema,
});

export const OrderStatusCountsSchema = z.object({
    pending: z.number().int().nonnegative(),
    confirmed: z.number().int().nonnegative(),
    processing: z.number().int().nonnegative(),
    shipped: z.number().int().nonnegative(),
    delivered: z.number().int().nonnegative(),
    cancelled: z.number().int().nonnegative(),
});

export const PaymentStatusCountsSchema = z.object({
    pending: z.number().int().nonnegative(),
    awaiting_payment: z.number().int().nonnegative(),
    paid: z.number().int().nonnegative(),
    expired: z.number().int().nonnegative(),
    failed: z.number().int().nonnegative(),
    refunded: z.number().int().nonnegative(),
});

export const DeliveryStatusCountsSchema = z.object({
    pending: z.number().int().nonnegative(),
    queued: z.number().int().nonnegative(),
    sent: z.number().int().nonnegative(),
    delivered: z.number().int().nonnegative(),
    failed_retryable: z.number().int().nonnegative(),
    failed_terminal: z.number().int().nonnegative(),
    cancelled: z.number().int().nonnegative(),
});

export const ReviewStatusCountsSchema = z.object({
    pending: z.number().int().nonnegative(),
    approved: z.number().int().nonnegative(),
    rejected: z.number().int().nonnegative(),
});

export const RevenueSummarySchema = z.object({
    gross: CurrencyAmountSchema,
    paid: CurrencyAmountSchema,
    refunded: CurrencyAmountSchema,
});

export const FeedbackSummarySchema = z.object({
    total: z.number().int().nonnegative(),
    bugs: z.number().int().nonnegative(),
    featureRequests: z.number().int().nonnegative(),
    general: z.number().int().nonnegative(),
    npsResponses: z.number().int().nonnegative(),
    npsScore: z.number().int(),
});

export const ProductSalesInsightSchema = z.object({
    productId: IdSchema,
    name: z.string().min(1),
    imageUrl: z.string().url().nullable().optional(),
    quantitySold: z.number().int().nonnegative(),
    revenue: CurrencyAmountSchema,
});

export const ProductStockInsightSchema = z.object({
    productId: IdSchema,
    name: z.string().min(1),
    imageUrl: z.string().url().nullable().optional(),
    totalStock: z.number().int().nonnegative(),
    outOfStockSizes: z.array(z.string()).default([]),
});

export const ProductRatingInsightSchema = z.object({
    productId: IdSchema,
    name: z.string().min(1),
    averageRating: z.number().min(0).max(5),
    reviewCount: z.number().int().positive(),
});

export const ProductNameRefSchema = z.object({
    productId: IdSchema,
    name: z.string().min(1),
});

export const ProductInsightsSchema = z.object({
    windowDays: z.number().int().positive(),
    paidOrders: z.number().int().nonnegative(),
    unitsSold: z.number().int().nonnegative(),
    revenue: CurrencyAmountSchema,
    topProducts: z.array(ProductSalesInsightSchema),
    outOfStock: z.array(ProductStockInsightSchema),
    lowStock: z.array(ProductStockInsightSchema),
    staleProductCount: z.number().int().nonnegative(),
    staleProducts: z.array(ProductNameRefSchema),
    bestRated: z.array(ProductRatingInsightSchema),
    worstRated: z.array(ProductRatingInsightSchema),
});

export const StoreTrendSchema = z.object({
    windowDays: z.number().int().positive(),
    currentRevenue: CurrencyAmountSchema,
    previousRevenue: CurrencyAmountSchema,
    currentOrders: z.number().int().nonnegative(),
    previousOrders: z.number().int().nonnegative(),
    currentAverageOrderValue: CurrencyAmountSchema,
    previousAverageOrderValue: CurrencyAmountSchema,
});

export const ExchangeRateInsightSchema = z.object({
    currency: z.string().min(1),
    midRate: z.number().positive(),
    buyRate: z.number().positive().nullable().optional(),
    sellRate: z.number().positive().nullable().optional(),
});

export const MacroIndicatorSchema = z.object({
    code: z.string().min(1),
    year: z.number().int(),
    value: z.number(),
    previousYear: z.number().int().nullable().optional(),
    previousValue: z.number().nullable().optional(),
});

export const MarketInsightsSchema = z.object({
    storeTrend: StoreTrendSchema,
    exchangeRates: z.array(ExchangeRateInsightSchema).default([]),
    ratesFetchedAt: TimestampSchema.nullable().optional(),
    ratesSource: z.string().nullable().optional(),
    macro: z.array(MacroIndicatorSchema).default([]),
    macroSource: z.string().nullable().optional(),
});

export const AdminDashboardSchema = z.object({
    activeProducts: z.number().int().nonnegative(),
    draftProducts: z.number().int().nonnegative(),
    archivedProducts: z.number().int().nonnegative(),
    ordersByStatus: OrderStatusCountsSchema,
    paymentsByStatus: PaymentStatusCountsSchema,
    deliveriesByStatus: DeliveryStatusCountsSchema,
    revenue: RevenueSummarySchema,
    reviews: ReviewStatusCountsSchema,
    feedback: FeedbackSummarySchema,
    productInsights: ProductInsightsSchema,
    marketInsights: MarketInsightsSchema,
});

export const AdminFeedbackListResponseSchema = z.object({
    items: z.array(AppFeedbackSchema),
    summary: FeedbackSummarySchema,
});

export const AdminNotificationRequestSchema = z.object({
    userId: IdSchema.optional(),
    audience: NotificationAudienceSchema.default("single"),
    type: NotificationTypeSchema.default("system"),
    title: z.string().min(1),
    body: z.string().min(1),
    payload: z.record(z.string()).default({}),
}).superRefine((value, context) => {
    if (value.audience === "single" && !value.userId) {
        context.addIssue({
            code: z.ZodIssueCode.custom,
            message: "userId is required when audience is single",
            path: ["userId"],
        });
    }
});

export const RefundRequestSchema = z.object({
    orderId: IdSchema,
    requestedBy: IdSchema,
    reason: z.string().min(1),
    notes: z.string().nullable().optional(),
    amount: CurrencyAmountSchema.nullable().optional(),
    externalReference: z.string().nullable().optional(),
    status: z.enum(["requested", "confirmed"]),
    createdAt: TimestampSchema,
    confirmedAt: NullableTimestampSchema.optional(),
});

export const RefundRequestMutationSchema = z.object({
    reason: z.string().min(1),
    notes: z.string().nullable().optional(),
    amount: CurrencyAmountSchema.nullable().optional().describe(
        "For a new refund, supply a positive whole amount no greater than the order total. For a reference update, omit the amount or match the existing refund amount, which may exceed the order total.",
    ),
    externalReference: z.string().trim().min(1).nullable().optional(),
});

export const DuplicateProductCandidateSchema = z.object({
    id: IdSchema,
    name: z.string().min(1),
    createdAt: TimestampSchema,
    primaryImageUrl: z.string().url().nullable().optional(),
});

export const DuplicateProductGroupSchema = z.object({
    key: z.string().min(1),
    products: z.array(DuplicateProductCandidateSchema).min(2),
});

export const DuplicateProductReportSchema = z.object({
    totalProducts: z.number().int().nonnegative(),
    duplicateGroups: z.array(DuplicateProductGroupSchema),
    generatedAt: TimestampSchema,
});

export const DeleteDuplicateProductsRequestSchema = z.object({
    productIds: z.array(IdSchema).min(1),
    deleteStorageObjects: z.boolean().default(false),
});

export const BoxfoxDistrictSchema = z.object({
    id: z.number().int().positive(),
    code: z.string().default(""),
    name: z.string().min(1),
});

export const BoxfoxHorooSchema = z.object({
    id: z.number().int().positive(),
    code: z.string().default(""),
    name: z.string().min(1),
    duuregId: z.number().int().positive(),
});

export const BoxfoxGeoMetadataSchema = z.object({
    duuregList: z.array(BoxfoxDistrictSchema).default([]),
    horooList: z.array(BoxfoxHorooSchema).default([]),
});

export const CouponClaimStatusSchema = z.enum(["none", "claimed", "used"]);

// Admin write shape for a coupon.
// - amount_off: `amount` MNT comes off the subtotal. It must be below
//   minSubtotal so an order total never reaches 0.
// - free_delivery: delivery fee becomes 0; `amount` must be 0.
// totalLimit caps how many customers can claim it (null = no cap).
// perCustomerLimit is how many paid orders one customer can use it on.
export const CouponMutationSchema = z.object({
    title: z.string().trim().min(1).max(60),
    type: CouponTypeSchema,
    amount: CurrencyAmountSchema.default(0),
    minSubtotal: CurrencyAmountSchema.default(0),
    startsAt: TimestampSchema,
    endsAt: TimestampSchema,
    totalLimit: z.number().int().positive().nullable().default(null),
    perCustomerLimit: z.number().int().positive().default(1),
    active: z.boolean().default(true),
}).superRefine((value, context) => {
    if (Date.parse(value.endsAt) <= Date.parse(value.startsAt)) {
        context.addIssue({ code: z.ZodIssueCode.custom, message: "endsAt must be after startsAt", path: ["endsAt"] });
    }
    if (value.type === "amount_off" && (value.amount <= 0 || value.amount >= value.minSubtotal)) {
        context.addIssue({ code: z.ZodIssueCode.custom, message: "amount must be above 0 and below minSubtotal", path: ["amount"] });
    }
    if (value.type === "free_delivery" && value.amount !== 0) {
        context.addIssue({ code: z.ZodIssueCode.custom, message: "free_delivery coupons have amount 0", path: ["amount"] });
    }
});

// Admin read shape: the mutation fields plus how many customers claimed it.
export const AdminCouponSchema = z.object({
    id: IdSchema,
    title: z.string().min(1),
    type: CouponTypeSchema,
    amount: CurrencyAmountSchema,
    minSubtotal: CurrencyAmountSchema,
    startsAt: TimestampSchema,
    endsAt: TimestampSchema,
    totalLimit: z.number().int().positive().nullable(),
    perCustomerLimit: z.number().int().positive(),
    active: z.boolean(),
    claimedCount: z.number().int().nonnegative(),
    createdAt: TimestampSchema,
    updatedAt: TimestampSchema,
});

// Customer coupon card. claimStatus is "none" for signed-out viewers.
// soldOut: totalLimit reached, so it can no longer be claimed.
export const CouponSchema = z.object({
    id: IdSchema,
    title: z.string().min(1),
    type: CouponTypeSchema,
    amount: CurrencyAmountSchema,
    minSubtotal: CurrencyAmountSchema,
    startsAt: TimestampSchema,
    endsAt: TimestampSchema,
    claimStatus: CouponClaimStatusSchema,
    soldOut: z.boolean(),
});

export const OrderQuoteResponseSchema = z.object({
    subtotal: CurrencyAmountSchema,
    deliveryFee: CurrencyAmountSchema,
    discount: CurrencyAmountSchema,
    total: CurrencyAmountSchema,
    appliedCoupons: z.array(AppliedCouponSchema),
});

export const SeedAdminBindingSchema = z.object({
    uid: IdSchema,
    role: RoleSchema.default("admin"),
});

export const NotificationPreferenceUpdateSchema = z.object({
    orderUpdates: z.boolean(),
    promotions: z.boolean(),
    newArrivals: z.boolean(),
});

export const DeviceInstallationRequestSchema = z.object({
    token: z.string().min(1),
    platform: z.enum(["ios", "android"]),
    appId: z.string().min(1),
});

export const ProductMutationSchema = z.object({
    id: IdSchema.optional(),
    name: z.string().min(1),
    description: z.string().default(""),
    price: CurrencyAmountSchema,
    salePrice: CurrencyAmountSchema.nullable().optional(),
    // When set, the sale ends at this time. Apps show the flash-sale timer
    // only while it is in the future; after it the product is not on sale.
    saleEndsAt: NullableTimestampSchema.optional(),
    images: z.array(ProductImageSchema).default([]),
    videoUrl: z.string().url().nullable().optional(),
    colors: z.array(z.string().min(1)).default([]),
    sizes: z.array(z.string().min(1)).default([]),
    stock: z.record(z.string(), CurrencyAmountSchema).default({}),
    categoryId: IdSchema.nullable().optional(),
    featured: z.boolean().default(false),
    isNewArrival: z.boolean().default(false),
    status: ProductStatusSchema.default("active"),
    externalUrl: z.string().url().nullable().optional(),
    sortOrder: z.number().int().default(0),
});

export const CategoryMutationSchema = z.object({
    id: IdSchema.optional(),
    name: z.string().min(1),
    icon: z.string().nullable().optional(),
    imageUrl: z.string().url().nullable().optional(),
    sortOrder: z.number().int().default(0),
});

export const CampaignMutationSchema = z.object({
    id: IdSchema.optional(),
    title: z.string().min(1),
    subtitle: z.string().nullable().optional(),
    imageUrl: z.string().url(),
    videoUrl: z.string().url().nullable().optional(),
    ctaText: z.string().nullable().optional(),
    linkType: CampaignLinkTypeSchema,
    linkId: z.string().nullable().optional(),
    externalUrl: z.string().url().nullable().optional(),
    isActive: z.boolean().default(true),
    sortOrder: z.number().int().default(0),
});

export const HomeSettingsMutationSchema = HomeSettingsSchema;

export const OrderStatusMutationSchema = z.object({
    status: OrderStatusSchema,
    paymentStatus: PaymentStatusSchema.optional(),
});

// Manual sales: sales made outside the app (the shop, Instagram, other
// sites) that staff record by hand in the admin app. Saving one takes the
// items out of stock like a paid app order; voiding it puts them back.
export const ManualSaleChannelSchema = z.enum(["store", "instagram", "facebook", "shoppy", "other"]);
export const ManualSalePaymentSchema = z.enum(["cash", "card", "transfer", "qpay"]);

export const ManualSaleItemInputSchema = z.object({
    productId: z.string().trim().min(1).max(128),
    size: z.string().trim().min(1).max(20),
    color: z.string().trim().min(1).nullable().optional(),
    quantity: z.number().int().positive().max(99),
    // What the customer paid per item; staff may lower it for a discount.
    unitPrice: CurrencyAmountSchema,
});

// channelName names the site when channel is "other" (e.g. "Zary.mn").
export const ManualSaleMutationSchema = z.object({
    items: z.array(ManualSaleItemInputSchema).min(1).max(30),
    channel: ManualSaleChannelSchema,
    channelName: z.string().trim().min(1).max(40).nullable().optional(),
    paymentMethod: ManualSalePaymentSchema,
    note: z.string().trim().max(300).nullable().optional(),
});

export const ManualSaleItemSchema = ManualSaleItemInputSchema.extend({
    productName: z.string().min(1),
    productImageUrl: z.string().url().nullable().optional(),
});

export const ManualSaleSchema = z.object({
    id: IdSchema,
    items: z.array(ManualSaleItemSchema).min(1),
    channel: ManualSaleChannelSchema,
    channelName: z.string().nullable().optional(),
    paymentMethod: ManualSalePaymentSchema,
    note: z.string().nullable().optional(),
    total: CurrencyAmountSchema,
    soldByUid: IdSchema,
    soldByName: z.string().nullable().optional(),
    voidedAt: NullableTimestampSchema.optional(),
    voidedByUid: IdSchema.nullable().optional(),
    createdAt: TimestampSchema,
    updatedAt: TimestampSchema,
});

export const ManualSaleListQuerySchema = z.object({
    limit: z.coerce.number().int().min(1).max(500).default(200),
});

export const SalesSheetSyncResultSchema = z.object({
    spreadsheetId: z.string().min(1),
    saleRows: z.number().int().nonnegative(),
    stockRows: z.number().int().nonnegative(),
});

export const UserRoleMutationSchema = z.object({
    role: RoleSchema,
});

export const ReviewModerationSchema = z.object({
    status: ReviewStatusSchema,
});

export const SignedUploadRequestSchema = z.object({
    contentType: z.string().min(1),
    fileName: z.string().min(1),
    folder: z.enum(["products", "campaigns", "avatars"]),
});

export const SignedUploadResponseSchema = z.object({
    objectPath: z.string().min(1),
    uploadUrl: z.string().url(),
    publicUrl: z.string().url(),
    thumbnailUrl: z.string().url().nullable().optional(),
    expiresAt: TimestampSchema,
});

export const AllowlistRoleSchema = z.enum(["staff", "admin"]);

export const AdminAllowlistEntrySchema = z.object({
    phone: PhoneSchema,
    role: AllowlistRoleSchema,
    addedByUid: z.string().min(1).nullable(),
    addedByPhone: z.string().nullable(),
    addedAt: TimestampSchema,
    updatedAt: TimestampSchema,
});

export const AdminAllowlistMutationSchema = z.object({
    phone: PhoneSchema,
    role: AllowlistRoleSchema,
});

export const AdminAllowlistListResponseSchema = z.array(AdminAllowlistEntrySchema);

export const SeedManifestSchema = z.object({
    categories: z.array(CategoryMutationSchema.extend({ id: IdSchema })).default([]),
    products: z.array(ProductMutationSchema.extend({ id: IdSchema })).default([]),
    campaigns: z.array(CampaignMutationSchema.extend({ id: IdSchema })).default([]),
    homeSettings: HomeSettingsMutationSchema.optional(),
    mobileAppConfig: MobileAppConfigMutationSchema.optional(),
    deliveryMetadata: z.object({
        boxfox: BoxfoxGeoMetadataSchema.optional(),
    }).optional(),
    bootstrapAdmins: z.array(SeedAdminBindingSchema).default([]),
});

export const SeedJobResultSchema = z.object({
    categoriesUpserted: z.number().int().nonnegative(),
    productsUpserted: z.number().int().nonnegative(),
    campaignsUpserted: z.number().int().nonnegative(),
    deliveryMetadataSynced: z.number().int().nonnegative(),
    bootstrapAdminsUpdated: z.number().int().nonnegative(),
    reindexedProducts: z.number().int().nonnegative(),
    startedAt: TimestampSchema,
    completedAt: TimestampSchema,
});

export type Address = z.infer<typeof AddressSchema>;
export type AdminCoupon = z.infer<typeof AdminCouponSchema>;
export type AppliedCoupon = z.infer<typeof AppliedCouponSchema>;
export type Coupon = z.infer<typeof CouponSchema>;
export type CouponMutation = z.infer<typeof CouponMutationSchema>;
export type CouponType = z.infer<typeof CouponTypeSchema>;
export type OrderQuoteResponse = z.infer<typeof OrderQuoteResponseSchema>;
export type AppFeedback = z.infer<typeof AppFeedbackSchema>;
export type AppFeedbackType = z.infer<typeof AppFeedbackTypeSchema>;
export type AuditLogRecord = z.infer<typeof AuditLogRecordSchema>;
export type AdminDashboard = z.infer<typeof AdminDashboardSchema>;
export type AdminFeedbackListResponse = z.infer<typeof AdminFeedbackListResponseSchema>;
export type AdminNotificationRequest = z.infer<typeof AdminNotificationRequestSchema>;
export type BoxfoxGeoMetadata = z.infer<typeof BoxfoxGeoMetadataSchema>;
export type Campaign = z.infer<typeof CampaignSchema>;
export type CampaignLinkType = z.infer<typeof CampaignLinkTypeSchema>;
export type Category = z.infer<typeof CategorySchema>;
export type DeliveryStatus = z.infer<typeof DeliveryStatusSchema>;
export type DeliveryJob = z.infer<typeof DeliveryJobSchema>;
export type DuplicateProductReport = z.infer<typeof DuplicateProductReportSchema>;
export type DeviceInstallation = z.infer<typeof DeviceInstallationSchema>;
export type FeedbackSummary = z.infer<typeof FeedbackSummarySchema>;
export type HomeSectionSettings = z.infer<typeof HomeSectionSettingsSchema>;
export type HomeSettings = z.infer<typeof HomeSettingsSchema>;
export type MobileAppConfig = z.infer<typeof MobileAppConfigSchema>;
export type NotificationPreference = z.infer<typeof NotificationPreferenceSchema>;
export type NotificationRecord = z.infer<typeof NotificationRecordSchema>;
export type Order = z.infer<typeof OrderSchema>;
export type OrderItem = z.infer<typeof OrderItemSchema>;
export type OrderStatus = z.infer<typeof OrderStatusSchema>;
export type PaymentSession = z.infer<typeof PaymentSessionSchema>;
export type MarketInsights = z.infer<typeof MarketInsightsSchema>;
export type Product = z.infer<typeof ProductSchema>;
export type ProductInsights = z.infer<typeof ProductInsightsSchema>;
export type ProductReview = z.infer<typeof ProductReviewSchema>;
export type RefundRequest = z.infer<typeof RefundRequestSchema>;
export type Role = z.infer<typeof RoleSchema>;
export type AllowlistRole = z.infer<typeof AllowlistRoleSchema>;
export type AdminAllowlistEntry = z.infer<typeof AdminAllowlistEntrySchema>;
export type AdminAllowlistMutation = z.infer<typeof AdminAllowlistMutationSchema>;
export type SeedJobResult = z.infer<typeof SeedJobResultSchema>;
export type UserProfile = z.infer<typeof UserProfileSchema>;
export type AdminUserProfile = z.infer<typeof AdminUserProfileSchema>;
export type ManualSale = z.infer<typeof ManualSaleSchema>;
export type ManualSaleMutation = z.infer<typeof ManualSaleMutationSchema>;
export type SalesSheetSyncResult = z.infer<typeof SalesSheetSyncResultSchema>;
