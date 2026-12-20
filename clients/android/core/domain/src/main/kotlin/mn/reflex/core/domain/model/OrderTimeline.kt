package mn.reflex.core.domain.model

/**
 * Server-derived order status timeline (GET /v1/orders/{orderId}/timeline).
 * Steps arrive in display order; `done` marks reached steps and `at` is the
 * event time in epoch millis (null when the step has not happened yet).
 */
data class OrderTimeline(
    val orderId: String,
    val status: String,
    val steps: List<OrderTimelineStep>
)

data class OrderTimelineStep(
    val type: OrderTimelineStepType,
    val atMillis: Long?,
    val done: Boolean
)

enum class OrderTimelineStepType(val rawValue: String, val label: String) {
    CREATED("created", "Захиалсан"),
    PAID("paid", "Төлөгдсөн"),
    CONFIRMED("confirmed", "Баталгаажсан"),
    SHIPPED("shipped", "Хүргэлтэнд гарсан"),
    DELIVERED("delivered", "Хүргэгдсэн"),
    CANCELLED("cancelled", "Цуцлагдсан"),
    REFUND_REQUESTED("refund_requested", "Буцаалт хүссэн"),
    REFUNDED("refunded", "Буцаагдсан");

    companion object {
        fun fromRaw(value: String?): OrderTimelineStepType? =
            entries.firstOrNull { it.rawValue == value?.trim()?.lowercase() }
    }
}
