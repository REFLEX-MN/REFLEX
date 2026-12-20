package mn.reflex.feature.home

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import java.time.Clock
import java.time.Instant
import java.time.ZoneId
import java.time.ZoneOffset
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import mn.reflex.core.common.AnalyticsTracker
import mn.reflex.core.domain.model.Campaign
import io.mockk.every
import io.mockk.mockk
import mn.reflex.core.domain.model.Category
import mn.reflex.core.domain.model.Coupon
import mn.reflex.core.domain.model.CouponClaimStatus
import mn.reflex.core.domain.model.CouponType
import mn.reflex.core.domain.repository.CouponRepository
import mn.reflex.core.domain.model.DeliveryOption
import mn.reflex.core.domain.model.HomeCampaign
import mn.reflex.core.domain.model.HomeCatalog
import mn.reflex.core.domain.model.HomeSettings
import mn.reflex.core.domain.model.HomeTakeover
import mn.reflex.core.domain.model.Order
import mn.reflex.core.domain.model.OrderItem
import mn.reflex.core.domain.model.OrderStatus
import mn.reflex.core.domain.model.OrderTimeline
import mn.reflex.core.domain.model.PaymentStatus
import mn.reflex.core.domain.model.Product
import mn.reflex.core.domain.model.ProductImage
import mn.reflex.core.domain.model.ProductSize
import mn.reflex.core.domain.model.StockAlert
import mn.reflex.core.domain.model.StockAlertStatus
import mn.reflex.core.domain.model.User
import mn.reflex.core.domain.repository.AuthRepository
import mn.reflex.core.domain.repository.FavoritesRepository
import mn.reflex.core.domain.repository.OrderRepository
import mn.reflex.core.domain.repository.ProductRepository
import mn.reflex.core.domain.repository.StockAlertRepository
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class HomeViewModelTest {

    private val dispatcher = StandardTestDispatcher()

    @Before
    fun setUp() {
        Dispatchers.setMain(dispatcher)
    }

    @After
    fun tearDown() {
        Dispatchers.resetMain()
    }

    @Test
    fun `takeover and campaign pass through from the resolved home catalog`() = runTest(dispatcher) {
        val takeover = HomeTakeover(title = "MIDNIGHT DROP", imageUrl = "https://cdn.example.invalid/t.jpg")
        val campaign = HomeCampaign(title = "RETRO RUNNERS", imageUrl = "https://cdn.example.invalid/c.jpg")
        val viewModel = viewModel(
            productRepository = FakeProductRepository(
                homeCatalog = HomeCatalog(campaign = campaign, takeover = takeover)
            )
        )

        val state = collectState(viewModel)

        assertEquals(takeover, state().takeover)
        assertEquals(campaign, state().campaign)
        assertEquals(false, state().isLoading)
    }

    @Test
    fun `video covers surface their videoUrl while image-only covers stay null`() = runTest(dispatcher) {
        val campaign = HomeCampaign(
            title = "RETRO RUNNERS",
            imageUrl = "https://cdn.example.invalid/c.jpg",
            videoUrl = "https://cdn.example.invalid/c.mp4"
        )
        val takeover = HomeTakeover(
            title = "MIDNIGHT DROP",
            imageUrl = "https://cdn.example.invalid/t.jpg",
            videoUrl = "https://cdn.example.invalid/t.mp4"
        )
        val viewModel = viewModel(
            productRepository = FakeProductRepository(
                homeCatalog = HomeCatalog(campaign = campaign, takeover = takeover)
            )
        )

        val state = collectState(viewModel)

        assertEquals("https://cdn.example.invalid/c.mp4", state().campaign?.videoUrl)
        assertEquals("https://cdn.example.invalid/t.mp4", state().takeover?.videoUrl)

        val imageOnly = viewModel(
            productRepository = FakeProductRepository(
                homeCatalog = HomeCatalog(
                    campaign = campaign.copy(videoUrl = null),
                    takeover = takeover.copy(videoUrl = null)
                )
            )
        )

        val imageOnlyState = collectState(imageOnly)

        assertNull(imageOnlyState().campaign?.videoUrl)
        assertNull(imageOnlyState().takeover?.videoUrl)
    }

    @Test
    fun `prefetch picks rail thumbnails once and the cover image`() = runTest(dispatcher) {
        val coat = product("coat").copy(
            images = listOf(ProductImage(url = "https://cdn/1200/coat.jpg", thumbnailUrl = "https://cdn/600/coat.jpg"))
        )
        val boots = product("boots").copy(images = listOf(ProductImage(url = "https://cdn/1200/boots.jpg")))
        val viewModel = viewModel(
            productRepository = FakeProductRepository(
                homeCatalog = HomeCatalog(
                    campaign = HomeCampaign(title = "ШИНЭ ЦУГЛУУЛГА", imageUrl = "https://cdn/1200/cover.jpg"),
                    featuredProducts = listOf(coat),
                    newArrivals = listOf(coat, boots)
                )
            )
        )
        backgroundScope.launch { viewModel.imagePrefetch.collect {} }
        advanceUntilIdle()

        val prefetch = viewModel.imagePrefetch.value
        assertEquals(listOf("https://cdn/600/coat.jpg", "https://cdn/1200/boots.jpg"), prefetch?.thumbnails)
        assertEquals(listOf("https://cdn/1200/cover.jpg"), prefetch?.covers)
    }

    @Test
    fun `campaign and takeover are hidden when the payload omits them`() = runTest(dispatcher) {
        val viewModel = viewModel(
            productRepository = FakeProductRepository(homeCatalog = HomeCatalog())
        )

        val state = collectState(viewModel)

        assertNull(state().takeover)
        assertNull(state().campaign)
    }

    @Test
    fun `expired takeover renders normal home`() = runTest(dispatcher) {
        val takeover = HomeTakeover(
            title = "OVER",
            imageUrl = "https://cdn.example.invalid/t.jpg",
            endsAtMillis = 1_000L // long past
        )
        val viewModel = viewModel(
            productRepository = FakeProductRepository(homeCatalog = HomeCatalog(takeover = takeover))
        )

        val state = collectState(viewModel)

        assertNull(state().takeover)
    }

    @Test
    fun `takeover with a future end time still shows`() = runTest(dispatcher) {
        val takeover = HomeTakeover(
            title = "LIVE",
            imageUrl = "https://cdn.example.invalid/t.jpg",
            endsAtMillis = clock.millis() + 86_400_000L
        )
        val viewModel = viewModel(
            productRepository = FakeProductRepository(homeCatalog = HomeCatalog(takeover = takeover))
        )

        val state = collectState(viewModel)

        assertEquals(takeover, state().takeover)
    }

    @Test
    fun `active order card shows the newest in-flight order only`() = runTest(dispatcher) {
        val viewModel = viewModel(
            orderRepository = FakeOrderRepository(
                listOf(
                    order(id = "delivered-1", status = OrderStatus.DELIVERED, createdAt = 300),
                    order(id = "shipped-1", status = OrderStatus.SHIPPED, createdAt = 200),
                    order(id = "pending-old", status = OrderStatus.PENDING, createdAt = 100),
                    order(id = "cancelled-1", status = OrderStatus.CANCELLED, createdAt = 400)
                )
            )
        )

        val state = collectState(viewModel)

        val active = requireNotNull(state().activeOrder)
        assertEquals("shipped-1", active.orderId)
        assertEquals("Хүргэлтэнд гарсан", active.statusLine)
    }

    @Test
    fun `pending order with a dead payment never pins the card`() = runTest(dispatcher) {
        val viewModel = viewModel(
            orderRepository = FakeOrderRepository(
                listOf(
                    // Abandoned QPay checkout: order stays "pending" forever.
                    order(
                        id = "expired-payment",
                        status = OrderStatus.PENDING,
                        createdAt = 300,
                        paymentStatus = PaymentStatus.EXPIRED
                    ),
                    order(
                        id = "failed-payment",
                        status = OrderStatus.PENDING,
                        createdAt = 200,
                        paymentStatus = PaymentStatus.FAILED
                    ),
                    order(
                        id = "awaiting-payment",
                        status = OrderStatus.PENDING,
                        createdAt = 100,
                        paymentStatus = PaymentStatus.AWAITING_PAYMENT
                    )
                )
            )
        )

        val state = collectState(viewModel)

        // The live (awaiting) checkout still shows; dead ones are skipped.
        assertEquals("awaiting-payment", requireNotNull(state().activeOrder).orderId)
    }

    @Test
    fun `orders stream failure drops the card instead of crashing`() = runTest(dispatcher) {
        val viewModel = viewModel(
            orderRepository = FakeOrderRepository(
                failure = SecurityException("PERMISSION_DENIED")
            )
        )

        val state = collectState(viewModel)

        assertNull(state().activeOrder)
        assertEquals(false, state().isLoading)
    }

    @Test
    fun `no active order card when every order is terminal`() = runTest(dispatcher) {
        val viewModel = viewModel(
            orderRepository = FakeOrderRepository(
                listOf(
                    order(id = "delivered-1", status = OrderStatus.DELIVERED, createdAt = 1),
                    order(id = "cancelled-1", status = OrderStatus.CANCELLED, createdAt = 2)
                )
            )
        )

        val state = collectState(viewModel)

        assertNull(state().activeOrder)
    }

    @Test
    fun `restock card derives from the most recently triggered alert`() = runTest(dispatcher) {
        val viewModel = viewModel(
            productRepository = FakeProductRepository(
                products = listOf(product(id = "sneaker"), product(id = "boot"))
            ),
            stockAlertRepository = FakeStockAlertRepository(
                listOf(
                    StockAlert(
                        productId = "sneaker",
                        size = ProductSize.M,
                        status = StockAlertStatus.TRIGGERED,
                        triggeredAtMillis = 1_000L
                    ),
                    StockAlert(
                        productId = "boot",
                        size = ProductSize.L,
                        status = StockAlertStatus.TRIGGERED,
                        triggeredAtMillis = 2_000L
                    )
                )
            )
        )

        val state = collectState(viewModel)

        val notice = requireNotNull(state().restock)
        assertEquals("boot", notice.productId)
        assertEquals(ProductSize.L.displayName, notice.sizeLabel)
    }

    @Test
    fun `armed alerts never show the restock card even when the size is in stock`() = runTest(dispatcher) {
        val inStock = product(id = "sneaker", stock = mapOf(ProductSize.M to 3))
        val viewModel = viewModel(
            productRepository = FakeProductRepository(products = listOf(inStock)),
            stockAlertRepository = FakeStockAlertRepository(
                listOf(StockAlert(productId = "sneaker", size = ProductSize.M))
            )
        )

        val state = collectState(viewModel)

        assertNull(state().restock)
    }

    @Test
    fun `triggered alert for a product missing from the catalog is skipped`() = runTest(dispatcher) {
        val viewModel = viewModel(
            stockAlertRepository = FakeStockAlertRepository(
                listOf(
                    StockAlert(
                        productId = "ghost",
                        size = ProductSize.M,
                        status = StockAlertStatus.TRIGGERED,
                        triggeredAtMillis = 1_000L
                    )
                )
            )
        )

        val state = collectState(viewModel)

        assertNull(state().restock)
    }

    @Test
    fun `feed keeps the curated home order, then the rest of the catalog`() = runTest(dispatcher) {
        val older = product(id = "older", createdAt = 100)
        val newest = product(id = "newest", createdAt = 300)
        val middle = product(id = "middle", createdAt = 200)
        val viewModel = viewModel(
            productRepository = FakeProductRepository(homeCatalog = HomeCatalog(newArrivals = listOf(middle, older)), products = listOf(older, newest, middle))
        )

        val state = collectState(viewModel)

        assertEquals(listOf("middle", "older", "newest"), state().feed.map { it.id })
    }

    @Test
    fun `personal picks for the most recent favorite lead the feed`() = runTest(dispatcher) {
        val similar = listOf(product(id = "similar-1"), product(id = "similar-2"))
        val viewModel = viewModel(
            productRepository = FakeProductRepository(
                products = listOf(product(id = "fav-seed")),
                similarProducts = mapOf("fav-seed" to similar)
            ),
            favoritesRepository = FakeFavoritesRepository(setOf("fav-seed"))
        )

        val state = collectState(viewModel)

        assertEquals(listOf("similar-1", "similar-2", "fav-seed"), state().feed.map { it.id })
    }

    @Test
    fun `flash rail shows only sales that end in the future, soonest first`() = runTest(dispatcher) {
        val now = clock.millis()
        val later = product(id = "later").copy(salePrice = 5_000, saleEndsAtMillis = now + 7_200_000)
        val sooner = product(id = "sooner").copy(salePrice = 5_000, saleEndsAtMillis = now + 3_600_000)
        val ended = product(id = "ended").copy(salePrice = 5_000, saleEndsAtMillis = now - 1_000)
        val noEnd = product(id = "no-end").copy(salePrice = 5_000)
        val viewModel = viewModel(productRepository = FakeProductRepository(products = listOf(later, ended, noEnd, sooner)))

        val state = collectState(viewModel)

        assertEquals(listOf("sooner", "later"), state().flashProducts.map { it.id })
        assertEquals(sooner.saleEndsAtMillis, state().flashEndsAtMillis)
    }

    @Test
    fun `no future sale end hides the flash rail`() = runTest(dispatcher) {
        val viewModel = viewModel(productRepository = FakeProductRepository(products = listOf(product(id = "plain").copy(salePrice = 5_000))))

        val state = collectState(viewModel)

        assertEquals(emptyList<Product>(), state().flashProducts)
        assertNull(state().flashEndsAtMillis)
    }

    @Test
    fun `new tab filters the feed and the all tab brings everything back`() = runTest(dispatcher) {
        val fresh = product(id = "fresh", isNewArrival = true)
        val viewModel = viewModel(
            productRepository = FakeProductRepository(homeCatalog = HomeCatalog(newArrivals = listOf(fresh)), products = listOf(product(id = "old"), fresh))
        )
        val state = collectState(viewModel)
        assertEquals(listOf("all", "new-arrivals"), state().categoryTabs.map { it.id })

        viewModel.selectTab(Category.NEW_ARRIVALS_ID)
        advanceUntilIdle()
        assertEquals(listOf("fresh"), state().feed.map { it.id })

        viewModel.selectTab(Category.ALL_ID)
        advanceUntilIdle()
        assertEquals(listOf("fresh", "old"), state().feed.map { it.id })
    }

    @Test
    fun `coupon cards and the strip note come from the offered coupons`() = runTest(dispatcher) {
        val coupons = MutableStateFlow(
            listOf(
                Coupon(id = "big", title = "Big", type = CouponType.AMOUNT_OFF, amount = 10_000, minSubtotal = 150_000),
                Coupon(id = "ship", title = "Ship", type = CouponType.FREE_DELIVERY, claimStatus = CouponClaimStatus.CLAIMED),
                Coupon(id = "small", title = "Small", type = CouponType.AMOUNT_OFF, amount = 5_000, minSubtotal = 50_000),
                Coupon(id = "spent", title = "Spent", type = CouponType.AMOUNT_OFF, amount = 1_000, claimStatus = CouponClaimStatus.USED)
            )
        )
        val viewModel = viewModel(couponRepository = mockk(relaxed = true) { every { this@mockk.coupons } returns coupons })

        val state = collectState(viewModel)

        assertEquals(listOf("small", "big", "ship"), state().coupons.map { it.id })
        assertEquals("Купон -10,000₮", state().couponNote)
    }

    @Test
    fun `coupon cards follow coupon windows while home stays open`() = runTest(dispatcher) {
        val base = clock.millis()
        val coupons = MutableStateFlow(
            listOf(
                Coupon(id = "ending", title = "Ending", type = CouponType.AMOUNT_OFF, amount = 5_000, minSubtotal = 50_000, endsAtMillis = base + 60_000),
                Coupon(id = "later", title = "Later", type = CouponType.AMOUNT_OFF, amount = 9_000, minSubtotal = 90_000, startsAtMillis = base + 120_000)
            )
        )
        val viewModel = viewModel(couponRepository = mockk(relaxed = true) { every { this@mockk.coupons } returns coupons })
        val state = collectState(viewModel)
        assertEquals(listOf("ending"), state().coupons.map { it.id })

        // One tick at each boundary, no resume needed.
        advanceTimeBy(60_001)
        runCurrent()
        assertEquals(emptyList<String>(), state().coupons.map { it.id })
        assertNull(state().couponNote)

        advanceTimeBy(60_000)
        runCurrent()
        assertEquals(listOf("later"), state().coupons.map { it.id })
        assertEquals("Купон -9,000₮", state().couponNote)
    }

    @Test
    fun `a fresh coupon list is judged against the current time`() = runTest(dispatcher) {
        val coupons = MutableStateFlow(emptyList<Coupon>())
        val viewModel = viewModel(couponRepository = mockk(relaxed = true) { every { this@mockk.coupons } returns coupons })
        val state = collectState(viewModel)

        // Ten minutes pass with nothing scheduled, then a refresh lands.
        advanceTimeBy(600_000)
        val now = clock.millis()
        coupons.value = listOf(
            Coupon(id = "started", title = "Started", type = CouponType.FREE_DELIVERY, startsAtMillis = now - 60_000),
            Coupon(id = "ended", title = "Ended", type = CouponType.AMOUNT_OFF, amount = 5_000, minSubtotal = 50_000, endsAtMillis = now - 1)
        )
        runCurrent()

        assertEquals(listOf("started"), state().coupons.map { it.id })
    }

    // Test wiring ---------------------------------------------------------

    /** Wall clock that moves with the test scheduler's virtual time. */
    private val clock = object : Clock() {
        private val base = 1_800_000_000_000L
        override fun millis(): Long = base + dispatcher.scheduler.currentTime
        override fun instant(): Instant = Instant.ofEpochMilli(millis())
        override fun getZone(): ZoneId = ZoneOffset.UTC
        override fun withZone(zone: ZoneId): Clock = this
    }

    private lateinit var fakeProducts: FakeProductRepository

    private fun viewModel(
        productRepository: FakeProductRepository = FakeProductRepository(),
        favoritesRepository: FavoritesRepository = FakeFavoritesRepository(),
        orderRepository: OrderRepository = FakeOrderRepository(),
        stockAlertRepository: StockAlertRepository = FakeStockAlertRepository(),
        couponRepository: CouponRepository = mockk(relaxed = true) { every { coupons } returns MutableStateFlow(emptyList()) }
    ): HomeViewModel {
        fakeProducts = productRepository
        return HomeViewModel(
            productRepository = productRepository,
            favoritesRepository = favoritesRepository,
            orderRepository = orderRepository,
            stockAlertRepository = stockAlertRepository,
            authRepository = FakeAuthRepository(),
            cartRepository = mockk(relaxed = true),
            couponRepository = couponRepository,
            analyticsTracker = FakeAnalyticsTracker(),
            defaultDispatcher = dispatcher,
            clock = clock
        )
    }

    private fun TestScope.collectState(viewModel: HomeViewModel): () -> HomeUiState {
        // backgroundScope collectors are cancelled automatically at test end.
        backgroundScope.launch { viewModel.uiState.collect {} }
        // runCurrent, not advanceUntilIdle: the clock follows virtual time, so
        // draining the queue would jump to every scheduled time boundary.
        runCurrent()
        return { viewModel.uiState.value }
    }

    private fun product(
        id: String,
        createdAt: Long = 0L,
        stock: Map<ProductSize, Int>? = null,
        isNewArrival: Boolean = false
    ): Product = Product(
        id = id,
        name = id,
        description = "",
        price = 10_000L,
        stock = stock,
        isNewArrival = isNewArrival,
        createdAt = createdAt
    )

    private fun order(
        id: String,
        status: OrderStatus,
        createdAt: Long,
        paymentStatus: PaymentStatus = PaymentStatus.PAID
    ): Order = Order(
        id = id,
        userId = "user-1",
        phone = "99112233",
        items = listOf(
            OrderItem(
                productId = "item-of-$id",
                productName = "Item",
                productImageUrl = null,
                size = ProductSize.M,
                unitPrice = 10_000L,
                quantity = 1
            )
        ),
        deliveryOption = DeliveryOption.DELIVERY,
        subtotal = 10_000L,
        deliveryFee = 6_000L,
        total = 16_000L,
        status = status,
        paymentStatus = paymentStatus,
        createdAt = createdAt,
        updatedAt = createdAt
    )
}

internal class FakeProductRepository(
    products: List<Product> = emptyList(),
    private val homeCatalog: HomeCatalog? = HomeCatalog(),
    private val similarProducts: Map<String, List<Product>> = emptyMap()
) : ProductRepository {
    private val productsFlow = MutableStateFlow(products)
    private val homeCatalogFlow = MutableStateFlow<HomeCatalog?>(null)

    fun updateProducts(products: List<Product>) {
        productsFlow.value = products
    }

    override fun getHomeCatalog(): Flow<HomeCatalog?> = homeCatalogFlow
    override fun getProducts(): Flow<List<Product>> = productsFlow
    override fun getCategories(): Flow<List<Category>> = MutableStateFlow(emptyList())
    override fun getCampaigns(): Flow<List<Campaign>> = MutableStateFlow(emptyList())
    override fun getHomeSettings(): Flow<HomeSettings> = MutableStateFlow(HomeSettings())
    override suspend fun fetchHomeCatalog(force: Boolean): HomeCatalog? {
        homeCatalogFlow.value = homeCatalog
        return homeCatalog
    }
    override suspend fun getProduct(id: String): Product? = productsFlow.value.firstOrNull { it.id == id }
    override suspend fun getSimilarProducts(productId: String): List<Product> =
        similarProducts[productId].orEmpty()
    override suspend fun searchProducts(query: String): List<Product> = emptyList()
    override suspend fun getProductsByCategory(categoryId: String): List<Product> = emptyList()
}

internal class FakeFavoritesRepository(
    favorites: Set<String> = emptySet()
) : FavoritesRepository {
    override val favoriteIds = MutableStateFlow(favorites)
    override suspend fun toggleFavorite(productId: String) = Unit
    override suspend fun isFavorite(productId: String): Boolean = false
    override suspend fun retainValidFavorites(validProductIds: Set<String>) = Unit
    override suspend fun clearFavorites() = Unit
}

private class FakeOrderRepository(
    private val orders: List<Order> = emptyList(),
    private val failure: Throwable? = null
) : OrderRepository {
    override fun getOrdersByUser(userId: String): Flow<List<Order>> = flow {
        failure?.let { throw it }
        emit(orders)
    }
    override suspend fun getOrder(orderId: String): Order? = orders.firstOrNull { it.id == orderId }
    override fun listenToOrder(orderId: String): Flow<Order?> = flowOf(null)
    override suspend fun getOrderTimeline(orderId: String): OrderTimeline =
        throw UnsupportedOperationException()
    override suspend fun hideOrderFromHistory(orderId: String) = Unit
    override suspend fun restoreOrderToHistory(orderId: String) = Unit
}

private class FakeStockAlertRepository(
    private val alerts: List<StockAlert> = emptyList()
) : StockAlertRepository {
    override suspend fun createAlert(productId: String, size: ProductSize) = Unit
    override suspend fun deleteAlert(productId: String, size: ProductSize) = Unit
    override suspend fun fetchAlerts(): List<StockAlert> = alerts
}

private class FakeAuthRepository : AuthRepository {
    private val user = MutableStateFlow<User?>(User(id = "user-1", phone = "99112233"))
    override val currentUser: Flow<User?> = user
    override val isAuthenticated: Flow<Boolean> = MutableStateFlow(true)
    override suspend fun sendOtp(phone: String) = Unit
    override suspend fun verifyOtp(phone: String, code: String): User =
        throw UnsupportedOperationException()
    override suspend fun signOut() = Unit
    override suspend fun deleteAccount() = Unit
    override suspend fun checkSession(): User? = null
}

internal class FakeAnalyticsTracker : AnalyticsTracker {
    override fun trackEvent(name: String, params: Map<String, String>) = Unit
}
