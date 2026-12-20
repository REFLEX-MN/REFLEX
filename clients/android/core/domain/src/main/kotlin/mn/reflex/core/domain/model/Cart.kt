package mn.reflex.core.domain.model

import java.util.UUID

data class CartItem(
    val id: String = UUID.randomUUID().toString(),
    val productId: String,
    val productName: String,
    val productImageUrl: String?,
    val size: ProductSize,
    val color: String? = null,
    val unitPrice: Long,           // Price per item in MNT
    val originalUnitPrice: Long? = null,
    val preorder: ProductPreorder? = null,
    val quantity: Int = 1,
    val addedAt: Long = System.currentTimeMillis()
) {
    /**
     * Total price for this cart item
     */
    val totalPrice: Long
        get() = unitPrice * quantity

    /**
     * Display price formatted
     */
    val displayUnitPrice: String
        get() = unitPrice.formatAsMoney()

    /**
     * Display total price formatted
     */
    val displayTotalPrice: String
        get() = totalPrice.formatAsMoney()

    val hasDiscount: Boolean
        get() = originalUnitPrice != null && originalUnitPrice > unitPrice

    val displayOriginalTotalPrice: String?
        get() = originalUnitPrice
            ?.takeIf { it > unitPrice }
            ?.let { (it * quantity).formatAsMoney() }

    val variantLabel: String
        get() = listOfNotNull(size.displayName, color?.takeIf { it.isNotBlank() }).joinToString(" • ")

    companion object {
        // Maximum quantity per item
        const val MAX_QUANTITY = 10
        const val MIN_QUANTITY = 1
    }
}

data class CartSummary(
    val items: List<CartItem>,
    val deliveryOption: DeliveryOption = DeliveryOption.DELIVERY,
    /** Server price with coupons for this exact cart; null prices locally. */
    val quote: OrderQuote? = null
) {
    /**
     * Subtotal (sum of all item prices), or the quote's when there is one
     */
    val subtotal: Long
        get() = quote?.subtotal ?: items.sumOf { it.totalPrice }

    /**
     * Delivery fee based on selected option
     */
    val deliveryFee: Long
        get() = when (deliveryOption) {
            DeliveryOption.DELIVERY -> 6000L
            DeliveryOption.PICKUP -> 0L
        }

    /**
     * Total amount including delivery, after coupons when quoted
     */
    val total: Long
        get() = quote?.total ?: (subtotal + deliveryFee)

    /** Coupon money saved (discount plus waived delivery); 0 hides the Купон line. */
    val couponSavings: Long
        get() = quote?.savings ?: 0L

    /** "-21,000₮" for the red Купон line, or null to hide it. */
    val displayCouponSavings: String?
        get() = couponSavings.takeIf { it > 0 }?.let { "-${it.formatAsMoney()}" }

    /**
     * Total item count (sum of quantities)
     */
    val itemCount: Int
        get() = items.sumOf { it.quantity }

    /**
     * Display subtotal formatted
     */
    val displaySubtotal: String
        get() = subtotal.formatAsMoney()

    /**
     * Display delivery fee formatted
     */
    val displayDeliveryFee: String
        get() = deliveryFee.formatAsMoney()

    /**
     * Display total formatted
     */
    val displayTotal: String
        get() = total.formatAsMoney()

    /**
     * Check if cart is empty
     */
    val isEmpty: Boolean
        get() = items.isEmpty()
}

enum class DeliveryOption {
    DELIVERY,       // Home delivery (6000₮)
    PICKUP          // Store pickup (free)
}
