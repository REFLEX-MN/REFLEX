package mn.reflex.core.domain.model

/** Mirrors `CouponTypeSchema` in shared/contracts. */
enum class CouponType(val rawValue: String) {
    /** `amount` MNT off the subtotal. */
    AMOUNT_OFF("amount_off"),
    /** Delivery fee becomes 0; `amount` is 0. */
    FREE_DELIVERY("free_delivery");

    companion object {
        fun fromRaw(value: String?): CouponType? = entries.firstOrNull { it.rawValue == value }
    }
}

/** Where the signed-in customer stands with a coupon. Always NONE when signed out. */
enum class CouponClaimStatus(val rawValue: String) {
    NONE("none"),
    CLAIMED("claimed"),
    USED("used");

    companion object {
        fun fromRaw(value: String?): CouponClaimStatus = entries.firstOrNull { it.rawValue == value } ?: NONE
    }
}

/** Customer coupon card from `GET /v1/coupons` and the claim route. */
data class Coupon(
    val id: String,
    val title: String,
    val type: CouponType,
    val amount: Long = 0,
    val minSubtotal: Long = 0,
    val startsAtMillis: Long? = null,
    val endsAtMillis: Long? = null,
    val claimStatus: CouponClaimStatus = CouponClaimStatus.NONE,
    val soldOut: Boolean = false
) {
    /** Big line on the card: "-5,000₮" or "Үнэгүй". */
    val headline: String
        get() = when (type) {
            CouponType.AMOUNT_OFF -> "-${amount.formatAsMoney()}"
            CouponType.FREE_DELIVERY -> "Үнэгүй"
        }

    /** Small line on the card: "50,000₮-с дээш" or "хүргэлт". */
    val condition: String
        get() {
            val minimum = minSubtotal.takeIf { it > 0 }?.let { "${it.formatAsMoney()}-с дээш" }
            return when (type) {
                CouponType.AMOUNT_OFF -> minimum ?: "Бүх захиалгад"
                CouponType.FREE_DELIVERY -> minimum?.let { "хүргэлт · $it" } ?: "хүргэлт"
            }
        }

    /** Inside its time window and not spent by this customer. */
    fun isLive(nowMillis: Long = System.currentTimeMillis()): Boolean {
        if (claimStatus == CouponClaimStatus.USED) return false
        if (startsAtMillis != null && startsAtMillis > nowMillis) return false
        if (endsAtMillis != null && endsAtMillis <= nowMillis) return false
        return true
    }

    /** A signed-in tap on "Авах" can still claim it. */
    val canClaim: Boolean
        get() = claimStatus == CouponClaimStatus.NONE && !soldOut

    /** Text on the claim bar: "Авах", "Авсан ✓", "Ашигласан" or "Дууссан". */
    val claimLabel: String
        get() = when {
            claimStatus == CouponClaimStatus.CLAIMED -> "Авсан ✓"
            claimStatus == CouponClaimStatus.USED -> "Ашигласан"
            soldOut -> "Дууссан"
            else -> "Авах"
        }

    /** Text after the amount on the product coupon line. */
    val productLineText: String
        get() = when (type) {
            CouponType.AMOUNT_OFF -> "купон · $condition"
            CouponType.FREE_DELIVERY -> minSubtotal.takeIf { it > 0 }?.let { "хүргэлт · ${it.formatAsMoney()}-с дээш" }
                ?: "хүргэлтийн купон"
        }

    /** Worth showing: already claimed, or still claimable. */
    fun isOffered(nowMillis: Long = System.currentTimeMillis()): Boolean =
        isLive(nowMillis) && (claimStatus == CouponClaimStatus.CLAIMED || canClaim)
}

/**
 * Coupons worth showing right now (claimed or still claimable): money off from
 * smallest to largest, then free delivery, like the mock.
 */
fun List<Coupon>.offered(nowMillis: Long = System.currentTimeMillis()): List<Coupon> =
    filter { it.isOffered(nowMillis) }
        .sortedWith(compareBy<Coupon> { it.type == CouponType.FREE_DELIVERY }.thenBy { it.amount })

/**
 * Best coupon to show next to a price: the biggest amount off that the price
 * reaches, else a free-delivery coupon it reaches.
 */
fun List<Coupon>.bestOffer(price: Long, nowMillis: Long = System.currentTimeMillis()): Coupon? {
    val fitting = filter { it.isOffered(nowMillis) && it.minSubtotal <= price }
    return fitting.filter { it.type == CouponType.AMOUNT_OFF }.maxByOrNull { it.amount }
        ?: fitting.firstOrNull { it.type == CouponType.FREE_DELIVERY }
}

/** Promo strip note: the best amount off, else free delivery, else null. */
fun List<Coupon>.promoNote(nowMillis: Long = System.currentTimeMillis()): String? {
    val offered = offered(nowMillis)
    offered.filter { it.type == CouponType.AMOUNT_OFF }.maxByOrNull { it.amount }?.let { return "Купон ${it.headline}" }
    return if (offered.any { it.type == CouponType.FREE_DELIVERY }) "Үнэгүй хүргэлтийн купон" else null
}

/** A coupon used on a quote or order. [amount] is the money it saved. */
data class AppliedCoupon(
    val couponId: String,
    val type: CouponType,
    val title: String,
    val amount: Long
)

/** `POST /v1/orders/quote` reply. total = subtotal - discount + deliveryFee. */
data class OrderQuote(
    val subtotal: Long,
    val deliveryFee: Long,
    val discount: Long = 0,
    val total: Long,
    val appliedCoupons: List<AppliedCoupon> = emptyList()
) {
    /** Ids to send on to checkout. */
    val couponIds: List<String>
        get() = appliedCoupons.map { it.couponId }

    /** Delivery money a free-delivery coupon waived (0 when none). */
    val waivedDelivery: Long
        get() = appliedCoupons.filter { it.type == CouponType.FREE_DELIVERY }.sumOf { it.amount }

    /** What the red "Купон" line shows: money off plus waived delivery. */
    val savings: Long
        get() = discount + waivedDelivery
}

/** Coupon error codes from the backend, with short customer messages. */
enum class CouponErrorCode(val rawValue: String, val message: String) {
    CHANGED("coupon_changed", "Купон өөрчлөгдсөн байна. Дахин оролдоно уу."),
    IN_USE("coupon_in_use", "Энэ купон өөр захиалгад ашиглагдаж байна."),
    MIN_SUBTOTAL("coupon_min_subtotal", "Сагсны дүн купоны доод дүнд хүрэхгүй байна."),
    SOLD_OUT("coupon_sold_out", "Купон дууссан байна."),
    NOT_ACTIVE("coupon_not_active", "Купоны хугацаа болоогүй эсвэл дууссан байна."),
    USED("coupon_used", "Энэ купоныг аль хэдийн ашигласан байна."),
    NOT_CLAIMED("coupon_not_claimed", "Эхлээд купоноо авна уу."),
    NOT_APPLICABLE("coupon_not_applicable", "Үнэгүй хүргэлтийн купон дэлгүүрээс авахад хамаарахгүй."),
    COMBO_INVALID("coupon_combo_invalid", "Эдгээр купоныг хамт ашиглах боломжгүй."),
    NOT_FOUND("coupon_not_found", "Купон олдсонгүй.");

    companion object {
        fun fromRaw(value: String?): CouponErrorCode? = entries.firstOrNull { it.rawValue == value }
    }
}

/** A coupon route answered with one of the coupon error codes. */
class CouponException(val code: CouponErrorCode) : IllegalStateException(code.message)

/** A claim needs a signed-in customer. The caller opens sign-in. */
class CouponSignInRequiredException : IllegalStateException("Нэвтэрч орно уу")

/**
 * The quote for one exact cart. [key] covers the lines, delivery, customer,
 * claimed coupons and retry count (see [cartQuoteKey]). Signed-out and empty carts
 * skip pricing. A failed request must never authorize a full-price invoice.
 */
data class CartQuote(val key: String, val quote: OrderQuote?, val failed: Boolean = false)

/** The quote for the cart behind [key]; null while it loads or when there is none. */
fun CartQuote?.quoteFor(key: String?): OrderQuote? = this?.takeIf { it.key == key }?.quote

/**
 * Coupon ids a checkout of the cart behind [key] may send. null means that
 * cart's quote is loading or failed, so pay must wait: treating it as "no coupons"
 * would bill full price. Empty means it settled with no coupons.
 */
fun CartQuote?.couponIdsFor(key: String?): List<String>? {
    val settled = this?.takeIf { key != null && it.key == key && !it.failed } ?: return null
    return settled.quote?.couponIds.orEmpty()
}

/**
 * Where a screen stands with its cart's quote: [key] is the current cart and
 * [cartQuote] its settled quote, or null while that request loads.
 */
data class CartQuoteState(val key: String? = null, val cartQuote: CartQuote? = null) {
    /** Server price for the current cart; null while loading or when there is none. */
    val quote: OrderQuote?
        get() = cartQuote.quoteFor(key)

    /** null while loading or after a failed request: pay must wait. */
    val couponIds: List<String>?
        get() = cartQuote.couponIdsFor(key)

    val isPending: Boolean
        get() = cartQuote == null || cartQuote.key != key

    val failed: Boolean
        get() = !isPending && cartQuote?.failed == true

    /**
     * Folds one [mn.reflex.core.domain.repository.cartQuotes] emission. A
     * pending emission drops the settled quote even when its key matches:
     * after delivery, pickup, delivery the old delivery quote has the same key,
     * but a new request for it is in flight, so pay must wait for that one.
     */
    fun next(key: String, settled: CartQuote?): CartQuoteState = CartQuoteState(key, settled)
}

/** Identity of one quote request. Any change in it means a new quote. */
fun cartQuoteKey(
    userId: String?,
    items: List<CartItem>,
    deliveryOption: DeliveryOption,
    claimedCouponIds: List<String>,
    retry: Int = 0
): String {
    val lines = items.map { "${it.productId}/${it.size.rawValue}/${it.quantity}/${it.color.orEmpty()}" }
    return (listOf(userId?.takeIf { it.isNotBlank() } ?: "-", deliveryOption.name, retry.toString()) +
        lines + claimedCouponIds.sorted()).joinToString("|")
}

/** Ids of the coupons this customer has claimed. Part of every quote key. */
val List<Coupon>.claimedIds: List<String>
    get() = filter { it.claimStatus == CouponClaimStatus.CLAIMED }.map { it.id }
