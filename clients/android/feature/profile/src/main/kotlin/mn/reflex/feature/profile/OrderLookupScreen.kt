package mn.reflex.feature.profile

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Image
import androidx.compose.material.icons.outlined.Warning
import androidx.compose.material.icons.outlined.ShoppingBag
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.ExperimentalMaterial3Api
import mn.reflex.core.designsystem.component.ReflexScreenScaffold
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlinx.coroutines.launch
import mn.reflex.core.designsystem.component.CachedImage
import mn.reflex.core.designsystem.component.LoadingIndicator
import mn.reflex.core.designsystem.component.ReflexBottomSheet
import mn.reflex.core.designsystem.component.ReflexScreenTopBar
import mn.reflex.core.designsystem.component.ReflexToastHost
import mn.reflex.core.designsystem.component.ReflexToastMessage
import mn.reflex.core.designsystem.component.ReflexToastType
import mn.reflex.core.designsystem.theme.PlayfairDisplay
import mn.reflex.core.designsystem.theme.ReflexColors
import mn.reflex.core.designsystem.theme.ReflexTheme
import mn.reflex.core.domain.model.DeliveryOption
import mn.reflex.core.domain.model.Order
import mn.reflex.core.domain.model.OrderStatus
import mn.reflex.core.domain.model.PaymentStatus

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun OrderLookupScreen(
    viewModel: OrderLookupViewModel,
    onBack: () -> Unit,
    onOrderClick: (String) -> Unit
) {
    val uiState by viewModel.uiState.collectAsState()
    val scope = rememberCoroutineScope()
    var orderPendingDelete by remember { mutableStateOf<Order?>(null) }
    var toast by remember { mutableStateOf<ReflexToastMessage?>(null) }

    LaunchedEffect(uiState.error, uiState.orders.size) {
        if (uiState.error != null && uiState.orders.isNotEmpty()) {
            toast = ReflexToastMessage(uiState.error!!, ReflexToastType.Error)
        }
    }

    ReflexScreenScaffold(
        topBar = {
            ReflexScreenTopBar(
                title = "ЗАХИАЛГУУД",
                onBack = onBack,
                titleFontSize = 16.sp,
                titleLetterSpacing = 0.sp
            )
        }
    ) { padding ->
        Box(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .background(ReflexColors.BackgroundPrimary)
        ) {
            PullToRefreshBox(
                isRefreshing = uiState.isLoading && uiState.orders.isNotEmpty(),
                onRefresh = viewModel::retryLoadOrders,
                modifier = Modifier.fillMaxSize()
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(ReflexTheme.spacing.screenPadding)
                ) {
                    when {
                        uiState.isLoading && uiState.orders.isEmpty() -> LoadingIndicator()

                        uiState.error != null && uiState.orders.isEmpty() -> {
                            OrderLookupErrorState(
                                error = uiState.error!!,
                                onRetry = viewModel::retryLoadOrders
                            )
                        }

                        else -> {
                            if (uiState.orders.isEmpty()) {
                                OrdersEmptyState()
                            } else {
                                LazyColumn(
                                    verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.md),
                                    contentPadding = PaddingValues(bottom = 110.dp),
                                    modifier = Modifier.fillMaxWidth()
                                ) {
                                    items(uiState.orders, key = { it.id }) { order ->
                                        OrderCard(
                                            order = order,
                                            onClick = { onOrderClick(order.id) },
                                            onHideFromHistory = { orderPendingDelete = order }
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }

            ReflexToastHost(
                toast = toast,
                onDismiss = { toast = null },
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .padding(top = ReflexTheme.spacing.lg)
            )
        }

        orderPendingDelete?.let { order ->
            OrderHistoryDeleteSheet(
                order = order,
                onDismiss = { orderPendingDelete = null },
                onConfirm = {
                    orderPendingDelete = null
                    scope.launch {
                        val error = viewModel.hideOrderFromHistory(order)
                        if (error != null) {
                            toast = ReflexToastMessage(error, ReflexToastType.Error)
                        } else {
                            toast = ReflexToastMessage("#${order.shortId} түүхээс устлаа", ReflexToastType.Success)
                        }
                    }
                }
            )
        }
    }
}

@Composable
private fun OrderHistoryDeleteSheet(
    order: Order,
    onDismiss: () -> Unit,
    onConfirm: () -> Unit
) {
    ReflexBottomSheet(
        onDismissRequest = onDismiss,
        skipPartiallyExpanded = true
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = ReflexTheme.spacing.screenPadding)
                .padding(bottom = ReflexTheme.spacing.lg),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Text(
                text = "Энэ захиалгыг түүхээс устгах уу?",
                fontSize = 17.sp,
                fontWeight = FontWeight.SemiBold,
                color = ReflexColors.TextPrimary,
                textAlign = TextAlign.Center
            )
            Spacer(Modifier.height(ReflexTheme.spacing.xs))
            Text(
                text = "#${order.shortId} захиалга захиалгын түүхээс нуугдана.",
                fontSize = 13.sp,
                lineHeight = 17.sp,
                color = ReflexColors.TextSecondary,
                textAlign = TextAlign.Center
            )

            Spacer(Modifier.height(ReflexTheme.spacing.lg))

            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(ReflexTheme.cornerRadius.medium))
                    .background(ReflexColors.BackgroundSecondary)
            ) {
                OrderSheetAction(
                    text = "Устгах",
                    color = ReflexColors.TextSecondary,
                    fontWeight = FontWeight.SemiBold,
                    onClick = onConfirm
                )
            }

            Spacer(Modifier.height(ReflexTheme.spacing.sm))

            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(ReflexTheme.cornerRadius.medium))
                    .background(ReflexColors.BackgroundSecondary)
            ) {
                OrderSheetAction(
                    text = "Болих",
                    color = ReflexColors.TextPrimary,
                    fontWeight = FontWeight.SemiBold,
                    onClick = onDismiss
                )
            }
        }
    }
}

@Composable
private fun OrderSheetAction(
    text: String,
    color: Color,
    fontWeight: FontWeight,
    onClick: () -> Unit
) {
    OrderPlainTextAction(
        onClick = onClick,
        modifier = Modifier
            .fillMaxWidth()
            .height(50.dp)
    ) {
        Text(
            text = text,
            color = color,
            fontSize = 16.sp,
            fontWeight = fontWeight,
            textAlign = TextAlign.Center
        )
    }
}

@Composable
private fun OrdersEmptyState() {
    Column(
        modifier = Modifier.fillMaxWidth(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.md)
    ) {
        Icon(
            Icons.Outlined.ShoppingBag,
            contentDescription = null,
            tint = ReflexColors.ReflexGray,
            modifier = Modifier.size(48.dp)
        )
        Text(
            text = "Захиалга байхгүй",
            fontFamily = PlayfairDisplay,
            fontSize = 20.sp,
            fontWeight = FontWeight.Normal,
            color = ReflexColors.TextPrimary,
            textAlign = TextAlign.Center
        )
        Text(
            text = "Та одоогоор захиалга хийгээгүй байна",
            fontSize = 14.sp,
            color = ReflexColors.TextSecondary,
            textAlign = TextAlign.Center
        )
    }
}

@Composable
private fun OrderLookupErrorState(
    error: String,
    onRetry: () -> Unit
) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(ReflexTheme.spacing.md),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.md, Alignment.CenterVertically)
    ) {
        Icon(Icons.Outlined.Warning, contentDescription = null, tint = ReflexColors.TextSecondary, modifier = Modifier.size(40.dp))
        Text(
            error,
            fontSize = 14.sp,
            color = ReflexColors.TextSecondary,
            textAlign = TextAlign.Center
        )
        OrderPlainTextAction(
            onClick = onRetry,
            modifier = Modifier.padding(horizontal = ReflexTheme.spacing.sm, vertical = ReflexTheme.spacing.xxs)
        ) {
            Text(
                "Дахин оролдох",
                fontSize = 14.sp,
                fontWeight = FontWeight.Medium,
                color = ReflexColors.TextPrimary
            )
        }
    }
}

@Composable
private fun OrderCard(
    order: Order,
    onClick: () -> Unit,
    onHideFromHistory: () -> Unit
) {
    val previewImageUrl = order.items.firstOrNull { !it.productImageUrl.isNullOrBlank() }?.productImageUrl
    val cardInteractionSource = remember { MutableInteractionSource() }

    Box(
        modifier = Modifier
            .fillMaxWidth()
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(ReflexTheme.cornerRadius.medium))
                .background(ReflexColors.BackgroundSecondary)
                .clickable(
                    interactionSource = cardInteractionSource,
                    indication = null,
                    onClick = onClick
                )
        ) {
            Row(
                modifier = Modifier.padding(ReflexTheme.spacing.md),
                horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.md)
            ) {
                Box(
                    modifier = Modifier
                        .size(width = 84.dp, height = 108.dp)
                        .clip(RoundedCornerShape(ReflexTheme.cornerRadius.medium))
                        .background(ReflexColors.ReflexLightGray),
                    contentAlignment = Alignment.Center
                ) {
                    CachedImage(
                        url = previewImageUrl,
                        contentDescription = null,
                        modifier = Modifier.fillMaxSize()
                    )
                    if (previewImageUrl.isNullOrBlank()) {
                        Icon(
                            imageVector = Icons.Outlined.Image,
                            contentDescription = null,
                            tint = ReflexColors.TextSecondary
                        )
                    }
                }

                Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.md)) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.Top
                    ) {
                        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(
                                "#${order.shortId}",
                                fontSize = 14.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = ReflexColors.TextPrimary
                            )
                            Text(
                                formatOrderLookupDate(order.createdAt),
                                fontSize = 12.sp,
                                color = ReflexColors.TextSecondary
                            )
                        }

                        Column(
                            horizontalAlignment = Alignment.End,
                            verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.xs)
                        ) {
                            OrderStatusBadge(status = order.status)
                            FulfillmentBadge(order = order)
                        }
                    }

                    HorizontalDivider(color = ReflexColors.ReflexLightGray)

                    Column(verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.xs)) {
                        order.items.take(3).forEach { item ->
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Text(
                                    item.productName,
                                    fontSize = 13.sp,
                                    color = ReflexColors.TextPrimary,
                                    maxLines = 1,
                                    modifier = Modifier.weight(1f)
                                )
                                Spacer(Modifier.width(ReflexTheme.spacing.sm))
                                Text(
                                    "${item.size.displayName} × ${item.quantity}",
                                    fontSize = 12.sp,
                                    color = ReflexColors.TextSecondary
                                )
                            }
                        }
                        if (order.items.size > 3) {
                            Spacer(Modifier.height(ReflexTheme.spacing.xxs))
                            Text(
                                "+ ${order.items.size - 3} бүтээгдэхүүн",
                                fontSize = 12.sp,
                                color = ReflexColors.TextSecondary,
                                maxLines = 1
                            )
                        }
                    }

                    HorizontalDivider(color = ReflexColors.ReflexLightGray)

                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.Bottom) {
                        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text("Нийт дүн", fontSize = 12.sp, color = ReflexColors.TextSecondary)
                            Text(order.displayTotal, fontSize = 16.sp, fontWeight = FontWeight.Bold, color = ReflexColors.TextPrimary)
                        }
                        PaymentStatusBadge(status = order.paymentStatus)
                    }
                }
            }
        }

        if (order.isCompleted) {
            OrderPlainTextAction(
                onClick = onHideFromHistory,
                modifier = Modifier
                    .align(Alignment.BottomEnd)
                    .padding(end = ReflexTheme.spacing.md, bottom = ReflexTheme.spacing.sm)
            ) {
                Text(
                    text = "Түүхээс устгах",
                    fontSize = 11.sp,
                    color = ReflexColors.TextSecondary.copy(alpha = 0.55f),
                    fontWeight = FontWeight.Normal
                )
            }
        }
    }
}

@Composable
private fun OrderPlainTextAction(
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    onClick: () -> Unit,
    content: @Composable () -> Unit
) {
    val interactionSource = remember { MutableInteractionSource() }

    Box(
        modifier = modifier.clickable(
            interactionSource = interactionSource,
            indication = null,
            enabled = enabled,
            onClick = onClick
        ),
        contentAlignment = Alignment.Center
    ) {
        content()
    }
}

@Composable
private fun OrderStatusBadge(status: OrderStatus) {
    val (background, foreground) = when (status) {
        OrderStatus.PENDING -> ReflexColors.Warning.copy(alpha = 0.20f) to ReflexColors.Warning
        OrderStatus.CONFIRMED -> Color(0xFF007AFF).copy(alpha = 0.20f) to Color(0xFF007AFF)
        OrderStatus.PROCESSING -> Color(0xFF5856D6).copy(alpha = 0.20f) to Color(0xFF5856D6)
        OrderStatus.SHIPPED -> Color(0xFFAF52DE).copy(alpha = 0.20f) to Color(0xFFAF52DE)
        OrderStatus.DELIVERED -> ReflexColors.Success.copy(alpha = 0.20f) to ReflexColors.Success
        OrderStatus.CANCELLED -> ReflexColors.TextSecondary.copy(alpha = 0.20f) to ReflexColors.TextSecondary
    }
    StatusBadge(text = status.lookupLabel(), background = background, foreground = foreground)
}

@Composable
private fun FulfillmentBadge(order: Order) {
    val isPickup = order.deliveryOption == DeliveryOption.PICKUP
    StatusBadge(
        text = if (isPickup) "Дэлгүүрээс авах" else "Хүргэлт",
        background = if (isPickup) Color(0xFF007AFF).copy(alpha = 0.14f) else Color(0xFF00897B).copy(alpha = 0.14f),
        foreground = if (isPickup) Color(0xFF007AFF) else Color(0xFF00897B)
    )
}

@Composable
private fun PaymentStatusBadge(status: PaymentStatus) {
    val (background, foreground) = when (status) {
        PaymentStatus.PENDING,
        PaymentStatus.AWAITING_PAYMENT,
        PaymentStatus.PROCESSING -> ReflexColors.Warning.copy(alpha = 0.18f) to ReflexColors.Warning
        PaymentStatus.PAID -> ReflexColors.Success.copy(alpha = 0.20f) to ReflexColors.Success
        PaymentStatus.EXPIRED -> ReflexColors.ReflexGray.copy(alpha = 0.18f) to ReflexColors.ReflexGray
        PaymentStatus.FAILED -> ReflexColors.TextSecondary.copy(alpha = 0.20f) to ReflexColors.TextSecondary
        PaymentStatus.REFUNDED -> Color(0xFF007AFF).copy(alpha = 0.18f) to Color(0xFF007AFF)
    }
    StatusBadge(text = status.lookupLabel(), background = background, foreground = foreground)
}

@Composable
private fun StatusBadge(text: String, background: Color, foreground: Color) {
    Text(
        text = text,
        fontSize = 11.sp,
        fontWeight = FontWeight.Medium,
        color = foreground,
        modifier = Modifier
            .clip(RoundedCornerShape(50))
            .background(background)
            .padding(horizontal = ReflexTheme.spacing.sm, vertical = ReflexTheme.spacing.xxs)
    )
}

private fun formatOrderLookupDate(createdAt: Long): String {
    val formatter = SimpleDateFormat("yyyy.MM.dd HH:mm", Locale("mn", "MN"))
    return formatter.format(Date(createdAt))
}

private fun OrderStatus.lookupLabel(): String {
    return when (this) {
        OrderStatus.PENDING -> "Хүлээгдэж байна"
        OrderStatus.CONFIRMED -> "Баталгаажсан"
        OrderStatus.PROCESSING -> "Бэлтгэж байна"
        OrderStatus.SHIPPED -> "Хүргэгдэж байна"
        OrderStatus.DELIVERED -> "Хүргэгдсэн"
        OrderStatus.CANCELLED -> "Цуцлагдсан"
    }
}

private fun PaymentStatus.lookupLabel(): String {
    return when (this) {
        PaymentStatus.PENDING -> "Төлөгдөөгүй"
        PaymentStatus.AWAITING_PAYMENT -> "Төлбөр хүлээгдэж байна"
        PaymentStatus.PROCESSING -> "Боловсруулж байна"
        PaymentStatus.PAID -> "Төлөгдсөн"
        PaymentStatus.EXPIRED -> "Хугацаа дууссан"
        PaymentStatus.FAILED -> "Амжилтгүй"
        PaymentStatus.REFUNDED -> "Буцаасан"
    }
}
