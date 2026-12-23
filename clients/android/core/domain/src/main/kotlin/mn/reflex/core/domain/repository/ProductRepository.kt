package mn.reflex.core.domain.repository

import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flowOf
import mn.reflex.core.domain.model.Campaign
import mn.reflex.core.domain.model.Category
import mn.reflex.core.domain.model.HomeCatalog
import mn.reflex.core.domain.model.HomeSettings
import mn.reflex.core.domain.model.Product

enum class ProductLoadState { LOADING, LOADED, FAILED }

interface ProductRepository {
    val productLoadState: Flow<ProductLoadState> get() = flowOf(ProductLoadState.LOADED)
    fun getHomeCatalog(): Flow<HomeCatalog?>
    fun getProducts(): Flow<List<Product>>
    fun getCategories(): Flow<List<Category>>
    fun getCampaigns(): Flow<List<Campaign>>
    fun getHomeSettings(): Flow<HomeSettings>
    suspend fun fetchHomeCatalog(force: Boolean = false): HomeCatalog?
    suspend fun refreshHomeCatalogIfStale(staleAfterMillis: Long = 60_000L): HomeCatalog? = fetchHomeCatalog()
    suspend fun refreshShopCatalog(force: Boolean = false) = Unit
    suspend fun getProduct(id: String): Product?

    /**
     * Backend-ranked similar products for the PDP rail; implementations fall
     * back to a local heuristic over the loaded catalog when the request fails.
     */
    suspend fun getSimilarProducts(productId: String): List<Product>
    suspend fun searchProducts(query: String): List<Product>
    suspend fun getProductsByCategory(categoryId: String): List<Product>
}
