package mn.reflex.feature.home

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import java.time.Clock
import javax.inject.Inject
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import mn.reflex.core.common.AnalyticsTracker
import mn.reflex.core.common.Constants
import mn.reflex.core.common.DefaultDispatcher
import mn.reflex.core.domain.model.CartItem
import mn.reflex.core.domain.model.Category
import mn.reflex.core.domain.model.Coupon
import mn.reflex.core.domain.model.HomeCampaign
import mn.reflex.core.domain.model.HomeLive
import mn.reflex.core.domain.model.HomeTakeover
import mn.reflex.core.domain.model.Order
import mn.reflex.core.domain.model.OrderStatus
import mn.reflex.core.domain.model.PaymentStatus
import mn.reflex.core.domain.model.Product
import mn.reflex.core.domain.model.ProductSize
import mn.reflex.core.domain.model.StockAlert
import mn.reflex.core.domain.model.StockAlertStatus
import mn.reflex.core.domain.model.offered
import mn.reflex.core.domain.model.promoNote
import mn.reflex.core.domain.repository.AuthRepository
import mn.reflex.core.domain.repository.CartRepository
import mn.reflex.core.domain.repository.ClaimOutcome
import mn.reflex.core.domain.repository.CouponRepository
import mn.reflex.core.domain.repository.FavoritesRepository
import mn.reflex.core.domain.repository.OrderRepository
import mn.reflex.core.domain.repository.ProductRepository
import mn.reflex.core.domain.repository.StockAlertRepository
import mn.reflex.core.domain.repository.claimOutcome

/**
 * A1 "Marketplace classic" home, top to bottom: promo strip, state cards
 * (live, takeover, active order, restock), round category icons, coupon
 * cards, flash sale, campaign cover, then the endless "Танд зориулсан" feed.
 */
data class HomeUiState(
    val takeover: HomeTakeover? = null,
    val live: HomeLive? = null,
    val activeOrder: HomeActiveOrder? = null,
    val restock: HomeRestockNotice? = null,
    val campaign: HomeCampaign? = null,
    val categoryTabs: List<HomeCategoryTab> = listOf(HomeCategoryTab(Category.ALL_ID, "Бүгд")),
    val selectedTabId: String = Category.ALL_ID,
    val categoryCircles: List<HomeCategoryCircle> = emptyList(),
    val deliveryFee: Long = Constants.DELIVERY_FEE,
    /** Claimed or claimable coupons; empty hides the cards (and the strip note). */
    val coupons: List<Coupon> = emptyList(),
    val couponNote: String? = null,
    /** Products with a future sale end, soonest first; empty hides the flash rail. */
    val flashProducts: List<Product> = emptyList(),
    val flashEndsAtMillis: Long? = null,
    val feed: List<Product> = emptyList(),
    val canLoadMoreFeed: Boolean = false,
    val favoriteIds: Set<String> = emptySet(),
    val isLoading: Boolean = true
)

/** Compact order card data: the user's newest order that is still in flight. */
data class HomeActiveOrder(
    val orderId: String,
    val shortId: String,
    val statusLine: String
)

/** A backend-triggered stock alert (size restocked recently): the "Ирлээ" card. */
data class HomeRestockNotice(
    val productId: String,
    val productName: String,
    val sizeLabel: String
)

/** One-off things the home screen shows: a toast, or the sign-in screen for a coupon. */
sealed interface HomeEvent {
    data class Toast(val message: String, val success: Boolean) : HomeEvent
    data object SignIn : HomeEvent
}

@OptIn(ExperimentalCoroutinesApi::class)
@HiltViewModel
class HomeViewModel @Inject constructor(
    private val productRepository: ProductRepository,
    private val favoritesRepository: FavoritesRepository,
    private val orderRepository: OrderRepository,
    private val stockAlertRepository: StockAlertRepository,
    private val cartRepository: CartRepository,
    private val couponRepository: CouponRepository,
    authRepository: AuthRepository,
    private val analyticsTracker: AnalyticsTracker,
    @DefaultDispatcher defaultDispatcher: CoroutineDispatcher,
    private val clock: Clock
) : ViewModel() {

    private val resolvedHomeCatalog = productRepository.getHomeCatalog()
    private val catalogProducts = productRepository.getProducts()
    private val isHomeLoading = MutableStateFlow(true)
    private val selectedTab = MutableStateFlow(Category.ALL_ID)
    private val feedLimit = MutableStateFlow(FEED_PAGE_SIZE)
    /**
     * Bumped at the next time boundary (a coupon starts or ends, a flash sale
     * ends) and on resume. Blocks read [clock] itself, so a fresh coupon list
     * is judged against the current time, not the last tick.
     */
    private val timeTick = MutableStateFlow(0)

    private val _events = MutableSharedFlow<HomeEvent>(extraBufferCapacity = 4)
    val events: SharedFlow<HomeEvent> = _events.asSharedFlow()

    // Stock alerts (armed + recently triggered), fetched once per signed-in
    // session; empty when logged out.
    private val stockAlerts = MutableStateFlow<List<StockAlert>>(emptyList())

    // Personal picks that lead the feed: similar products for the latest
    // order item or a saved product. Empty when there is no seed.
    private val similarProducts = MutableStateFlow<List<Product>>(emptyList())
    private var similarProductsSeedId: String? = null

    private val userOrders = authRepository.currentUser.flatMapLatest { user ->
        if (user == null) {
            flowOf(emptyList())
        } else {
            // Fail soft like OrderLookup: a permission-denied while home is
            // subscribed (sign-out, token expiry) just drops the order card.
            orderRepository.getOrdersByUser(user.id).catch { emit(emptyList()) }
        }
    }

    private val pool = combine(resolvedHomeCatalog, catalogProducts, ::homeProductPool)
        .flowOn(defaultDispatcher)

    private val statusCards = combine(resolvedHomeCatalog, catalogProducts, userOrders, stockAlerts) { home, catalog, orders, alerts ->
        HomeUiState(
            // A cached takeover whose end time has passed renders normal home.
            takeover = home?.takeover?.takeIf { !it.hasEnded(clock.millis()) },
            activeOrder = orders.activeOrderCard(),
            restock = restockNotice(alerts, catalog.ifEmpty { home?.allProducts.orEmpty() }),
            campaign = home?.campaign,
            live = home?.live,
            isLoading = home == null
        )
    }

    private val shopBlocks = combine(
        combine(pool, resolvedHomeCatalog) { products, home -> products to home },
        productRepository.getCategories(),
        couponRepository.coupons,
        timeTick
    ) { (products, home), categories, coupons, _ ->
        val now = clock.millis()
        val allCategories = categories.ifEmpty { home?.categories.orEmpty() }
        val flash = flashSaleProducts(products, now)
        ShopBlocks(
            tabs = homeCategoryTabs(allCategories, hasNewArrivals = home?.newArrivals?.isNotEmpty() == true),
            circles = homeCategoryCircles(allCategories, products),
            coupons = coupons.offered(now),
            couponNote = coupons.promoNote(now),
            flashProducts = flash.map { it.first },
            flashEndsAtMillis = flash.firstOrNull()?.second,
            nextChangeAtMillis = nextTimeBoundary(coupons, flash.firstOrNull()?.second, now)
        )
    }.flowOn(defaultDispatcher)

    private val feed = combine(pool, similarProducts, catalogProducts, selectedTab, feedLimit) { products, personal, catalog, tab, limit ->
        val all = homeFeed(products, personal.take(PERSONAL_LIMIT), catalog, tab)
        all.take(limit) to (all.size > limit)
    }.flowOn(defaultDispatcher)

    val uiState = combine(statusCards, shopBlocks, feed, selectedTab, combine(isHomeLoading, favoritesRepository.favoriteIds, ::Pair)) {
            cards, blocks, (feedProducts, more), tab, (loading, favorites) ->
        cards.copy(
            categoryTabs = blocks.tabs,
            selectedTabId = tab,
            categoryCircles = blocks.circles,
            coupons = blocks.coupons,
            couponNote = blocks.couponNote,
            flashProducts = blocks.flashProducts,
            flashEndsAtMillis = blocks.flashEndsAtMillis,
            feed = feedProducts,
            canLoadMoreFeed = more,
            favoriteIds = favorites,
            isLoading = cards.isLoading && loading
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), HomeUiState())

    /** Photos to prefetch; changes only when a new home payload lands (disk or network). */
    val imagePrefetch = resolvedHomeCatalog
        .map { catalog -> catalog?.let(::homeImagePrefetch) }
        .distinctUntilChanged()
        .flowOn(defaultDispatcher)
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), null)

    init {
        viewModelScope.launch {
            // /v1/catalog/home first (fast); the full catalog after it feeds the endless grid.
            productRepository.fetchHomeCatalog()
            isHomeLoading.value = false
            productRepository.refreshShopCatalog()
        }
        viewModelScope.launch {
            // Alerts require auth; logged-out (or failing) sessions simply show no card.
            // Claim status belongs to the signed-in customer, so coupons reload per account.
            authRepository.currentUser.map { it?.id }.distinctUntilChanged().collectLatest { userId ->
                launch { couponRepository.refresh() }
                stockAlerts.value = if (userId == null) {
                    emptyList()
                } else {
                    runCatching { stockAlertRepository.fetchAlerts() }.getOrDefault(emptyList())
                }
            }
        }
        viewModelScope.launch {
            // One delayed tick at the next boundary, no polling: an ended
            // coupon loses its Авах, a started one appears, an ended sale
            // leaves the flash rail. Each tick recomputes the next boundary.
            shopBlocks.map { it.nextChangeAtMillis }.collectLatest { boundary ->
                boundary ?: return@collectLatest
                delay((boundary - clock.millis()).coerceAtLeast(0))
                timeTick.update { it + 1 }
            }
        }
        viewModelScope.launch {
            // Recommendation seed: the most recent order item, else a favorite.
            combine(favoritesRepository.favoriteIds, userOrders) { favorites, orders ->
                orders.filterNot { it.isArchived }.maxByOrNull { it.createdAt }?.items?.firstOrNull()?.productId
                    ?: favorites.firstOrNull()
            }.collectLatest { seedId ->
                if (seedId == null) {
                    similarProductsSeedId = null
                    similarProducts.value = emptyList()
                    return@collectLatest
                }
                if (seedId == similarProductsSeedId) return@collectLatest
                similarProductsSeedId = seedId
                similarProducts.value =
                    runCatching { productRepository.getSimilarProducts(seedId) }.getOrDefault(emptyList())
            }
        }
    }

    fun selectTab(tabId: String) {
        selectedTab.value = tabId
        feedLimit.value = FEED_PAGE_SIZE
    }

    /** The last feed row came on screen: show the next page. */
    fun loadMoreFeed() {
        if (uiState.value.canLoadMoreFeed) feedLimit.update { it + FEED_PAGE_SIZE }
    }

    /** Home came back to the front: catch ended sales and a fresh coupon list. */
    fun onResume() {
        timeTick.update { it + 1 }
        viewModelScope.launch { couponRepository.refresh() }
    }

    fun claimCoupon(coupon: Coupon) {
        viewModelScope.launch {
            when (val outcome = couponRepository.claimOutcome(coupon)) {
                ClaimOutcome.Claimed -> _events.emit(HomeEvent.Toast("Купон авлаа", success = true))
                ClaimOutcome.SignInRequired -> _events.emit(HomeEvent.SignIn)
                ClaimOutcome.Dropped -> Unit
                is ClaimOutcome.Failed -> _events.emit(HomeEvent.Toast(outcome.message, success = false))
            }
        }
    }

    /** The "+" sheet's Сагслах: same cart line as the product page builds. */
    fun quickAdd(product: Product, size: ProductSize, color: String?) {
        if (product.variants.firstOrNull { it.size == size }?.isInStock != true) return
        val image = product.mediaItemsFor(color).firstOrNull { !it.isVideo } ?: product.primaryImage
        viewModelScope.launch {
            cartRepository.addItem(
                CartItem(
                    productId = product.id,
                    productName = product.name,
                    productImageUrl = image?.thumbnailUrl ?: image?.url,
                    size = size,
                    color = color ?: product.colors.firstOrNull(),
                    unitPrice = product.effectivePrice,
                    preorder = product.preorder,
                    originalUnitPrice = product.price.takeIf { product.hasDiscount }
                )
            )
            analyticsTracker.trackEvent(
                "add_to_cart",
                mapOf(
                    "item_id" to product.id,
                    "item_name" to product.name,
                    "item_variant" to size.rawValue,
                    "price" to product.effectivePrice.toString(),
                    "currency" to "MNT",
                    "quantity" to "1"
                )
            )
            _events.emit(HomeEvent.Toast("Сагсанд нэмлээ", success = true))
        }
    }

    fun toggleFavorite(productId: String) {
        viewModelScope.launch { favoritesRepository.toggleFavorite(productId) }
    }

    fun trackHomeAppeared() {
        analyticsTracker.trackEvent(
            "screen_view",
            mapOf(
                "screen_name" to "Home",
                "screen_class" to "Home"
            )
        )
        analyticsTracker.trackEvent("app_open")
    }

    private fun List<Order>.activeOrderCard(): HomeActiveOrder? {
        val active = filter {
            !it.isCompleted && !it.isCancelled && !it.isArchived &&
                // An abandoned checkout keeps status "pending" while its payment
                // is dead; those orders never pin the card.
                it.paymentStatus !in DEAD_PAYMENT_STATUSES
        }
            .maxByOrNull { it.createdAt }
            ?: return null
        return HomeActiveOrder(
            orderId = active.id,
            shortId = active.shortId,
            statusLine = active.status.homeStatusLine()
        )
    }

    /**
     * The "Ирлээ" card comes straight from backend-triggered alerts (most
     * recent triggeredAt first); armed alerts never show it. Alerts whose
     * product is missing from the catalog are skipped.
     */
    private fun restockNotice(alerts: List<StockAlert>, products: List<Product>): HomeRestockNotice? {
        val triggered = alerts
            .filter { it.status == StockAlertStatus.TRIGGERED }
            .sortedByDescending { it.triggeredAtMillis ?: Long.MIN_VALUE }
        for (alert in triggered) {
            val product = products.firstOrNull { it.id == alert.productId } ?: continue
            return HomeRestockNotice(
                productId = product.id,
                productName = product.name,
                sizeLabel = alert.size.displayName
            )
        }
        return null
    }

    private fun HomeTakeover.hasEnded(nowMillis: Long): Boolean {
        val endsAt = endsAtMillis ?: return false
        return endsAt <= nowMillis
    }

    private fun OrderStatus.homeStatusLine(): String = when (this) {
        OrderStatus.PENDING -> "Хүлээгдэж байна"
        OrderStatus.CONFIRMED -> "Баталгаажсан"
        OrderStatus.PROCESSING -> "Бэлтгэж байна"
        OrderStatus.SHIPPED -> "Хүргэлтэнд гарсан"
        OrderStatus.DELIVERED -> "Хүргэгдсэн"
        OrderStatus.CANCELLED -> "Цуцлагдсан"
    }

    private data class ShopBlocks(
        val tabs: List<HomeCategoryTab>,
        val circles: List<HomeCategoryCircle>,
        val coupons: List<Coupon>,
        val couponNote: String?,
        val flashProducts: List<Product>,
        val flashEndsAtMillis: Long?,
        val nextChangeAtMillis: Long?
    )

    private companion object {
        const val FEED_PAGE_SIZE = 20
        const val PERSONAL_LIMIT = 10

        // Payment states that mean a checkout is dead even while the order
        // status itself is still "pending".
        val DEAD_PAYMENT_STATUSES = setOf(
            PaymentStatus.EXPIRED,
            PaymentStatus.FAILED,
            PaymentStatus.REFUNDED
        )
    }
}
