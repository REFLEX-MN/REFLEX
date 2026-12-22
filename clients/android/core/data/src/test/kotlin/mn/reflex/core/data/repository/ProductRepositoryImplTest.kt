package mn.reflex.core.data.repository

import io.mockk.coEvery
import io.mockk.coVerify
import io.mockk.mockk
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.test.runTest
import mn.reflex.core.data.backend.CatalogHomeApiClient
import mn.reflex.core.data.backend.CatalogProductsApiClient
import mn.reflex.core.data.local.CatalogDiskCache
import mn.reflex.core.domain.model.Campaign
import mn.reflex.core.domain.model.Category
import mn.reflex.core.domain.model.HomeCatalog
import mn.reflex.core.domain.model.HomeLive
import mn.reflex.core.domain.model.HomeSettings
import mn.reflex.core.domain.model.HomeTakeover
import mn.reflex.core.domain.model.Product
import mn.reflex.core.domain.repository.ProductLoadState
import mn.reflex.core.network.algolia.AlgoliaDataSource
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ProductRepositoryImplTest {

    @Test
    fun `fetch home catalog reuses the prewarmed catalog cache`() = runTest {
        val catalog = HomeCatalog(
            campaigns = listOf(campaign("hero")),
            categories = listOf(Category(id = "dresses", name = "ДААШИНЗ", sortOrder = 1)),
            homeSettings = HomeSettings(featuredHeader = "iOS Trend")
        )
        val dependencies = productRepositoryDependencies()
        coEvery { dependencies.catalogHomeApiClient.fetchHomeCatalog() } returns catalog

        val first = dependencies.repository.fetchHomeCatalog()
        val second = dependencies.repository.fetchHomeCatalog()

        assertEquals(catalog, first)
        assertEquals(catalog, second)
        assertEquals(catalog.categories, dependencies.repository.getCategories().first())
        assertEquals(catalog.campaigns, dependencies.repository.getCampaigns().first())
        assertEquals("iOS Trend", dependencies.repository.getHomeSettings().first().featuredHeader)
        coVerify(exactly = 1) { dependencies.catalogHomeApiClient.fetchHomeCatalog() }
    }

    @Test
    fun `refresh home catalog if stale updates the observable home catalog`() = runTest {
        val firstCatalog = HomeCatalog(
            categories = listOf(Category(id = "first", name = "Эхний", sortOrder = 1))
        )
        val refreshedCatalog = HomeCatalog(
            categories = listOf(Category(id = "second", name = "Шинэ", sortOrder = 2))
        )
        val dependencies = productRepositoryDependencies()
        coEvery { dependencies.catalogHomeApiClient.fetchHomeCatalog() } returnsMany listOf(
            firstCatalog,
            refreshedCatalog
        )

        dependencies.repository.fetchHomeCatalog()
        dependencies.repository.refreshHomeCatalogIfStale(staleAfterMillis = -1L)

        assertEquals(refreshedCatalog, dependencies.repository.getHomeCatalog().first())
        coVerify(exactly = 2) { dependencies.catalogHomeApiClient.fetchHomeCatalog() }
    }

    @Test
    fun `fetch home catalog falls back to fresh disk cache when network fails`() = runTest {
        val cachedCatalog = HomeCatalog(
            categories = listOf(Category(id = "cached", name = "Cached", sortOrder = 1))
        )
        val dependencies = productRepositoryDependencies()
        coEvery { dependencies.catalogDiskCache.loadHomeCatalog(any()) } returns CatalogDiskCache.CacheEntry(
            cachedCatalog,
            System.currentTimeMillis()
        )
        coEvery { dependencies.catalogHomeApiClient.fetchHomeCatalog() } throws IllegalStateException("offline")

        val result = dependencies.repository.fetchHomeCatalog(force = true)

        assertEquals(cachedCatalog, result)
        assertEquals(cachedCatalog, dependencies.repository.getHomeCatalog().first())
    }

    @Test
    fun `fresh home disk cache does not wait for a network request`() = runTest {
        val cachedCatalog = HomeCatalog(
            categories = listOf(Category(id = "cached", name = "Cached", sortOrder = 1))
        )
        val dependencies = productRepositoryDependencies()
        coEvery { dependencies.catalogDiskCache.loadHomeCatalog(any()) } returns CatalogDiskCache.CacheEntry(
            cachedCatalog,
            System.currentTimeMillis()
        )

        assertEquals(cachedCatalog, dependencies.repository.fetchHomeCatalog())
        coVerify(exactly = 0) { dependencies.catalogHomeApiClient.fetchHomeCatalog() }
    }

    @Test
    fun `older home disk copy shows products but not takeover or live, then fetches`() = runTest {
        val cachedCatalog = HomeCatalog(
            categories = listOf(Category(id = "cached", name = "Cached", sortOrder = 1)),
            takeover = HomeTakeover(title = "MIDNIGHT DROP", imageUrl = "https://example.com/event.jpg"),
            live = HomeLive(url = "https://facebook.com/reflex/live")
        )
        val dependencies = productRepositoryDependencies()
        coEvery { dependencies.catalogDiskCache.loadHomeCatalog(any()) } returns CatalogDiskCache.CacheEntry(
            cachedCatalog,
            System.currentTimeMillis() - 10 * 60 * 1000L
        )
        coEvery { dependencies.catalogHomeApiClient.fetchHomeCatalog() } throws IllegalStateException("offline")

        val shown = dependencies.repository.fetchHomeCatalog()

        assertEquals(cachedCatalog.categories, shown?.categories)
        assertNull(shown?.takeover)
        assertNull(shown?.live)
        coVerify(exactly = 1) { dependencies.catalogHomeApiClient.fetchHomeCatalog() }
        coVerify { dependencies.catalogDiskCache.loadHomeCatalog(7 * 24 * 60 * 60 * 1000L) }
    }

    @Test
    fun `shop reuses categories and campaigns loaded by home`() = runTest {
        val catalog = HomeCatalog(
            campaigns = listOf(campaign("hero")),
            categories = listOf(Category(id = "dresses", name = "Dresses", sortOrder = 1))
        )
        val dependencies = productRepositoryDependencies()
        coEvery { dependencies.catalogHomeApiClient.fetchHomeCatalog() } returns catalog
        coEvery { dependencies.catalogProductsApiClient.fetchProducts(any(), any()) } returns listOf(product("shop"))

        dependencies.repository.fetchHomeCatalog()
        dependencies.repository.refreshShopCatalog()

        assertEquals(catalog.categories, dependencies.repository.getCategories().first())
        assertEquals(catalog.campaigns, dependencies.repository.getCampaigns().first())
        coVerify(exactly = 1) { dependencies.catalogProductsApiClient.fetchProducts(any(), any()) }
        coVerify(exactly = 0) { dependencies.catalogProductsApiClient.fetchCategories() }
        coVerify(exactly = 0) { dependencies.catalogProductsApiClient.fetchCampaigns() }
    }

    @Test
    fun `failed cold load can retry and distinguish an empty catalog`() = runTest {
        val dependencies = productRepositoryDependencies()
        coEvery { dependencies.catalogProductsApiClient.fetchProducts(any(), any()) } throws java.io.IOException()
        dependencies.repository.refreshShopCatalog()
        assertEquals(ProductLoadState.FAILED, dependencies.repository.productLoadState.first())

        coEvery { dependencies.catalogProductsApiClient.fetchProducts(any(), any()) } returns emptyList()
        dependencies.repository.refreshShopCatalog(force = true)
        assertEquals(ProductLoadState.LOADED, dependencies.repository.productLoadState.first())
    }

    @Test
    fun `empty successful shop results are cached and forced refresh still fetches`() = runTest {
        val dependencies = productRepositoryDependencies()
        coEvery { dependencies.catalogProductsApiClient.fetchProducts(any(), any()) } returns emptyList()
        coEvery { dependencies.catalogProductsApiClient.fetchCategories() } returns emptyList()

        dependencies.repository.refreshShopCatalog()
        dependencies.repository.refreshShopCatalog()
        coVerify(exactly = 1) { dependencies.catalogProductsApiClient.fetchProducts(any(), any()) }
        coVerify(exactly = 1) { dependencies.catalogProductsApiClient.fetchCategories() }
        coVerify(exactly = 1) { dependencies.catalogProductsApiClient.fetchCampaigns() }

        dependencies.repository.refreshShopCatalog(force = true)
        coVerify(exactly = 2) { dependencies.catalogProductsApiClient.fetchProducts(any(), any()) }
        coVerify(exactly = 2) { dependencies.catalogProductsApiClient.fetchCategories() }
        coVerify(exactly = 2) { dependencies.catalogProductsApiClient.fetchCampaigns() }
    }

    @Test
    fun `loading one product does not hide the complete disk catalog`() = runTest {
        val dependencies = productRepositoryDependencies()
        val cachedProducts = listOf(product("first"), product("second"))
        coEvery { dependencies.catalogProductsApiClient.fetchProduct("first") } returns cachedProducts.first()
        coEvery { dependencies.catalogDiskCache.loadProducts(any()) } returns CatalogDiskCache.CacheEntry(
            cachedProducts,
            System.currentTimeMillis()
        )

        dependencies.repository.getProduct("first")
        dependencies.repository.refreshShopCatalog()

        assertEquals(cachedProducts, dependencies.repository.getProducts().first())
        coVerify(exactly = 0) { dependencies.catalogProductsApiClient.fetchProducts(any(), any()) }
    }

    @Test
    fun `product from a home rail opens without a network fetch`() = runTest {
        val dependencies = productRepositoryDependencies()
        val railProduct = product("rail")
        coEvery { dependencies.catalogHomeApiClient.fetchHomeCatalog() } returns HomeCatalog(newArrivals = listOf(railProduct))

        dependencies.repository.fetchHomeCatalog()

        assertEquals(railProduct, dependencies.repository.getProduct("rail"))
        coVerify(exactly = 0) { dependencies.catalogProductsApiClient.fetchProduct(any()) }
    }

    @Test
    fun `refresh shop catalog hydrates fresh disk cache when network fails`() = runTest {
        val cachedProducts = listOf(product("cached-product"))
        val cachedCategories = listOf(Category(id = "cached-category", name = "Cached", sortOrder = 1))
        val cachedCampaigns = listOf(campaign("cached-campaign"))
        val dependencies = productRepositoryDependencies()
        coEvery { dependencies.catalogDiskCache.loadProducts(any()) } returns CatalogDiskCache.CacheEntry(
            cachedProducts,
            System.currentTimeMillis()
        )
        coEvery { dependencies.catalogDiskCache.loadCategories(any()) } returns CatalogDiskCache.CacheEntry(
            cachedCategories,
            System.currentTimeMillis()
        )
        coEvery { dependencies.catalogDiskCache.loadCampaigns(any()) } returns CatalogDiskCache.CacheEntry(
            cachedCampaigns,
            System.currentTimeMillis()
        )

        dependencies.repository.refreshShopCatalog()

        assertEquals(cachedProducts, dependencies.repository.getProducts().first())
        assertEquals(cachedCategories, dependencies.repository.getCategories().first())
        assertEquals(cachedCampaigns, dependencies.repository.getCampaigns().first())
        coVerify(exactly = 0) { dependencies.catalogProductsApiClient.fetchProducts(any(), any()) }
        coVerify(exactly = 0) { dependencies.catalogProductsApiClient.fetchCategories() }
        coVerify(exactly = 0) { dependencies.catalogProductsApiClient.fetchCampaigns() }
    }

    private fun productRepositoryDependencies(): ProductRepositoryDependencies {
        val algoliaDataSource = mockk<AlgoliaDataSource>()
        val catalogHomeApiClient = mockk<CatalogHomeApiClient>()
        val catalogProductsApiClient = mockk<CatalogProductsApiClient>()
        val catalogDiskCache = mockk<CatalogDiskCache>()
        coEvery { catalogDiskCache.loadHomeCatalog(any()) } returns null
        coEvery { catalogDiskCache.loadProducts(any()) } returns null
        coEvery { catalogDiskCache.loadCategories(any()) } returns null
        coEvery { catalogDiskCache.loadCampaigns(any()) } returns null
        coEvery { catalogDiskCache.saveHomeCatalog(any(), any()) } returns Unit
        coEvery { catalogDiskCache.saveProducts(any(), any()) } returns Unit
        coEvery { catalogDiskCache.saveCategories(any(), any()) } returns Unit
        coEvery { catalogDiskCache.saveCampaigns(any(), any()) } returns Unit
        coEvery { catalogProductsApiClient.fetchCampaigns() } returns emptyList()
        return ProductRepositoryDependencies(
            repository = ProductRepositoryImpl(
                algoliaDataSource = algoliaDataSource,
                catalogHomeApiClient = catalogHomeApiClient,
                catalogProductsApiClient = catalogProductsApiClient,
                catalogDiskCache = catalogDiskCache
            ),
            catalogHomeApiClient = catalogHomeApiClient,
            catalogProductsApiClient = catalogProductsApiClient,
            catalogDiskCache = catalogDiskCache
        )
    }

    private fun product(id: String): Product = Product(
        id = id,
        name = id,
        description = "",
        price = 10_000L
    )

    private fun campaign(id: String): Campaign = Campaign(
        id = id,
        title = id,
        imageUrl = "https://cdn.example.invalid/$id.jpg"
    )

    private data class ProductRepositoryDependencies(
        val repository: ProductRepositoryImpl,
        val catalogHomeApiClient: CatalogHomeApiClient,
        val catalogProductsApiClient: CatalogProductsApiClient,
        val catalogDiskCache: CatalogDiskCache
    )
}
