package mn.reflex.feature.cart

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.ShoppingBag
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import mn.reflex.core.common.Constants
import mn.reflex.core.designsystem.component.*
import mn.reflex.core.designsystem.theme.ReflexColors
import mn.reflex.core.domain.model.CartItem
import mn.reflex.core.domain.model.CartSummary
import mn.reflex.core.domain.model.DeliveryOption
import mn.reflex.core.domain.model.formatAsMoney

@Composable
fun CartScreen(viewModel: CartViewModel, onCheckout: (DeliveryOption) -> Unit) {
    val state by viewModel.uiState.collectAsState()
    var tracked by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { viewModel.trackScreen() }
    LaunchedEffect(state.isLoading) {
        if (!state.isLoading && state.items.isNotEmpty() && !tracked) { viewModel.trackViewCart(state.items, state.summary); tracked = true }
    }
    Column(Modifier.fillMaxSize().background(ReflexColors.BackgroundPrimary).statusBarsPadding()) {
        ScreenHeader("Сагс", state.items.takeIf { it.isNotEmpty() }?.let { "${it.sumOf { item -> item.quantity }} бараа" })
        when {
            state.isLoading -> LoadingIndicator()
            state.items.isEmpty() -> Column(Modifier.weight(1f).fillMaxWidth().padding(horizontal = 32.dp),
                horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                Icon(Icons.Outlined.ShoppingBag, contentDescription = null, tint = ReflexColors.TextSecondary, modifier = Modifier.size(60.dp))
                Text("Сагс хоосон байна", fontSize = 18.sp, color = ReflexColors.TextPrimary, modifier = Modifier.padding(top = 16.dp))
                Text("Бүтээгдэхүүн нэмэхийн тулд дэлгүүр хэсгээс сонгоно уу", fontSize = 14.sp,
                    color = ReflexColors.TextSecondary, textAlign = TextAlign.Center, modifier = Modifier.padding(top = 12.dp))
            }
            else -> LazyColumn(contentPadding = PaddingValues(bottom = 85.dp)) {
                items(state.items, key = { it.id }) { item ->
                    CartItemRow(item, onQuantityChange = { quantity ->
                        if (quantity <= 0) { viewModel.trackRemoveFromCart(item); viewModel.removeItem(item.id) }
                        else viewModel.updateQuantity(item.id, quantity)
                    })
                }
                item { CartBottomSection(state.deliveryOption, state.summary, viewModel::setDeliveryOption) { onCheckout(state.deliveryOption) } }
            }
        }
    }
}

@Composable
private fun CartItemRow(item: CartItem, onQuantityChange: (Int) -> Unit) {
    Column {
        HorizontalDivider(thickness = 1.dp, color = ReflexColors.Hairline)
        Row(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 13.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            CachedImage(item.productImageUrl, contentDescription = item.productName, modifier = Modifier.size(69.dp))
            Column(Modifier.weight(1f).padding(top = 3.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(item.productName, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = ReflexColors.TextPrimary, maxLines = 1)
                Text(listOfNotNull("${item.size.displayName} размер", item.color?.takeIf { it.isNotBlank() }).joinToString(" · "),
                    fontSize = 13.sp, color = ReflexColors.TextSecondary)
                item.preorder?.let { preorder ->
                    Text("Урьдчилсан · ${preorder.arrivalDeadlineText} дотор ирнэ", fontSize = 13.sp, color = ReflexColors.TextSecondary)
                }
                Row(Modifier.border(1.dp, ReflexColors.TextPrimary.copy(alpha = .16f)), verticalAlignment = Alignment.CenterVertically) {
                    QuantityCell("−", "Тоо ширхэг багасгах") { onQuantityChange(item.quantity - 1) }
                    Box(Modifier.size(32.dp).border(1.dp, ReflexColors.TextPrimary.copy(alpha = .16f)), contentAlignment = Alignment.Center) {
                        Text("${item.quantity}", fontSize = 16.sp, color = ReflexColors.TextPrimary)
                    }
                    QuantityCell("+", "Тоо ширхэг нэмэх") { onQuantityChange(item.quantity + 1) }
                }
            }
            Text(item.displayTotalPrice, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = ReflexColors.TextPrimary)
        }
    }
}

@Composable
private fun QuantityCell(symbol: String, label: String, action: () -> Unit) {
    Box(Modifier.size(32.dp).reflexClickable(onClick = action).semantics { contentDescription = label }, contentAlignment = Alignment.Center) {
        Text(symbol, fontSize = 16.sp, color = ReflexColors.TextSecondary)
    }
}

@Composable
private fun CartBottomSection(deliveryOption: DeliveryOption, summary: CartSummary,
    onDeliverySelected: (DeliveryOption) -> Unit, onCheckout: () -> Unit) {
    var showDelivery by remember { mutableStateOf(false) }
    HorizontalDivider(thickness = 1.dp, color = ReflexColors.Hairline)
    Column(Modifier.padding(start = 20.dp, end = 20.dp, top = 20.dp, bottom = 16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        CartTotal("Барааны дүн", summary.displaySubtotal)
        Box {
            Row(Modifier.fillMaxWidth().testTag("cart-delivery-${deliveryOption.name.lowercase()}"), horizontalArrangement = Arrangement.SpaceBetween) {
                Text(if (deliveryOption == DeliveryOption.DELIVERY) "Хүргэлт" else "Дэлгүүрээс авах", fontSize = 15.sp,
                    color = ReflexColors.TextSecondary,
                    modifier = Modifier.testTag("cart-change-delivery").reflexClickable { showDelivery = true })
                Text(summary.displayDeliveryFee, fontSize = 15.sp, color = ReflexColors.TextSecondary)
            }
            ReflexPopupMenu(expanded = showDelivery, onDismissRequest = { showDelivery = false }) {
                ReflexPopupMenuItem(text = "Хүргэлт · ${Constants.DELIVERY_FEE.formatAsMoney()}", onClick = { onDeliverySelected(DeliveryOption.DELIVERY); showDelivery = false })
                ReflexPopupMenuItem(text = "Дэлгүүрээс авах", modifier = Modifier.testTag("cart-select-pickup"),
                    onClick = { onDeliverySelected(DeliveryOption.PICKUP); showDelivery = false })
            }
        }
        CouponSavingsRow(summary.displayCouponSavings)
        Spacer(Modifier.height(6.dp))
        CartTotal("Нийт", summary.displayTotal, true)
        Text("Худалдан авах", fontSize = 17.sp, color = ReflexColors.BackgroundPrimary, textAlign = TextAlign.Center,
            modifier = Modifier.padding(top = 23.dp).fillMaxWidth().background(ReflexColors.TextPrimary)
                .testTag("cart-checkout").reflexClickable(onClick = onCheckout).padding(vertical = 19.dp))
    }
}

@Composable
private fun CartTotal(label: String, amount: String, total: Boolean = false) {
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
        val color = if (total) ReflexColors.TextPrimary else ReflexColors.TextSecondary
        val size = if (total) 17.sp else 15.sp
        val weight = if (total) FontWeight.Bold else FontWeight.Normal
        Text(label, fontSize = size, fontWeight = weight, color = color)
        Text(amount, fontSize = size, fontWeight = weight, color = color)
    }
}
