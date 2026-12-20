package mn.reflex

import io.mockk.every
import io.mockk.mockk
import io.mockk.verify
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import mn.reflex.core.common.ConnectivityMonitor
import mn.reflex.core.domain.model.Campaign
import mn.reflex.core.domain.model.CartItem
import mn.reflex.core.domain.model.Category
import mn.reflex.core.domain.model.HomeCatalog
import mn.reflex.core.domain.model.HomeSettings
import mn.reflex.core.domain.model.Product
import mn.reflex.core.domain.repository.CartRepository
import mn.reflex.core.domain.repository.ProductRepository
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class AppShellViewModelTest {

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
    fun `startup loads home without loading full shop catalog`() = runTest(dispatcher) {
        val cartRepository = FakeCartRepository()
        val productRepository = FakeProductRepository(refreshedProducts = listOf(product("product-1")))
        val orderUpdateMonitor = mockk<OrderUpdateMonitor>(relaxed = true)

        AppShellViewModel(
            connectivityMonitor = fakeConnectivityMonitor(),
            cartRepository = cartRepository,
            productRepository = productRepository,
            orderUpdateMonitor = orderUpdateMonitor
        )

        advanceUntilIdle()

        assertNull(cartRepository.retainedValidProductIds)
        assertEquals(1, productRepository.homeFetchCount)
        assertEquals(0, productRepository.shopRefreshCount)
        verify(exactly = 1) { orderUpdateMonitor.start(any()) }
    }

    private fun fakeConnectivityMonitor(): ConnectivityMonitor =
        mockk {
            every { isOnline } returns MutableStateFlow(true)
        }

    private fun product(id: String): Product = Product(
        id = id,
        name = id,
        description = "",
        price = 10_000L
    )
}

private class FakeProductRepository(
    private val refreshedProducts: List<Product>
) : ProductRepository {
    private val productsFlow = MutableStateFlow<List<Product>>(emptyList())
    var homeFetchCount = 0
    var shopRefreshCount = 0

    override fun getHomeCatalog(): Flow<HomeCatalog?> = MutableStateFlow(null)
    override fun getProducts(): Flow<List<Product>> = productsFlow
    override fun getCategories(): Flow<List<Category>> = MutableStateFlow(emptyList())
    override fun getCampaigns(): Flow<List<Campaign>> = MutableStateFlow(emptyList())
    override fun getHomeSettings(): Flow<HomeSettings> = MutableStateFlow(HomeSettings())

    override suspend fun fetchHomeCatalog(force: Boolean): HomeCatalog? {
        homeFetchCount += 1
        return null
    }

    override suspend fun refreshShopCatalog(force: Boolean) {
        shopRefreshCount += 1
        productsFlow.value = refreshedProducts
    }

    override suspend fun getProduct(id: String): Product? =
        productsFlow.value.firstOrNull { it.id == id }

    override suspend fun getSimilarProducts(productId: String): List<Product> = emptyList()

    override suspend fun searchProducts(query: String): List<Product> = emptyList()

    override suspend fun getProductsByCategory(categoryId: String): List<Product> = emptyList()
}

private class FakeCartRepository : CartRepository {
    override val cartItems: Flow<List<CartItem>> = MutableStateFlow(emptyList())
    override val cartItemCount: Flow<Int> = MutableStateFlow(0)
    var retainedValidProductIds: Set<String>? = null

    override suspend fun addItem(item: CartItem) = Unit
    override suspend fun removeItem(itemId: String) = Unit
    override suspend fun updateQuantity(itemId: String, quantity: Int) = Unit
    override suspend fun clearCart() = Unit
    override suspend fun mergeItems(productId: String, size: String): CartItem? = null

    override suspend fun retainValidCartItems(validProductIds: Set<String>) {
        retainedValidProductIds = validProductIds
    }
}
