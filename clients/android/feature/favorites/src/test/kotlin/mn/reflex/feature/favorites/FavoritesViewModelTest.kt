package mn.reflex.feature.favorites

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import mn.reflex.core.common.AnalyticsTracker
import mn.reflex.core.domain.model.Campaign
import mn.reflex.core.domain.model.Category
import mn.reflex.core.domain.model.HomeCatalog
import mn.reflex.core.domain.model.HomeSettings
import mn.reflex.core.domain.model.Product
import mn.reflex.core.domain.repository.FavoritesRepository
import mn.reflex.core.domain.repository.ProductRepository
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class FavoritesViewModelTest {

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
    fun `refreshes catalog on open so saved favorites can render first`() = runTest(dispatcher) {
        val productRepository = FakeProductRepository(
            refreshedProducts = listOf(product("saved-favorite"))
        )
        val viewModel = FavoritesViewModel(
            productRepository = productRepository,
            favoritesRepository = FakeFavoritesRepository(setOf("saved-favorite")),
            analyticsTracker = FakeAnalyticsTracker()
        )
        val job = launch { viewModel.uiState.collect {} }

        assertTrue(viewModel.uiState.value.isLoading)
        advanceUntilIdle()

        assertTrue(productRepository.didRefreshShopCatalog)
        assertFalse(viewModel.uiState.value.isLoading)
        assertEquals(listOf("saved-favorite"), viewModel.uiState.value.products.map { it.id })

        job.cancel()
    }

    @Test
    fun `empty favorites do not show a blocking loader`() = runTest(dispatcher) {
        val viewModel = FavoritesViewModel(
            productRepository = FakeProductRepository(),
            favoritesRepository = FakeFavoritesRepository(emptySet()),
            analyticsTracker = FakeAnalyticsTracker()
        )
        val job = launch { viewModel.uiState.collect {} }

        advanceUntilIdle()

        assertFalse(viewModel.uiState.value.isLoading)
        assertTrue(viewModel.uiState.value.products.isEmpty())

        job.cancel()
    }

    @Test
    fun `keeps favorite ids absent from the current catalog`() = runTest(dispatcher) {
        val favoritesRepository = FakeFavoritesRepository(setOf("saved-favorite", "old-random-id"))
        val viewModel = FavoritesViewModel(
            productRepository = FakeProductRepository(
                refreshedProducts = listOf(product("saved-favorite"))
            ),
            favoritesRepository = favoritesRepository,
            analyticsTracker = FakeAnalyticsTracker()
        )
        val job = launch { viewModel.uiState.collect {} }

        advanceUntilIdle()

        assertEquals(
            setOf("saved-favorite", "old-random-id"),
            viewModel.uiState.value.favoriteIds
        )
        assertEquals(listOf("saved-favorite"), viewModel.uiState.value.products.map { it.id })
        assertNull(favoritesRepository.retainedValidProductIds)

        job.cancel()
    }

    private fun product(id: String): Product = Product(
        id = id,
        name = id,
        description = "",
        price = 10_000L
    )
}

private class FakeProductRepository(
    products: List<Product> = emptyList(),
    private val refreshedProducts: List<Product> = products
) : ProductRepository {
    private val productsFlow = MutableStateFlow(products)
    override fun getHomeCatalog(): Flow<HomeCatalog?> = MutableStateFlow(null)
    override fun getProducts(): Flow<List<Product>> = productsFlow
    override fun getCategories(): Flow<List<Category>> = MutableStateFlow(emptyList())
    override fun getCampaigns(): Flow<List<Campaign>> = MutableStateFlow(emptyList())
    override fun getHomeSettings(): Flow<HomeSettings> = MutableStateFlow(HomeSettings())
    var didRefreshShopCatalog = false

    override suspend fun fetchHomeCatalog(force: Boolean): HomeCatalog? = null

    override suspend fun refreshShopCatalog(force: Boolean) {
        didRefreshShopCatalog = true
        productsFlow.value = refreshedProducts
    }

    override suspend fun getProduct(id: String): Product? =
        productsFlow.value.firstOrNull { it.id == id }

    override suspend fun getSimilarProducts(productId: String): List<Product> = emptyList()

    override suspend fun searchProducts(query: String): List<Product> =
        productsFlow.value.filter { it.name.contains(query, ignoreCase = true) }

    override suspend fun getProductsByCategory(categoryId: String): List<Product> =
        productsFlow.value.filter { it.categoryId == categoryId }
}

private class FakeFavoritesRepository(
    favoriteIds: Set<String>
) : FavoritesRepository {
    override val favoriteIds: Flow<Set<String>> = MutableStateFlow(favoriteIds)
    var retainedValidProductIds: Set<String>? = null
    override suspend fun toggleFavorite(productId: String) = Unit
    override suspend fun isFavorite(productId: String): Boolean = false
    override suspend fun retainValidFavorites(validProductIds: Set<String>) {
        retainedValidProductIds = validProductIds
    }
    override suspend fun clearFavorites() = Unit
}

private class FakeAnalyticsTracker : AnalyticsTracker {
    override fun trackEvent(name: String, params: Map<String, String>) = Unit
}
