package mn.reflex.feature.shop

import androidx.lifecycle.SavedStateHandle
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
import mn.reflex.core.domain.model.ProductSize
import mn.reflex.core.domain.repository.FavoritesRepository
import mn.reflex.core.domain.repository.ProductLoadState
import mn.reflex.core.domain.repository.ProductRepository
import mn.reflex.core.domain.repository.SearchRepository
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class ShopViewModelTest {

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
    fun `failed product load with categories shows retry until refresh succeeds`() = runTest(dispatcher) {
        val repository = FakeProductRepository(categories = listOf(Category(id = "tops", name = "Цамц")))
        repository.productLoadState.value = ProductLoadState.FAILED
        val viewModel = ShopViewModel(repository, FakeFavoritesRepository(), FakeSearchRepository(), FakeAnalyticsTracker())
        val job = launch { viewModel.uiState.collect {} }
        advanceUntilIdle()
        assertEquals(false, viewModel.uiState.value.isLoading)
        assertEquals(true, viewModel.uiState.value.loadFailed)
        viewModel.retryCatalog()
        advanceUntilIdle()
        assertEquals(false, viewModel.uiState.value.loadFailed)
        assertEquals(false, viewModel.uiState.value.isLoading)
        job.cancel()
    }

    @Test
    fun `curated items remain available during a catalog outage even when search filters them out`() = runTest(dispatcher) {
        val repository = FakeProductRepository(homeCatalog = HomeCatalog(
            saleProducts = listOf(product(id = "sale", salePrice = 5_000L)),
            newArrivals = listOf(product(id = "new", isNewArrival = true))
        ))
        val viewModel = ShopViewModel(repository, FakeFavoritesRepository(), FakeSearchRepository(), FakeAnalyticsTracker())
        val job = launch { viewModel.uiState.collect {} }
        repository.productLoadState.value = ProductLoadState.LOADING
        viewModel.selectCategory(Category.SALE_ID)
        advanceUntilIdle()
        assertEquals(false, viewModel.uiState.value.isLoading)
        assertEquals("sale", viewModel.uiState.value.filteredProducts.single().id)

        repository.productLoadState.value = ProductLoadState.FAILED
        viewModel.selectCategory(Category.NEW_ARRIVALS_ID)
        advanceUntilIdle()
        assertEquals("new", viewModel.uiState.value.filteredProducts.single().id)
        viewModel.setSearchQuery("no-match")
        advanceUntilIdle()
        assertEquals(emptyList<Product>(), viewModel.uiState.value.filteredProducts)
        assertEquals(false, viewModel.uiState.value.loadFailed)
        job.cancel()
    }

    @Test
    fun `an expired cached sale leaves catalog retry available`() = runTest(dispatcher) {
        val expired = product("sale", salePrice = 5_000L).copy(saleEndsAtMillis = 1L)
        val repository = FakeProductRepository(homeCatalog = HomeCatalog(saleProducts = listOf(expired)))
        repository.productLoadState.value = ProductLoadState.FAILED
        val viewModel = ShopViewModel(repository, FakeFavoritesRepository(), FakeSearchRepository(), FakeAnalyticsTracker())
        val job = launch { viewModel.uiState.collect {} }
        viewModel.selectCategory(Category.SALE_ID)
        advanceUntilIdle()
        assertEquals(true, viewModel.uiState.value.loadFailed)
        viewModel.retryCatalog()
        advanceUntilIdle()
        assertEquals(false, viewModel.uiState.value.loadFailed)
        job.cancel()
    }

    @Test
    fun `restored filters survive repeated category navigation`() = runTest(dispatcher) {
        val handle = SavedStateHandle()
        val repository = FakeProductRepository(categories = listOf(Category(id = "dresses", name = "Платье")))
        val original = ShopViewModel(
            repository, FakeFavoritesRepository(), FakeSearchRepository(), FakeAnalyticsTracker(), handle
        )
        original.selectCategoryFromNavigation("dresses")
        original.setSearchQuery("торго")
        original.setSortOption(SortOption.PRICE_DESC)
        original.toggleSize(ProductSize.M)
        original.setPriceRange(30_000f..150_000f)
        original.setPriceFilterActive(true)
        val restored = ShopViewModel(
            repository, FakeFavoritesRepository(), FakeSearchRepository(), FakeAnalyticsTracker(),
            SavedStateHandle(handle.keys().associateWith { handle.get<Any?>(it) })
        )
        restored.selectCategoryFromNavigation("dresses")
        val job = launch { restored.uiState.collect {} }
        advanceUntilIdle()

        with(restored.uiState.value) {
            assertEquals("dresses", selectedCategoryId)
            assertEquals("торго", searchQuery)
            assertEquals(SortOption.PRICE_DESC, sortOption)
            assertEquals(setOf(ProductSize.M), selectedSizes)
            assertEquals(30_000f..150_000f, priceRange)
            assertEquals(true, priceFilterActive)
        }
        job.cancel()
    }

    @Test
    fun `restored category removed from metadata falls back to all products`() = runTest(dispatcher) {
        val viewModel = ShopViewModel(
            FakeProductRepository(categories = listOf(Category(id = "tops", name = "Цамц"))),
            FakeFavoritesRepository(), FakeSearchRepository(), FakeAnalyticsTracker(),
            SavedStateHandle(mapOf("shop.category" to "removed-category"))
        )
        val job = launch { viewModel.uiState.collect {} }
        advanceUntilIdle()

        assertEquals(null, viewModel.uiState.value.selectedCategoryId)
        job.cancel()
    }

    @Test
    fun `newest sort preserves repository product order like iOS`() = runTest(dispatcher) {
        val productRepository = FakeProductRepository(
            products = listOf(
                product(id = "editorial-first", createdAt = 1_000L),
                product(id = "editorial-second", createdAt = 9_000L),
                product(id = "editorial-third", createdAt = 5_000L)
            )
        )
        val viewModel = ShopViewModel(
            productRepository,
            FakeFavoritesRepository(),
            FakeSearchRepository(),
            FakeAnalyticsTracker()
        )
        val job = launch { viewModel.uiState.collect {} }

        advanceUntilIdle()

        assertEquals(
            listOf("editorial-first", "editorial-second", "editorial-third"),
            viewModel.uiState.value.filteredProducts.map { it.id }
        )

        job.cancel()
    }

    @Test
    fun `price sort uses base price like iOS`() = runTest(dispatcher) {
        val productRepository = FakeProductRepository(
            products = listOf(
                product(id = "expensive-sale", price = 100_000L, salePrice = 10_000L),
                product(id = "middle", price = 50_000L),
                product(id = "cheap", price = 20_000L)
            )
        )
        val viewModel = ShopViewModel(
            productRepository,
            FakeFavoritesRepository(),
            FakeSearchRepository(),
            FakeAnalyticsTracker()
        )
        val job = launch { viewModel.uiState.collect {} }

        advanceUntilIdle()
        viewModel.setSortOption(SortOption.PRICE_ASC)
        advanceUntilIdle()

        assertEquals(
            listOf("cheap", "middle", "expensive-sale"),
            viewModel.uiState.value.filteredProducts.map { it.id }
        )

        job.cancel()
    }

    @Test
    fun `legacy category ids use iOS name fallback matching`() = runTest(dispatcher) {
        val productRepository = FakeProductRepository(
            products = listOf(
                product(id = "dress", name = "Гоёлын платье"),
                product(id = "shoe", name = "Өсгийтэй гутал"),
                product(id = "uncategorized", name = "Энгийн бараа")
            ),
            categories = listOf(Category(id = "dresses", name = "Платье", sortOrder = 1))
        )
        val viewModel = ShopViewModel(
            productRepository,
            FakeFavoritesRepository(),
            FakeSearchRepository(),
            FakeAnalyticsTracker()
        )
        val job = launch { viewModel.uiState.collect {} }

        advanceUntilIdle()
        viewModel.selectCategory("dresses")
        advanceUntilIdle()

        assertEquals(
            listOf("dress"),
            viewModel.uiState.value.filteredProducts.map { it.id }
        )

        job.cancel()
    }

    @Test
    fun `sale and new arrival filters include curated home catalog lists like iOS`() = runTest(dispatcher) {
        val productRepository = FakeProductRepository(
            products = listOf(product(id = "regular")),
            homeCatalog = HomeCatalog(
                saleProducts = listOf(product(id = "home-sale", salePrice = 5_000L)),
                newArrivals = listOf(product(id = "home-new", isNewArrival = true))
            )
        )
        val viewModel = ShopViewModel(
            productRepository,
            FakeFavoritesRepository(),
            FakeSearchRepository(),
            FakeAnalyticsTracker()
        )
        val job = launch { viewModel.uiState.collect {} }

        advanceUntilIdle()
        viewModel.selectCategory(Category.SALE_ID)
        advanceUntilIdle()

        assertEquals(
            listOf("home-sale"),
            viewModel.uiState.value.filteredProducts.map { it.id }
        )

        viewModel.selectCategory(Category.NEW_ARRIVALS_ID)
        advanceUntilIdle()

        assertEquals(
            listOf("home-new"),
            viewModel.uiState.value.filteredProducts.map { it.id }
        )

        job.cancel()
    }


    @Test
    fun `apply filters tracks iOS filter applied analytics event`() = runTest(dispatcher) {
        val analyticsTracker = FakeAnalyticsTracker()
        val viewModel = ShopViewModel(
            FakeProductRepository(),
            FakeFavoritesRepository(),
            FakeSearchRepository(),
            analyticsTracker
        )

        viewModel.selectCategory("dresses")
        viewModel.toggleSize(ProductSize.M)
        viewModel.setSortOption(SortOption.PRICE_DESC)
        viewModel.setPriceFilterActive(true)
        viewModel.setPriceRange(50_000f..300_000f)
        viewModel.trackFilterApplied()

        assertEquals("filter_applied", analyticsTracker.lastName)
        assertEquals(
            mapOf(
                "sizes" to "M",
                "sort_option" to "Үнэ ↓",
                "price_min" to "50000",
                "price_max" to "300000",
                "item_category" to "dresses"
            ),
            analyticsTracker.lastParams
        )
    }

    @Test
    fun `category selection tracks iOS select content analytics event`() = runTest(dispatcher) {
        val analyticsTracker = FakeAnalyticsTracker()
        val viewModel = ShopViewModel(
            FakeProductRepository(),
            FakeFavoritesRepository(),
            FakeSearchRepository(),
            analyticsTracker
        )

        viewModel.trackSelectCategory(Category(id = "dresses", name = "Платье", sortOrder = 1))

        assertEquals("select_content", analyticsTracker.lastName)
        assertEquals(
            mapOf(
                "content_type" to "category",
                "item_id" to "dresses",
                "item_name" to "Платье"
            ),
            analyticsTracker.lastParams
        )
    }

    @Test
    fun `shop menu rows carry live counts and a sale badge only when a sale exists`() = runTest(dispatcher) {
        val productRepository = FakeProductRepository(
            products = listOf(
                product(id = "shoe-plain", categoryId = "sneakers"),
                product(id = "shoe-sale", categoryId = "sneakers", salePrice = 7_000L),
                product(id = "fresh", isNewArrival = true)
            ),
            categories = listOf(Category(id = "sneakers", name = "Пүүз"))
        )
        val viewModel = ShopViewModel(
            productRepository,
            FakeFavoritesRepository(),
            FakeSearchRepository(),
            FakeAnalyticsTracker()
        )
        val job = launch { viewModel.uiState.collect {} }

        advanceUntilIdle()

        val rows = viewModel.uiState.value.menuRows.associateBy { it.categoryId }
        assertEquals(listOf("sneakers", Category.NEW_ARRIVALS_ID, Category.SALE_ID), rows.keys.toList())
        assertEquals(1, rows.getValue(Category.NEW_ARRIVALS_ID).count)
        assertEquals(1, rows.getValue(Category.SALE_ID).count)
        // 10 000 -> 7 000 is the deepest discount: the sale row badge reads -30%.
        assertEquals(30, rows.getValue(Category.SALE_ID).saleBadgePercent)
        assertEquals(2, rows.getValue("sneakers").count)
        // Non-sale rows never carry the red badge.
        assertEquals(null, rows.getValue("sneakers").saleBadgePercent)
        assertEquals(null, rows[Category.ALL_ID])

        job.cancel()
    }

    @Test
    fun `shop menu keeps the iOS sale destination with zero count and no badge`() = runTest(dispatcher) {
        val productRepository = FakeProductRepository(
            products = listOf(product(id = "plain"))
        )
        val viewModel = ShopViewModel(
            productRepository,
            FakeFavoritesRepository(),
            FakeSearchRepository(),
            FakeAnalyticsTracker()
        )
        val job = launch { viewModel.uiState.collect {} }

        advanceUntilIdle()

        assertEquals(
            0,
            viewModel.uiState.value.menuRows.single { it.categoryId == Category.SALE_ID }.count
        )

        job.cancel()
    }

    private fun product(
        id: String,
        name: String = id,
        price: Long = 10_000L,
        salePrice: Long? = null,
        createdAt: Long = 0L,
        categoryId: String? = null,
        isNewArrival: Boolean = false
    ): Product {
        return Product(
            id = id,
            name = name,
            description = "",
            price = price,
            salePrice = salePrice,
            categoryId = categoryId,
            createdAt = createdAt,
            isNewArrival = isNewArrival
        )
    }
}

private class FakeAnalyticsTracker : AnalyticsTracker {
    var lastName: String? = null
    var lastParams: Map<String, String> = emptyMap()

    override fun trackEvent(name: String, params: Map<String, String>) {
        lastName = name
        lastParams = params
    }
}

private class FakeProductRepository(
    products: List<Product> = emptyList(),
    categories: List<Category> = emptyList(),
    homeCatalog: HomeCatalog? = null
) : ProductRepository {
    override val productLoadState = MutableStateFlow(ProductLoadState.LOADED)
    override suspend fun refreshShopCatalog(force: Boolean) {
        if (force) productLoadState.value = ProductLoadState.LOADED
    }

    private val productsFlow = MutableStateFlow(products)
    private val categoriesFlow = MutableStateFlow(categories)
    private val homeCatalogFlow = MutableStateFlow(homeCatalog)

    override fun getHomeCatalog(): Flow<HomeCatalog?> = homeCatalogFlow
    override fun getProducts(): Flow<List<Product>> = productsFlow
    override fun getCategories(): Flow<List<Category>> = categoriesFlow
    override fun getCampaigns(): Flow<List<Campaign>> = MutableStateFlow(emptyList())
    override fun getHomeSettings(): Flow<HomeSettings> = MutableStateFlow(HomeSettings())
    override suspend fun fetchHomeCatalog(force: Boolean): HomeCatalog? = null
    override suspend fun getProduct(id: String): Product? = productsFlow.value.firstOrNull { it.id == id }
    override suspend fun getSimilarProducts(productId: String): List<Product> = emptyList()
    override suspend fun searchProducts(query: String): List<Product> = productsFlow.value.filter {
        it.name.contains(query, ignoreCase = true)
    }
    override suspend fun getProductsByCategory(categoryId: String): List<Product> = productsFlow.value.filter {
        it.categoryId == categoryId
    }
}

private class FakeFavoritesRepository : FavoritesRepository {
    override val favoriteIds: Flow<Set<String>> = MutableStateFlow(emptySet())
    override suspend fun toggleFavorite(productId: String) = Unit
    override suspend fun isFavorite(productId: String): Boolean = false
    override suspend fun retainValidFavorites(validProductIds: Set<String>) = Unit
    override suspend fun clearFavorites() = Unit
}

private class FakeSearchRepository : SearchRepository {
    override val searchHistory: Flow<List<String>> = MutableStateFlow(emptyList())
    override suspend fun addSearchQuery(query: String) = Unit
    override suspend fun removeSearchQuery(query: String) = Unit
    override suspend fun clearSearchHistory() = Unit
}
