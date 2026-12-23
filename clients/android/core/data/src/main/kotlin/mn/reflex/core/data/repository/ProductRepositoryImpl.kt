package mn.reflex.core.data.repository

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import mn.reflex.core.data.backend.CatalogHomeApiClient
import mn.reflex.core.data.backend.CatalogProductsApiClient
import mn.reflex.core.data.local.CatalogDiskCache
import mn.reflex.core.domain.model.Campaign
import mn.reflex.core.domain.model.Category
import mn.reflex.core.domain.model.HomeCatalog
import mn.reflex.core.domain.model.HomeSettings
import mn.reflex.core.domain.model.Product
import mn.reflex.core.domain.repository.ProductLoadState
import mn.reflex.core.domain.repository.ProductRepository
import mn.reflex.core.network.algolia.AlgoliaDataSource
import javax.inject.Inject
import javax.inject.Singleton

@Singleton
class ProductRepositoryImpl @Inject constructor(
    private val algoliaDataSource: AlgoliaDataSource,
    private val catalogHomeApiClient: CatalogHomeApiClient,
    private val catalogProductsApiClient: CatalogProductsApiClient,
    private val catalogDiskCache: CatalogDiskCache
) : ProductRepository {

    private val loadState = MutableStateFlow(ProductLoadState.LOADING)
    override val productLoadState = loadState.asStateFlow()

    private val products = MutableStateFlow<List<Product>>(emptyList())
    private val categories = MutableStateFlow<List<Category>>(emptyList())
    private val campaigns = MutableStateFlow<List<Campaign>>(emptyList())
    private val homeSettings = MutableStateFlow(HomeSettings())
    private val homeCatalog = MutableStateFlow<HomeCatalog?>(null)
    private val homeCatalogFetchMutex = Mutex()
    private val productsFetchMutex = Mutex()
    private val categoriesFetchMutex = Mutex()
    private val campaignsFetchMutex = Mutex()
    private var cachedHomeCatalog: HomeCatalog? = null
    private var lastHomeCatalogFetchAtMillis = 0L
    private var lastProductsFetchAtMillis = 0L
    private var lastCategoriesFetchAtMillis = 0L
    private var lastCampaignsFetchAtMillis = 0L

    override fun getHomeCatalog(): Flow<HomeCatalog?> = homeCatalog.asStateFlow()

    override fun getProducts(): Flow<List<Product>> = products.asStateFlow()

    override fun getCategories(): Flow<List<Category>> = categories.asStateFlow()

    override fun getCampaigns(): Flow<List<Campaign>> = campaigns.asStateFlow()

    override fun getHomeSettings(): Flow<HomeSettings> = homeSettings.asStateFlow()

    override suspend fun fetchHomeCatalog(force: Boolean): HomeCatalog? =
        fetchHomeCatalog(maxAgeMillis = HOME_CATALOG_CACHE_TTL_MS, force = force)

    override suspend fun refreshHomeCatalogIfStale(staleAfterMillis: Long): HomeCatalog? =
        fetchHomeCatalog(maxAgeMillis = staleAfterMillis, force = false)

    private suspend fun fetchHomeCatalog(
        maxAgeMillis: Long,
        force: Boolean
    ): HomeCatalog? = homeCatalogFetchMutex.withLock {
        hydrateHomeCatalogFromDisk()

        cachedHomeCatalog
            ?.takeIf { !force && !isHomeCatalogStale(maxAgeMillis) }
            ?.let { return@withLock it }

        val catalog = runCatching { catalogHomeApiClient.fetchHomeCatalog() }
            .getOrElse { return@withLock cachedHomeCatalog }
        val savedAtMillis = now()
        applyHomeCatalog(catalog, fetchedAtMillis = savedAtMillis)
        catalogDiskCache.saveHomeCatalog(catalog, savedAtMillis)
        catalog
    }

    override suspend fun refreshShopCatalog(force: Boolean) {
        coroutineScope {
            val productsLoad = async { refreshProducts(force) }
            val categoriesLoad = async { refreshCategories(force) }
            val campaignsLoad = async { refreshCampaigns(force) }
            productsLoad.await()
            categoriesLoad.await()
            campaignsLoad.await()
        }
    }

    override suspend fun getProduct(id: String): Product? {
        products.value.firstOrNull { it.id == id }?.let { return it }
        // Home rail products carry the full product shape, so a tap from home
        // opens at once, like iOS, instead of waiting on /products/{id}.
        cachedHomeCatalog?.allProducts?.firstOrNull { it.id == id }?.let { return it }
        return runCatching { catalogProductsApiClient.fetchProduct(id) }
            .onSuccess { product -> mergeProducts(listOf(product)) }
            .getOrNull()
    }

    override suspend fun getSimilarProducts(productId: String): List<Product> {
        return runCatching { catalogProductsApiClient.fetchSimilarProducts(productId) }
            .getOrElse { localSimilarProducts(productId) }
    }

    override suspend fun searchProducts(query: String): List<Product> {
        return try {
            val results = algoliaDataSource.search(query)
            results.ifEmpty { catalogProductsApiClient.searchProducts(query) }
        } catch (_: Exception) {
            runCatching { catalogProductsApiClient.searchProducts(query) }
                .getOrElse { fallbackSearch(query) }
        }
    }

    override suspend fun getProductsByCategory(categoryId: String): List<Product> {
        return runCatching {
            catalogProductsApiClient.fetchProducts(categoryId = categoryId)
        }.getOrElse {
            products.value.filter { product -> product.categoryId == categoryId }
        }
    }

    private suspend fun refreshProducts(force: Boolean) {
        productsFetchMutex.withLock {
            hydrateProductsFromDisk()
            if (!force && lastProductsFetchAtMillis > 0 && !isProductsStale()) {
                loadState.value = ProductLoadState.LOADED
                return
            }

            val previous = loadState.value
            loadState.value = ProductLoadState.LOADING
            val fetched = try {
                catalogProductsApiClient.fetchProducts()
            } catch (error: CancellationException) {
                loadState.value = if (previous == ProductLoadState.LOADING) ProductLoadState.FAILED else previous
                throw error
            } catch (_: Exception) {
                loadState.value = ProductLoadState.FAILED
                return@withLock
            }
            val savedAtMillis = now()
            products.value = fetched
            loadState.value = ProductLoadState.LOADED
            lastProductsFetchAtMillis = savedAtMillis
            catalogDiskCache.saveProducts(fetched, savedAtMillis)
        }
    }

    private suspend fun refreshCategories(force: Boolean) {
        categoriesFetchMutex.withLock {
            hydrateCategoriesFromDisk()
            if (!force && lastCategoriesFetchAtMillis > 0 && !isCategoriesStale()) return

            val fetched = runCatching { catalogProductsApiClient.fetchCategories() }
                .getOrElse { return@withLock }
            val savedAtMillis = now()
            categories.value = fetched
            lastCategoriesFetchAtMillis = savedAtMillis
            catalogDiskCache.saveCategories(fetched, savedAtMillis)
        }
    }

    private suspend fun refreshCampaigns(force: Boolean) {
        campaignsFetchMutex.withLock {
            hydrateCampaignsFromDisk()
            if (!force && lastCampaignsFetchAtMillis > 0 && !isCampaignsStale()) return

            val fetched = runCatching { catalogProductsApiClient.fetchCampaigns() }
                .getOrElse { return@withLock }
            val savedAtMillis = now()
            campaigns.value = fetched
            lastCampaignsFetchAtMillis = savedAtMillis
            catalogDiskCache.saveCampaigns(fetched, savedAtMillis)
        }
    }

    // Home shows the saved copy at once, however old (up to a week), and the
    // caller still fetches fresh data when it is stale. Waiting on the network
    // instead cost 1-4 s per open on Mongolian mobile links. The takeover and
    // the live row are time-sensitive, so from an older copy they wait for the
    // network instead of flashing a stale ad. Matches iOS 2.1.1.
    private suspend fun hydrateHomeCatalogFromDisk() {
        if (cachedHomeCatalog != null) return
        catalogDiskCache.loadHomeCatalog(HOME_CATALOG_DISPLAY_MAX_AGE_MS)?.let { entry ->
            val isRecent = now() - entry.savedAtMillis < HOME_CATALOG_CACHE_TTL_MS
            val catalog = if (isRecent) entry.value else entry.value.copy(takeover = null, live = null)
            applyHomeCatalog(catalog, fetchedAtMillis = entry.savedAtMillis)
        }
    }

    private suspend fun hydrateProductsFromDisk() {
        if (lastProductsFetchAtMillis > 0) return
        catalogDiskCache.loadProducts(SHOP_CATALOG_CACHE_TTL_MS)?.let { entry ->
            products.value = entry.value
            lastProductsFetchAtMillis = entry.savedAtMillis
        }
    }

    private suspend fun hydrateCategoriesFromDisk() {
        if (lastCategoriesFetchAtMillis > 0) return
        catalogDiskCache.loadCategories(SHOP_CATALOG_CACHE_TTL_MS)?.let { entry ->
            categories.value = entry.value
            lastCategoriesFetchAtMillis = entry.savedAtMillis
        }
    }

    private suspend fun hydrateCampaignsFromDisk() {
        if (lastCampaignsFetchAtMillis > 0) return
        catalogDiskCache.loadCampaigns(SHOP_CATALOG_CACHE_TTL_MS)?.let { entry ->
            campaigns.value = entry.value
            lastCampaignsFetchAtMillis = entry.savedAtMillis
        }
    }

    private fun applyHomeCatalog(catalog: HomeCatalog, fetchedAtMillis: Long? = null) {
        cachedHomeCatalog = catalog
        homeCatalog.value = catalog
        homeSettings.value = catalog.homeSettings
        fetchedAtMillis?.let { lastHomeCatalogFetchAtMillis = it }
        // The backend degrades home to empty lists when a section read fails;
        // keep existing shop data (and its staleness) so the dedicated
        // /v1/catalog/{campaigns,categories} refresh can still recover.
        if (catalog.campaigns.isNotEmpty()) {
            campaigns.value = catalog.campaigns
            fetchedAtMillis?.let { lastCampaignsFetchAtMillis = it }
        }
        if (catalog.categories.isNotEmpty()) {
            categories.value = catalog.categories
            fetchedAtMillis?.let { lastCategoriesFetchAtMillis = it }
        }
    }

    private fun mergeProducts(incoming: List<Product>) {
        if (incoming.isEmpty()) return
        products.value = (incoming + products.value)
            .distinctBy { it.id }
    }

    private fun isProductsStale(): Boolean =
        now() - lastProductsFetchAtMillis > SHOP_CATALOG_CACHE_TTL_MS

    private fun isCategoriesStale(): Boolean =
        now() - lastCategoriesFetchAtMillis > SHOP_CATALOG_CACHE_TTL_MS

    private fun isCampaignsStale(): Boolean =
        now() - lastCampaignsFetchAtMillis > SHOP_CATALOG_CACHE_TTL_MS

    private fun isHomeCatalogStale(maxAgeMillis: Long): Boolean =
        now() - lastHomeCatalogFetchAtMillis > maxAgeMillis

    private fun now(): Long = System.currentTimeMillis()

    private fun fallbackSearch(query: String): List<Product> {
        return products.value.filter {
            it.name.contains(query, ignoreCase = true) ||
                it.description.contains(query, ignoreCase = true)
        }
    }

    // Offline fallback for the similar-products endpoint: same category or
    // shared name words, over whatever catalog is already loaded.
    private fun localSimilarProducts(productId: String): List<Product> {
        val product = products.value.firstOrNull { it.id == productId } ?: return emptyList()
        return products.value
            .asSequence()
            .filter { it.id != product.id }
            .filter { candidate ->
                candidate.categoryId == product.categoryId || product.sharesNameWordsWith(candidate)
            }
            .take(SIMILAR_PRODUCTS_LIMIT)
            .toList()
    }

    private fun Product.sharesNameWordsWith(candidate: Product): Boolean {
        val currentWords = name.lowercase().splitToWords()
        val candidateWords = candidate.name.lowercase().splitToWords()
        return currentWords.isNotEmpty() && candidateWords.isNotEmpty() && currentWords.any(candidateWords::contains)
    }

    private fun String.splitToWords(): Set<String> =
        split(Regex("\\s+"))
            .map { it.trim() }
            .filter { it.isNotEmpty() }
            .toSet()
}

private const val SIMILAR_PRODUCTS_LIMIT = 6

private const val SHOP_CATALOG_CACHE_TTL_MS = 5 * 60 * 1000L
private const val HOME_CATALOG_CACHE_TTL_MS = 5 * 60 * 1000L
private const val HOME_CATALOG_DISPLAY_MAX_AGE_MS = 7 * 24 * 60 * 60 * 1000L
