package mn.reflex.core.domain.model

import java.util.UUID

data class Order(
    val id: String = UUID.randomUUID().toString(),
    val userId: String? = null,         // null for guest orders
    val phone: String,
    val items: List<OrderItem>,
    val deliveryOption: DeliveryOption,
    val deliveryAddress: String? = null,
    val notes: String? = null,
    val subtotal: Long,
    val deliveryFee: Long,
    val total: Long,
    val status: OrderStatus = OrderStatus.PENDING,
    val paymentStatus: PaymentStatus = PaymentStatus.PENDING,
    val paymentMethod: String = "qpay",
    val createdAt: Long = System.currentTimeMillis(),
    val updatedAt: Long = System.currentTimeMillis(),
    val customerArchivedAt: Long? = null,
    val estimatedDelivery: Long? = null,
    val deliveryStatusExternal: String? = null,
    val deliveryStatusSource: String? = null
) {
    /**
     * Short order ID for display (first 8 characters)
     */
    val shortId: String
        get() = id.take(8).uppercase()

    /**
     * Display total formatted
     */
    val displayTotal: String
        get() = total.formatAsMoney()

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
     * Check if order can be cancelled
     */
    val canCancel: Boolean
        get() = status in listOf(OrderStatus.PENDING, OrderStatus.CONFIRMED) &&
                paymentStatus != PaymentStatus.PAID

    /**
     * Check if order is completed
     */
    val isCompleted: Boolean
        get() = status == OrderStatus.DELIVERED

    /**
     * Check if order is cancelled
     */
    val isCancelled: Boolean
        get() = status == OrderStatus.CANCELLED

    val isArchived: Boolean
        get() = customerArchivedAt != null
}

data class OrderItem(
    val id: String = UUID.randomUUID().toString(),
    val productId: String,
    val productName: String,
    val productImageUrl: String?,
    val size: ProductSize,
    val color: String? = null,
    val unitPrice: Long,
    val quantity: Int
) {
    /**
     * Total price for this item
     */
    val totalPrice: Long
        get() = unitPrice * quantity

    /**
     * Display total price formatted
     */
    val displayTotalPrice: String
        get() = totalPrice.formatAsMoney()

    /**
     * Display unit price formatted
     */
    val displayUnitPrice: String
        get() = unitPrice.formatAsMoney()

    val variantLabel: String
        get() = listOfNotNull(size.displayName, color?.takeIf { it.isNotBlank() }).joinToString(" • ")
}

enum class OrderStatus {
    PENDING,        // Order placed, awaiting payment
    CONFIRMED,      // Payment confirmed
    PROCESSING,     // Order is being prepared
    SHIPPED,        // Order shipped/out for delivery
    DELIVERED,      // Order delivered
    CANCELLED       // Order cancelled
}

enum class PaymentStatus {
    PENDING,        // Payment not initiated
    AWAITING_PAYMENT, // QPay session created, awaiting payment
    PROCESSING,     // Payment in progress
    PAID,           // Payment successful
    EXPIRED,        // Payment session expired
    FAILED,         // Payment failed
    REFUNDED        // Payment refunded
}

data class OrderStatusInfo(
    val status: OrderStatus,
    val timestamp: Long,
    val note: String? = null
) {
    companion object {
        /**
         * Get all status steps in order
         */
        val allStatuses = listOf(
            OrderStatus.PENDING,
            OrderStatus.CONFIRMED,
            OrderStatus.PROCESSING,
            OrderStatus.SHIPPED,
            OrderStatus.DELIVERED
        )
    }
}
