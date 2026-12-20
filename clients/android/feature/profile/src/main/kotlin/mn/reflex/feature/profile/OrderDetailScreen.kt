package mn.reflex.feature.profile

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AccessTime
import androidx.compose.material.icons.filled.Cancel
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.LocationOn
import androidx.compose.material.icons.filled.LocalMall
import androidx.compose.material.icons.filled.LocalShipping
import androidx.compose.material.icons.filled.Phone
import androidx.compose.material.icons.filled.Storefront
import androidx.compose.material.icons.filled.Verified
import androidx.compose.material.icons.outlined.Image
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import mn.reflex.core.designsystem.component.ReflexScreenScaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import mn.reflex.core.common.StorefrontInfo
import mn.reflex.core.designsystem.component.ErrorState
import mn.reflex.core.designsystem.component.CachedImage
import mn.reflex.core.designsystem.component.LoadingIndicator
import mn.reflex.core.designsystem.component.ReflexScreenTopBar
import mn.reflex.core.designsystem.theme.ReflexColors
import mn.reflex.core.designsystem.theme.ReflexTheme
import mn.reflex.core.domain.model.DeliveryOption
import mn.reflex.core.domain.model.OrderStatus
import mn.reflex.core.domain.model.OrderTimeline
import mn.reflex.core.domain.model.PaymentStatus

@Composable
fun OrderDetailScreen(
    orderId: String,
    viewModel: OrderDetailViewModel,
    onBack: () -> Unit
) {
    val uiState by viewModel.uiState.collectAsState()

    LaunchedEffect(orderId) { viewModel.loadOrder(orderId) }

    ReflexScreenScaffold(
        topBar = {
            ReflexScreenTopBar(
                title = uiState.order?.let { "#${it.shortId}" } ?: "Захиалга",
                onBack = onBack,
                titleFontSize = 16.sp,
                titleLetterSpacing = 0.sp
            )
        }
    ) { padding ->
        val currentOrder = uiState.order
        if (uiState.isLoading) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(padding)
            ) {
                LoadingIndicator()
            }
            return@ReflexScreenScaffold
        }
        if (currentOrder == null) {
            ErrorState(
                message = uiState.error ?: "Захиалга олдсонгүй",
                onRetry = { viewModel.loadOrder(orderId) },
                modifier = Modifier.padding(padding)
            )
            return@ReflexScreenScaffold
        }
        val paymentTotalLabel = when (currentOrder.paymentStatus) {
            PaymentStatus.PAID -> "Төлсөн дүн"
            PaymentStatus.REFUNDED -> "Буцаасан дүн"
            PaymentStatus.PENDING,
            PaymentStatus.AWAITING_PAYMENT,
            PaymentStatus.PROCESSING,
            PaymentStatus.EXPIRED,
            PaymentStatus.FAILED -> "Төлөх дүн"
        }

        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .background(ReflexColors.BackgroundPrimary)
                .verticalScroll(rememberScrollState())
                .padding(ReflexTheme.spacing.screenPadding)
        ) {
            OrderStatusCard(order = currentOrder, timeline = uiState.timeline)

            Spacer(Modifier.height(ReflexTheme.spacing.lg))

            OrderSectionLabel("БҮТЭЭГДЭХҮҮН")
            Spacer(Modifier.height(ReflexTheme.spacing.sm))
            OrderItemsCard(currentOrder.items)

            Spacer(Modifier.height(ReflexTheme.spacing.lg))
            DeliveryInfoSection(currentOrder)

            Spacer(Modifier.height(ReflexTheme.spacing.lg))
            OrderSectionLabel("НИЙТ")
            Spacer(Modifier.height(ReflexTheme.spacing.sm))
            OrderTotalCard(
                paymentTotalLabel = paymentTotalLabel,
                total = currentOrder.displayTotal
            )

            Spacer(Modifier.height(ReflexTheme.spacing.tabBarHeight + ReflexTheme.spacing.md))
        }
    }
}

@Composable
private fun OrderStatusCard(
    order: mn.reflex.core.domain.model.Order,
    timeline: OrderTimeline?
) {
    val isPickup = order.deliveryOption == DeliveryOption.PICKUP
    val currentMeta = order.status.trackingMeta(isPickup)
    val providerStatus = order.deliveryStatusExternal?.customerDeliveryProviderStatusLabel()

    OrderCard {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                order.status.detailBadgeLabel(),
                modifier = Modifier
                    .clip(RoundedCornerShape(50))
                    .background(ReflexColors.TextPrimary)
                    .padding(horizontal = ReflexTheme.spacing.md, vertical = ReflexTheme.spacing.sm),
                color = ReflexColors.BackgroundPrimary,
                fontSize = 14.sp,
                fontWeight = FontWeight.SemiBold
            )
            Spacer(Modifier.weight(1f))
        }
        Spacer(Modifier.height(ReflexTheme.spacing.md))
        Text(currentMeta.description, fontSize = 13.sp, color = ReflexColors.TextPrimary)
        Spacer(Modifier.height(ReflexTheme.spacing.sm))
        Text("Захиалсан: ${formatOrderDate(order.createdAt)}", fontSize = 12.sp, color = ReflexColors.TextSecondary)
        providerStatus?.let {
            Spacer(Modifier.height(ReflexTheme.spacing.xs))
            Text(it, fontSize = 12.sp, color = ReflexColors.TextSecondary)
        }
        Spacer(Modifier.height(ReflexTheme.spacing.md))
        if (timeline != null && timeline.steps.isNotEmpty()) {
            ServerOrderTimeline(timeline)
        } else {
            SynthesizedOrderTimeline(order = order, isPickup = isPickup)
        }
    }
}

/**
 * Vertical timeline from GET /v1/orders/{id}/timeline. The active (latest done)
 * step gets the red live dot with a white label; earlier done steps render in
 * primary, future steps secondary.
 */
@Composable
private fun ServerOrderTimeline(timeline: OrderTimeline) {
    val activeIndex = timeline.steps.indexOfLast { it.done }

    timeline.steps.forEachIndexed { index, step ->
        val isActive = index == activeIndex
        val labelColor = if (step.done) ReflexColors.TextPrimary else ReflexColors.TextSecondary
        // Only the live (latest done) dot is brand red; the label stays white.
        val dotColor = when {
            isActive -> ReflexColors.BrandRed
            step.done -> ReflexColors.TextPrimary
            else -> ReflexColors.Hairline
        }

        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.Top
        ) {
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                Box(
                    modifier = Modifier
                        .padding(top = 4.dp)
                        .size(10.dp)
                        .clip(CircleShape)
                        .background(dotColor)
                )
                if (index != timeline.steps.lastIndex) {
                    Box(
                        modifier = Modifier
                            .width(2.dp)
                            .height(34.dp)
                            .background(if (step.done) ReflexColors.Hairline else ReflexColors.Hairline.copy(alpha = 0.5f))
                    )
                }
            }

            Spacer(Modifier.width(ReflexTheme.spacing.md))

            Column(
                modifier = Modifier
                    .weight(1f)
                    .padding(bottom = if (index == timeline.steps.lastIndex) 0.dp else ReflexTheme.spacing.sm),
                verticalArrangement = Arrangement.spacedBy(2.dp)
            ) {
                Text(
                    text = step.type.label,
                    fontSize = 15.sp,
                    fontWeight = if (isActive) FontWeight.SemiBold else FontWeight.Normal,
                    color = labelColor
                )
                step.atMillis?.let { at ->
                    Text(
                        text = formatOrderDate(at),
                        fontSize = 12.sp,
                        color = ReflexColors.TextSecondary
                    )
                }
            }
        }
    }
}

// Local fallback used only when the timeline endpoint is unavailable.
@Composable
private fun SynthesizedOrderTimeline(
    order: mn.reflex.core.domain.model.Order,
    isPickup: Boolean
) {
    val trackingSteps = when {
        order.status == OrderStatus.CANCELLED -> if (isPickup) {
            PICKUP_CANCELLED_TRACKING_STEPS
        } else {
            DELIVERY_CANCELLED_TRACKING_STEPS
        }
        isPickup -> PICKUP_TRACKING_STEPS
        else -> DELIVERY_TRACKING_STEPS
    }
    val stepIndex = trackingSteps.indexOfFirst { it.status == order.status }.coerceAtLeast(0)

    trackingSteps.forEachIndexed { index, step ->
        val isCompleted = index < stepIndex
        val isCurrent = index == stepIndex
        OrderTimelineRow(
            step = step,
            isCompleted = isCompleted,
            isCurrent = isCurrent,
            isLast = index == trackingSteps.lastIndex,
            timestamp = if (!isPickup && step.status == OrderStatus.PENDING) {
                formatOrderDate(order.createdAt)
            } else {
                null
            }
        )
    }
}

@Composable
private fun OrderTimelineRow(
    step: TrackingStep,
    isCompleted: Boolean,
    isCurrent: Boolean,
    isLast: Boolean,
    timestamp: String? = null
) {
    val active = isCompleted || isCurrent
    // Marker color: the current step is the live one, so its marker is brand red
    // (gray when cancelled; red is reserved for live signals); completed steps
    // white, future steps dimmed.
    val stepColor = when {
        isCurrent && step.status == OrderStatus.CANCELLED -> ReflexColors.TextSecondary
        isCurrent -> ReflexColors.BrandRed
        isCompleted -> ReflexColors.TextPrimary
        else -> ReflexColors.TextSecondary.copy(alpha = 0.5f)
    }

    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.Top
    ) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Box(
                modifier = Modifier
                    .size(36.dp)
                    .clip(CircleShape)
                    .background(stepColor.copy(alpha = 0.15f)),
                contentAlignment = Alignment.Center
            ) {
                Icon(
                    imageVector = if (isCompleted) Icons.Default.Check else step.timelineIcon(),
                    contentDescription = null,
                    tint = stepColor,
                    modifier = Modifier.size(14.dp)
                )
            }

            if (!isLast) {
                Box(
                    modifier = Modifier
                        .width(2.dp)
                        .height(40.dp)
                        .background(ReflexColors.Hairline)
                )
            }
        }

        Spacer(Modifier.width(ReflexTheme.spacing.md))

        Column(
            modifier = Modifier
                .weight(1f)
                .padding(bottom = if (isLast) 0.dp else ReflexTheme.spacing.sm),
            verticalArrangement = Arrangement.spacedBy(4.dp)
        ) {
            Text(
                step.title,
                fontSize = 15.sp,
                fontWeight = if (isCurrent) FontWeight.SemiBold else FontWeight.Normal,
                color = if (active) ReflexColors.TextPrimary else ReflexColors.TextSecondary
            )
            timestamp?.let {
                Text(
                    it,
                    fontSize = 12.sp,
                    color = ReflexColors.TextSecondary
                )
            }
            if (isCurrent) {
                Text(
                    step.description,
                    fontSize = 13.sp,
                    color = step.status.trackingColor()
                )
            }
        }
    }
}

@Composable
private fun OrderItemsCard(items: List<mn.reflex.core.domain.model.OrderItem>) {
    OrderCard(contentPadding = 0.dp) {
        items.forEachIndexed { index, item ->
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(ReflexTheme.spacing.md),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Box(
                    modifier = Modifier
                        .size(width = 64.dp, height = 84.dp)
                        .clip(RoundedCornerShape(ReflexTheme.cornerRadius.medium))
                        .background(ReflexColors.ReflexLightGray),
                    contentAlignment = Alignment.Center
                ) {
                    CachedImage(
                        url = item.productImageUrl,
                        contentDescription = null,
                        modifier = Modifier.fillMaxSize()
                    )
                    if (item.productImageUrl.isNullOrBlank()) {
                        Icon(
                            imageVector = Icons.Outlined.Image,
                            contentDescription = null,
                            tint = ReflexColors.TextSecondary,
                            modifier = Modifier.size(16.dp)
                        )
                    }
                }
                Spacer(Modifier.width(ReflexTheme.spacing.md))
                Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.xxs)) {
                    Text(item.productName, fontSize = 15.sp, color = ReflexColors.TextPrimary)
                    Text("Хэмжээ: ${item.size.displayName}", fontSize = 13.sp, color = ReflexColors.TextSecondary)
                }
                Text("×${item.quantity}", fontSize = 14.sp, fontWeight = FontWeight.Medium, color = ReflexColors.TextSecondary)
            }
            if (index != items.lastIndex) {
                HorizontalDivider(color = ReflexColors.ReflexLightGray)
            }
        }
    }
}

@Composable
private fun DeliveryInfoSection(order: mn.reflex.core.domain.model.Order) {
    val isPickup = order.deliveryOption == DeliveryOption.PICKUP
    OrderSectionLabel(if (isPickup) "ДЭЛГҮҮРЭЭС АВАХ" else "ХҮРГЭЛТ")
    Spacer(Modifier.height(ReflexTheme.spacing.sm))
    OrderCard {
        OrderInfoRow(
            icon = if (isPickup) Icons.Default.Storefront else Icons.Default.LocationOn,
            text = if (isPickup) StorefrontInfo.ADDRESS else order.deliveryAddress.orEmpty()
        )
        if (isPickup) {
            Spacer(Modifier.height(ReflexTheme.spacing.sm))
            OrderInfoRow(icon = Icons.Default.AccessTime, text = StorefrontInfo.BUSINESS_HOURS)
        }
        if (order.phone.isNotBlank()) {
            Spacer(Modifier.height(ReflexTheme.spacing.sm))
            OrderInfoRow(icon = Icons.Default.Phone, text = order.phone)
        }
    }
}

@Composable
private fun OrderTotalCard(
    paymentTotalLabel: String,
    total: String
) {
    OrderCard {
        OrderSummaryRow(paymentTotalLabel, total, isBold = true)
    }
}

@Composable
private fun OrderSummaryRow(label: String, value: String, isBold: Boolean = false) {
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
        Text(
            label,
            fontSize = if (isBold) 16.sp else 14.sp,
            fontWeight = if (isBold) FontWeight.SemiBold else FontWeight.Normal,
            color = if (isBold) ReflexColors.TextPrimary else ReflexColors.TextSecondary
        )
        Text(
            value,
            fontSize = if (isBold) 18.sp else 14.sp,
            fontWeight = if (isBold) FontWeight.Bold else FontWeight.Medium,
            color = ReflexColors.TextPrimary
        )
    }
}

@Composable
private fun OrderInfoRow(icon: androidx.compose.ui.graphics.vector.ImageVector, text: String) {
    Row(verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.sm)) {
        Icon(icon, contentDescription = null, tint = ReflexColors.TextSecondary, modifier = Modifier.size(18.dp))
        Text(text, fontSize = 14.sp, color = ReflexColors.TextPrimary, modifier = Modifier.weight(1f))
    }
}

@Composable
private fun OrderSectionLabel(text: String) {
    Text(
        text,
        fontSize = 12.sp,
        fontWeight = FontWeight.Medium,
        letterSpacing = 2.sp,
        color = ReflexColors.TextSecondary
    )
}

@Composable
private fun OrderCard(
    modifier: Modifier = Modifier,
    contentPadding: androidx.compose.ui.unit.Dp = ReflexTheme.spacing.md,
    content: @Composable ColumnScope.() -> Unit
) {
    // Flat v2 surface: hairline stroke, no rounded card chrome.
    Column(
        modifier = modifier
            .fillMaxWidth()
            .background(ReflexColors.Surface)
            .border(0.75.dp, ReflexColors.Hairline)
            .padding(contentPadding),
        content = content
    )
}

private data class TrackingStep(
    val status: OrderStatus,
    val title: String,
    val description: String
)

private fun TrackingStep.timelineIcon(): ImageVector {
    return when (status) {
        OrderStatus.PENDING -> Icons.Default.AccessTime
        OrderStatus.CONFIRMED -> Icons.Default.CheckCircle
        OrderStatus.PROCESSING -> Icons.Default.LocalMall
        OrderStatus.SHIPPED -> if (title == "Авахад бэлэн") Icons.Default.Storefront else Icons.Default.LocalShipping
        OrderStatus.DELIVERED -> Icons.Default.Verified
        OrderStatus.CANCELLED -> Icons.Default.Cancel
    }
}

private val DELIVERY_TRACKING_STEPS = listOf(
    TrackingStep(
        status = OrderStatus.PENDING,
        title = "Хүлээгдэж байна",
        description = "Захиалга баталгаажихыг хүлээж байна"
    ),
    TrackingStep(
        status = OrderStatus.CONFIRMED,
        title = "Баталгаажсан",
        description = "Захиалга амжилттай баталгаажлаа"
    ),
    TrackingStep(
        status = OrderStatus.PROCESSING,
        title = "Бэлтгэж байна",
        description = "Таны захиалгыг бэлтгэж байна"
    ),
    TrackingStep(
        status = OrderStatus.SHIPPED,
        title = "Хүргэлтэнд гарсан",
        description = "Захиалга хүргэлтэнд гарсан."
    ),
    TrackingStep(
        status = OrderStatus.DELIVERED,
        title = "Хүргэгдсэн",
        description = "Захиалга амжилттай хүргэгдсэн."
    )
)

private val DELIVERY_CANCELLED_TRACKING_STEPS = listOf(
    TrackingStep(
        status = OrderStatus.PENDING,
        title = "Хүлээгдэж байна",
        description = "Захиалга баталгаажихыг хүлээж байна"
    ),
    TrackingStep(
        status = OrderStatus.CONFIRMED,
        title = "Баталгаажсан",
        description = "Захиалга амжилттай баталгаажлаа"
    ),
    TrackingStep(
        status = OrderStatus.PROCESSING,
        title = "Бэлтгэж байна",
        description = "Таны захиалгыг бэлтгэж байна"
    ),
    TrackingStep(
        status = OrderStatus.CANCELLED,
        title = "Цуцлагдсан",
        description = "Захиалга цуцлагдсан байна."
    )
)

private val PICKUP_TRACKING_STEPS = listOf(
    TrackingStep(
        status = OrderStatus.PENDING,
        title = "Хүлээгдэж байна",
        description = "Захиалга бүртгэгдсэн байна."
    ),
    TrackingStep(
        status = OrderStatus.CONFIRMED,
        title = "Баталгаажсан",
        description = "Төлбөр шалгагдаж дууслаа."
    ),
    TrackingStep(
        status = OrderStatus.PROCESSING,
        title = "Бэлтгэж байна",
        description = "Дэлгүүрээс авах захиалгыг бэлдэж байна."
    ),
    TrackingStep(
        status = OrderStatus.SHIPPED,
        title = "Авахад бэлэн",
        description = "Захиалга дэлгүүр дээр очиж авахад бэлэн боллоо."
    ),
    TrackingStep(
        status = OrderStatus.DELIVERED,
        title = "Авч дууссан",
        description = "Захиалгыг дэлгүүрээс авсан байна."
    )
)

private val PICKUP_CANCELLED_TRACKING_STEPS = listOf(
    TrackingStep(
        status = OrderStatus.PENDING,
        title = "Хүлээгдэж байна",
        description = "Захиалга бүртгэгдсэн байна."
    ),
    TrackingStep(
        status = OrderStatus.CONFIRMED,
        title = "Баталгаажсан",
        description = "Төлбөр шалгагдаж дууслаа."
    ),
    TrackingStep(
        status = OrderStatus.PROCESSING,
        title = "Бэлтгэж байна",
        description = "Дэлгүүрээс авах захиалгыг бэлдэж байна."
    ),
    TrackingStep(
        status = OrderStatus.CANCELLED,
        title = "Цуцлагдсан",
        description = "Захиалга цуцлагдсан байна."
    )
)

private fun OrderStatus.trackingMeta(isPickup: Boolean): TrackingStep {
    return when (this) {
        OrderStatus.CANCELLED -> TrackingStep(
            status = OrderStatus.CANCELLED,
            title = "Цуцлагдсан",
            description = "Захиалга цуцлагдсан байна."
        )
        OrderStatus.PENDING -> TrackingStep(
            status = OrderStatus.PENDING,
            title = "Хүлээгдэж байна",
            description = "Захиалга хүлээн авсан. Баталгаажуулах шатанд байна."
        )
        OrderStatus.CONFIRMED -> TrackingStep(
            status = OrderStatus.CONFIRMED,
            title = "Баталгаажсан",
            description = if (isPickup) {
                "Төлбөр баталгаажсан. Дэлгүүрээс авах захиалгыг бэлтгэж эхэллээ."
            } else {
                "Төлөв баталгаажсан. Бэлтгэл рүү шилжлээ."
            }
        )
        OrderStatus.PROCESSING -> TrackingStep(
            status = OrderStatus.PROCESSING,
            title = "Бэлтгэж байна",
            description = if (isPickup) "Таны захиалгыг дэлгүүрээс авахад бэлдэж байна." else "Таны захиалгыг бэлтгэж байна."
        )
        OrderStatus.SHIPPED -> TrackingStep(
            status = OrderStatus.SHIPPED,
            title = if (isPickup) "Авахад бэлэн" else "Хүргэлтэнд гарсан",
            description = if (isPickup) "Захиалга дэлгүүр дээр очиж авахад бэлэн боллоо." else "Захиалга хүргэлтэнд гарсан."
        )
        OrderStatus.DELIVERED -> TrackingStep(
            status = OrderStatus.DELIVERED,
            title = if (isPickup) "Авч дууссан" else "Хүргэгдсэн",
            description = if (isPickup) "Захиалга дэлгүүрээс амжилттай авсан байна." else "Захиалга амжилттай хүргэгдсэн."
        )
    }
}

private fun OrderStatus.detailBadgeLabel(): String {
    return when (this) {
        OrderStatus.PENDING -> "Хүлээгдэж байна"
        OrderStatus.CONFIRMED -> "Баталгаажсан"
        OrderStatus.PROCESSING -> "Бэлтгэж байна"
        OrderStatus.SHIPPED -> "Хүргэгдэж байна"
        OrderStatus.DELIVERED -> "Хүргэгдсэн"
        OrderStatus.CANCELLED -> "Цуцлагдсан"
    }
}

// v2.1: cancellation renders in gray (not red), everything else in primary white.
private fun OrderStatus.trackingColor(): Color {
    return when (this) {
        OrderStatus.CANCELLED -> ReflexColors.TextSecondary
        else -> ReflexColors.TextPrimary
    }
}

private fun String.customerDeliveryProviderStatusLabel(): String? {
    return when (trim().lowercase()) {
        "pending", "queued" -> "Хүргэлтийн мэдээлэл бүртгэгдэж байна."
        "sent" -> "Захиалга курьерт шилжсэн байна."
        "delivered" -> "Хүргэлт амжилттай дууссан байна."
        "failed_retryable", "failed_terminal", "cancelled" ->
            "Хүргэлтийн мэдээллийг шалгаж байна. Шаардлагатай бол үйлчилгээний ажилтан холбогдоно."
        else -> null
    }
}

private fun formatOrderDate(timestamp: Long): String {
    if (timestamp <= 0L) return "Мэдээлэлгүй"
    val formatter = SimpleDateFormat("yyyy.MM.dd HH:mm", Locale("mn", "MN"))
    return formatter.format(Date(timestamp))
}
