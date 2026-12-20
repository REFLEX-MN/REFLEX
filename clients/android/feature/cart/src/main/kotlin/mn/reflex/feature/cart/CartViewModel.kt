package mn.reflex.feature.cart

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.runningFold
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import mn.reflex.core.common.AnalyticsTracker
import mn.reflex.core.data.local.UserPreferencesDataStore
import mn.reflex.core.domain.model.CartItem
import mn.reflex.core.domain.model.CartQuoteState
import mn.reflex.core.domain.model.CartSummary
import mn.reflex.core.domain.model.DeliveryOption
import mn.reflex.core.domain.repository.AuthRepository
import mn.reflex.core.domain.repository.CartRepository
import mn.reflex.core.domain.repository.CouponRepository
import mn.reflex.core.domain.repository.cartQuotes
import mn.reflex.core.domain.repository.ProductRepository
import javax.inject.Inject

data class CartUiState(
    val items: List<CartItem> = emptyList(),
    val summary: CartSummary = CartSummary(emptyList()),
    val deliveryOption: DeliveryOption = DeliveryOption.DELIVERY,
    val isLoading: Boolean = true
)

@HiltViewModel
class CartViewModel @Inject constructor(
    private val cartRepository: CartRepository,
    private val analyticsTracker: AnalyticsTracker,
    private val userPreferences: UserPreferencesDataStore,
    private val productRepository: ProductRepository,
    couponRepository: CouponRepository,
    authRepository: AuthRepository
) : ViewModel() {

    // Server price with coupons for this exact cart; the Купон line shows once it settles.
    private val quoteState = couponRepository.cartQuotes(
        userId = authRepository.currentUser.map { it?.id },
        items = cartRepository.cartItems,
        deliveryOption = userPreferences.checkoutDeliveryOption,
        retry = flowOf(0)
    ).runningFold(CartQuoteState()) { state, (key, settled) -> state.next(key, settled) }

    val uiState = combine(
        cartRepository.cartItems,
        userPreferences.checkoutDeliveryOption,
        productRepository.getProducts(),
        quoteState
    ) { items, delivery, products, quote ->
        val productsById = products.associateBy { it.id }
        CartUiState(
            // Refresh only display media; the saved line remains the checkout source.
            items = items.map { item ->
                val image = productsById[item.productId]?.mediaItemsFor(item.color)?.firstOrNull { !it.isVideo }
                item.copy(productImageUrl = image?.thumbnailUrl ?: image?.url ?: item.productImageUrl)
            },
            summary = CartSummary(items, delivery, quote.quote),
            deliveryOption = delivery,
            isLoading = false
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), CartUiState())

    init {
        viewModelScope.launch {
            if (cartRepository.cartItems.first().isNotEmpty()) {
                productRepository.refreshShopCatalog()
            }
        }
    }

    fun setDeliveryOption(option: DeliveryOption) {
        viewModelScope.launch { userPreferences.saveCheckoutDeliveryOption(option) }
    }

    fun updateQuantity(itemId: String, quantity: Int) {
        viewModelScope.launch { cartRepository.updateQuantity(itemId, quantity) }
    }

    fun removeItem(itemId: String) {
        viewModelScope.launch { cartRepository.removeItem(itemId) }
    }

    fun trackViewCart(items: List<CartItem>, summary: CartSummary) {
        analyticsTracker.trackEvent(
            "view_cart",
            mapOf(
                "value" to summary.total.toString(),
                "currency" to "MNT",
                "items_count" to items.sumOf { it.quantity }.toString()
            )
        )
    }

    fun trackScreen() {
        analyticsTracker.trackEvent(
            "screen_view",
            mapOf(
                "screen_name" to "Cart",
                "screen_class" to "Cart"
            )
        )
    }

    fun trackRemoveFromCart(item: CartItem) {
        analyticsTracker.trackEvent(
            "remove_from_cart",
            mapOf(
                "item_id" to item.productId,
                "item_name" to item.productName,
                "item_variant" to item.size.rawValue,
                "quantity" to item.quantity.toString(),
                "currency" to "MNT"
            )
        )
    }

    fun clearCart() {
        viewModelScope.launch { cartRepository.clearCart() }
    }
}
