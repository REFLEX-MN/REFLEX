import { AdminCouponSchema } from "@reflex/contracts";
import type { AdminCoupon, AppliedCoupon, Coupon } from "@reflex/contracts";
import { db } from "../firebase";
import { HttpError } from "./errors";
import { COLLECTIONS, serverTimestamp } from "./firestore";
import { asBoolean, asNumber, asString, isoTimestamp } from "./utils";

// Coupons live in `coupons/{couponId}`. A customer claims one into
// `couponClaims/{couponId}_{userId}`:
//   usedCount        paid orders that used it (limit: perCustomerLimit)
//   reservedOrderId  the open (unpaid) order holding it, or null
//   usedOrderIds     paid orders that used it, so a re-run never counts twice
// Checkout reserves the claim, payment marks it used, and a cancelled or
// expired order releases it. One claim serves one open order at a time.

export type CouponClaim = {
    couponId: string;
    userId: string;
    usedCount: number;
    reservedOrderId: string | null;
    usedOrderIds: string[];
};

type DeliveryOption = "delivery" | "pickup";

export function couponRef(couponId: string) {
    return db.collection(COLLECTIONS.coupons).doc(couponId);
}

export function couponClaimRef(couponId: string, userId: string) {
    return db.collection(COLLECTIONS.couponClaims).doc(`${couponId}_${userId}`);
}

export function mapCoupon(id: string, raw: Record<string, unknown>): AdminCoupon {
    return AdminCouponSchema.parse({
        id,
        title: asString(raw.title),
        type: asString(raw.type),
        amount: asNumber(raw.amount),
        minSubtotal: asNumber(raw.minSubtotal),
        startsAt: isoTimestamp(raw.startsAt),
        endsAt: isoTimestamp(raw.endsAt),
        totalLimit: raw.totalLimit == null ? null : asNumber(raw.totalLimit),
        perCustomerLimit: asNumber(raw.perCustomerLimit, 1),
        active: asBoolean(raw.active),
        claimedCount: asNumber(raw.claimedCount),
        createdAt: isoTimestamp(raw.createdAt),
        updatedAt: isoTimestamp(raw.updatedAt),
    });
}

export function mapCouponClaim(raw: Record<string, unknown>): CouponClaim {
    return {
        couponId: asString(raw.couponId),
        userId: asString(raw.userId),
        usedCount: asNumber(raw.usedCount),
        reservedOrderId: asString(raw.reservedOrderId) || null,
        usedOrderIds: Array.isArray(raw.usedOrderIds) ? raw.usedOrderIds.map((entry) => asString(entry)) : [],
    };
}

/** Switched on and inside its time window. */
export function isCouponLive(coupon: AdminCoupon, now = Date.now()) {
    return coupon.active && Date.parse(coupon.startsAt) <= now && now < Date.parse(coupon.endsAt);
}

export function isCouponSoldOut(coupon: AdminCoupon) {
    return coupon.totalLimit != null && coupon.claimedCount >= coupon.totalLimit;
}

export function toPublicCoupon(coupon: AdminCoupon, claim: CouponClaim | null): Coupon {
    return {
        id: coupon.id,
        title: coupon.title,
        type: coupon.type,
        amount: coupon.amount,
        minSubtotal: coupon.minSubtotal,
        startsAt: coupon.startsAt,
        endsAt: coupon.endsAt,
        claimStatus: !claim ? "none" : claim.usedCount >= coupon.perCustomerLimit ? "used" : "claimed",
        soldOut: isCouponSoldOut(coupon),
    };
}

const COUPON_ERRORS = {
    coupon_not_found: [404, "Купон олдсонгүй."],
    coupon_not_active: [409, "Энэ купон одоо хүчингүй байна."],
    coupon_sold_out: [409, "Купон дууссан байна."],
    coupon_not_claimed: [409, "Энэ купоныг эхлээд авна уу."],
    coupon_used: [409, "Энэ купоныг ашигласан байна."],
    coupon_in_use: [409, "Энэ купон өөр захиалгад ашиглагдаж байна."],
    coupon_min_subtotal: [409, "Захиалгын дүн купоны доод хэмжээнд хүрэхгүй байна."],
    coupon_not_applicable: [400, "Үнэгүй хүргэлтийн купон зөвхөн хүргэлттэй захиалгад хэрэглэгдэнэ."],
    coupon_combo_invalid: [400, "Нэг төрлийн хоёр купон хамт хэрэглэх боломжгүй."],
    coupon_changed: [409, "Купоны нөхцөл өөрчлөгдлөө. Дахин оролдоно уу."],
} as const satisfies Record<string, readonly [number, string]>;

export type CouponProblem = keyof typeof COUPON_ERRORS;

export function couponError(problem: CouponProblem, couponId: string): HttpError {
    const [status, message] = COUPON_ERRORS[problem];
    return new HttpError(status, problem, message, { couponId });
}

export type CouponCheck = {
    subtotal: number;
    deliveryOption: DeliveryOption;
    // Orders whose hold on a claim does not count: the order being created,
    // and the earlier open QPay orders checkout is about to close.
    releasableOrderIds: ReadonlySet<string>;
    now?: number;
};

/** Why this customer cannot use this coupon on this cart, or null if they can. */
export function couponProblem(coupon: AdminCoupon | null, claim: CouponClaim | null, check: CouponCheck): CouponProblem | null {
    if (!coupon) return "coupon_not_found";
    if (!isCouponLive(coupon, check.now)) return "coupon_not_active";
    if (!claim) return "coupon_not_claimed";
    if (claim.usedCount >= coupon.perCustomerLimit) return "coupon_used";
    if (claim.reservedOrderId && !check.releasableOrderIds.has(claim.reservedOrderId)) return "coupon_in_use";
    if (coupon.type === "free_delivery" && check.deliveryOption !== "delivery") return "coupon_not_applicable";
    if (check.subtotal < coupon.minSubtotal) return "coupon_min_subtotal";
    return null;
}

/**
 * Applies coupons to cart totals. amount_off comes off the subtotal (never
 * below 0); free_delivery makes the delivery fee 0.
 */
export function priceWithCoupons(totals: { subtotal: number; deliveryFee: number }, coupons: AdminCoupon[]) {
    let discount = 0;
    let deliveryFee = totals.deliveryFee;
    const appliedCoupons: AppliedCoupon[] = coupons.map((coupon) => {
        if (coupon.type === "amount_off") {
            const amount = Math.min(coupon.amount, totals.subtotal - discount);
            discount += amount;
            return { couponId: coupon.id, type: coupon.type, title: coupon.title, amount };
        }
        const amount = deliveryFee;
        deliveryFee = 0;
        return { couponId: coupon.id, type: coupon.type, title: coupon.title, amount };
    });
    return {
        subtotal: totals.subtotal,
        deliveryFee,
        discount,
        total: totals.subtotal - discount + deliveryFee,
        appliedCoupons,
    };
}

function byEndsAtThenId(left: AdminCoupon, right: AdminCoupon) {
    return Date.parse(left.endsAt) - Date.parse(right.endsAt) || left.id.localeCompare(right.id);
}

/**
 * Best pair for a cart from coupons that already passed couponProblem: the
 * biggest amount_off and any free_delivery. Ties go to the one ending first.
 */
export function pickBestCoupons(usable: AdminCoupon[], subtotal: number) {
    const amountOff = usable
        .filter((coupon) => coupon.type === "amount_off")
        .sort((left, right) => Math.min(right.amount, subtotal) - Math.min(left.amount, subtotal) || byEndsAtThenId(left, right))[0];
    const freeDelivery = usable.filter((coupon) => coupon.type === "free_delivery").sort(byEndsAtThenId)[0];
    return [amountOff, freeDelivery].filter((coupon): coupon is AdminCoupon => coupon != null);
}

export async function listCustomerClaims(userId: string) {
    const snapshot = await db.collection(COLLECTIONS.couponClaims).where("userId", "==", userId).get();
    return snapshot.docs.map((doc) => mapCouponClaim(doc.data() || {}));
}

/** All of a customer's claims, each with its coupon (claims of deleted coupons are dropped). */
export async function listCustomerCoupons(userId: string) {
    const claims = await listCustomerClaims(userId);
    if (claims.length === 0) return [];
    const couponSnapshots = await db.getAll(...claims.map((claim) => couponRef(claim.couponId)));
    return claims.flatMap((claim, index) => {
        const snapshot = couponSnapshots[index];
        return snapshot?.exists ? [{ coupon: mapCoupon(snapshot.id, snapshot.data() || {}), claim }] : [];
    });
}

/**
 * Loads the coupons a checkout or quote asked for and checks each one.
 * Throws the first problem as an HttpError. No ids, no reads.
 */
export async function loadRequestedCoupons(userId: string, couponIds: string[] | undefined, check: CouponCheck) {
    if (!couponIds?.length) return [];
    if (new Set(couponIds).size !== couponIds.length) {
        throw couponError("coupon_combo_invalid", couponIds[0]);
    }
    const snapshots = await db.getAll(...couponIds.flatMap((couponId) => [couponRef(couponId), couponClaimRef(couponId, userId)]));
    const coupons = couponIds.map((couponId, index) => {
        const couponSnapshot = snapshots[index * 2];
        const claimSnapshot = snapshots[index * 2 + 1];
        const coupon = couponSnapshot?.exists ? mapCoupon(couponId, couponSnapshot.data() || {}) : null;
        const claim = claimSnapshot?.exists ? mapCouponClaim(claimSnapshot.data() || {}) : null;
        const problem = couponProblem(coupon, claim, check);
        if (problem || !coupon) {
            throw couponError(problem ?? "coupon_not_found", couponId);
        }
        return coupon;
    });
    if (new Set(coupons.map((coupon) => coupon.type)).size !== coupons.length) {
        throw couponError("coupon_combo_invalid", couponIds[0]);
    }
    return coupons;
}

/**
 * Inside the checkout transaction: re-checks each coupon and returns the
 * write that reserves its claim for `orderId`. Call it before any write in
 * the transaction (Firestore wants all reads first) and run the result after.
 * Checkout priced the order from `coupons`, read before the transaction; if
 * staff changed a coupon's type or amount since, this throws a retryable 409
 * coupon_changed instead of billing the old discount.
 */
export async function prepareCouponReservation(
    transaction: FirebaseFirestore.Transaction,
    userId: string,
    orderId: string,
    coupons: AdminCoupon[],
    check: Omit<CouponCheck, "releasableOrderIds">,
) {
    const entries = await Promise.all(coupons.map(async (requested) => {
        const claimRef = couponClaimRef(requested.id, userId);
        const [couponSnapshot, claimSnapshot] = await Promise.all([
            transaction.get(couponRef(requested.id)),
            transaction.get(claimRef),
        ]);
        const coupon = couponSnapshot.exists ? mapCoupon(requested.id, couponSnapshot.data() || {}) : null;
        const claim = claimSnapshot.exists ? mapCouponClaim(claimSnapshot.data() || {}) : null;
        const problem = couponProblem(coupon, claim, { ...check, releasableOrderIds: new Set([orderId]) });
        if (problem) {
            throw couponError(problem, requested.id);
        }
        if (coupon && (coupon.type !== requested.type || coupon.amount !== requested.amount)) {
            throw couponError("coupon_changed", requested.id);
        }
        return claimRef;
    }));
    return () => {
        for (const claimRef of entries) {
            transaction.set(claimRef, { reservedOrderId: orderId, updatedAt: serverTimestamp() }, { merge: true });
        }
    };
}

function appliedCouponIds(orderData: Record<string, unknown>) {
    return Array.isArray(orderData.appliedCoupons)
        ? orderData.appliedCoupons.map((entry) => asString((entry as Record<string, unknown> | null)?.couponId)).filter(Boolean)
        : [];
}

/**
 * Inside a transaction that pays, cancels or expires an order: reads the
 * claims the order holds and returns the two possible writes.
 * - markUsed: payment landed; count the use and drop the hold.
 * - release: the order closed unpaid; drop the hold so the coupon works again.
 * Call it before any write in the transaction. Orders without coupons read
 * nothing.
 */
export async function prepareOrderCouponSettlement(
    transaction: FirebaseFirestore.Transaction,
    orderId: string,
    orderData: Record<string, unknown>,
) {
    const userId = asString(orderData.userId);
    const couponIds = userId ? appliedCouponIds(orderData) : [];
    const claims = await Promise.all(couponIds.map(async (couponId) => {
        const ref = couponClaimRef(couponId, userId);
        const snapshot = await transaction.get(ref);
        return snapshot.exists ? { ref, claim: mapCouponClaim(snapshot.data() || {}) } : null;
    }));
    const held = claims.filter((entry): entry is NonNullable<typeof entry> => entry != null);
    return {
        markUsed() {
            for (const { ref, claim } of held) {
                if (claim.usedOrderIds.includes(orderId)) continue;
                transaction.set(ref, {
                    usedCount: claim.usedCount + 1,
                    usedOrderIds: [...claim.usedOrderIds, orderId],
                    // A late payment on an order that already let go keeps
                    // whatever newer order holds the claim now.
                    reservedOrderId: claim.reservedOrderId === orderId ? null : claim.reservedOrderId,
                    updatedAt: serverTimestamp(),
                }, { merge: true });
            }
        },
        release() {
            for (const { ref, claim } of held) {
                if (claim.reservedOrderId !== orderId) continue;
                transaction.set(ref, { reservedOrderId: null, updatedAt: serverTimestamp() }, { merge: true });
            }
        },
    };
}
