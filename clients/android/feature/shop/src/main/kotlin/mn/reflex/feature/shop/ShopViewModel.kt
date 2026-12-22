package mn.reflex.feature.shop

import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.FlowPreview
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.debounce
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import mn.reflex.core.common.AnalyticsTracker
import mn.reflex.core.common.Constants
import mn.reflex.core.domain.model.Category
import mn.reflex.core.domain.model.HomeCatalog
import mn.reflex.core.domain.model.Product
import mn.reflex.core.domain.model.ProductSize
import mn.reflex.core.domain.repository.FavoritesRepository
import mn.reflex.core.domain.repository.ProductLoadState
import mn.reflex.core.domain.repository.ProductRepository
import mn.reflex.core.domain.repository.SearchRepository
import javax.inject.Inject

enum class SortOption(val label: String) {
    NEWEST("Шинэ"),
    PRICE_ASC("Үнэ ↑"),
    PRICE_DESC("Үнэ ↓"),
    DISCOUNT("Хямдрал")
}

private const val MAX_FILTER_PRICE = 500000f

/** One row of the text-only shop landing menu. */
data class ShopMenuRow(
    val categoryId: String,
    val title: String,
    val count: Int,
    // Highest "-N%" among discounted products; only set for the sale row when a sale exists.
    val saleBadgePercent: Int? = null
)

data class ShopUiState(
    val products: List<Product> = emptyList(),
    val filteredProducts: List<Product> = emptyList(),
    val menuRows: List<ShopMenuRow> = emptyList(),
    val visibleFilterSizes: List<ProductSize> = emptyList(),
    val categories: List<Category> = emptyList(),
    val selectedCategoryId: String? = null,
    val searchQuery: String = "",
    val sortOption: SortOption = SortOption.NEWEST,
    val selectedSizes: Set<ProductSize> = emptySet(),
    val priceRange: ClosedFloatingPointRange<Float> = 0f..MAX_FILTER_PRICE,
    val priceFilterActive: Boolean = false,
    val favoriteIds: Set<String> = emptySet(),
    val searchHistory: List<String> = emptyList(),
    val isLoading: Boolean = true,
    val loadFailed: Boolean = false,
    val isSearching: Boolean = false
)

@OptIn(FlowPreview::class)
@HiltViewModel
class ShopViewModel @Inject constructor(
    private val productRepository: ProductRepository,
    private val favoritesRepository: FavoritesRepository,
    private val searchRepository: SearchRepository,
    private val analyticsTracker: AnalyticsTracker,
    private val savedStateHandle: SavedStateHandle = SavedStateHandle()
) : ViewModel() {

    private val _searchQuery = savedStateHandle.getStateFlow("shop.query", "")
    private val _selectedCategoryId = savedStateHandle.getStateFlow<String?>("shop.category", null)
    private val _sortOption = MutableStateFlow(
        SortOption.entries.firstOrNull { it.name == savedStateHandle.get<String>("shop.sort") } ?: SortOption.NEWEST
    )
    private val _selectedSizes = MutableStateFlow(
        savedStateHandle.get<ArrayList<String>>("shop.sizes").orEmpty().mapNotNull { ProductSize.fromRaw(it) }.toSet()
    )
    private val _priceRange = MutableStateFlow(
        (savedStateHandle.get<Float>("shop.priceMin") ?: 0f)..
            (savedStateHandle.get<Float>("shop.priceMax") ?: MAX_FILTER_PRICE)
    )
    private val _priceFilterActive = savedStateHandle.getStateFlow("shop.priceActive", false)

    private val catalogProducts = combine(
        productRepository.getProducts(),
        productRepository.getHomeCatalog()
    ) { products, homeCatalog ->
        CatalogProducts(products = products, homeCatalog = homeCatalog)
    }

    private val filterState = combine(
        _searchQuery,
        _selectedCategoryId,
        _sortOption,
        _selectedSizes,
        _priceRange,
        _priceFilterActive
    ) { values ->
        @Suppress("UNCHECKED_CAST")
        FilterState(
            query = values[0] as String,
            categoryId = values[1] as String?,
            sort = values[2] as SortOption,
            sizes = values[3] as Set<ProductSize>,
            priceRange = values[4] as ClosedFloatingPointRange<Float>,
            priceFilterActive = values[5] as Boolean
        )
    }

    private val catalogUiState = combine(
        catalogProducts,
        productRepository.getCategories(),
        filterState
    ) { catalogProducts, categories, filters ->
        val products = catalogProducts.products
        val homeCatalog = catalogProducts.homeCatalog
        val filteredResult = applyFilters(products, homeCatalog, filters)
        val shopCategories = shopCategories(categories, products)
        ShopCatalogUiState(
            products = products,
            filteredProducts = filteredResult.filteredProducts,
            menuRows = menuRows(shopCategories, products),
            visibleFilterSizes = ProductSize.visibleFilterSizes(filteredResult.productsBeforeSize),
            categories = shopCategories,
            selectedCategoryId = filters.categoryId,
            searchQuery = filters.query,
            sortOption = filters.sort,
            selectedSizes = filters.sizes,
            priceRange = filters.priceRange,
            priceFilterActive = filters.priceFilterActive
        )
    }

    val uiState = combine(
        catalogUiState,
        favoritesRepository.favoriteIds,
        searchRepository.searchHistory,
        productRepository.productLoadState
    ) { catalogState, favorites, history, loadState ->
        ShopUiState(
            products = catalogState.products,
            filteredProducts = catalogState.filteredProducts,
            menuRows = catalogState.menuRows,
            visibleFilterSizes = catalogState.visibleFilterSizes,
            categories = catalogState.categories,
            selectedCategoryId = catalogState.selectedCategoryId,
            searchQuery = catalogState.searchQuery,
            sortOption = catalogState.sortOption,
            selectedSizes = catalogState.selectedSizes,
            priceRange = catalogState.priceRange,
            priceFilterActive = catalogState.priceFilterActive,
            favoriteIds = favorites,
            searchHistory = history,
            isLoading = catalogState.products.isEmpty() && loadState == ProductLoadState.LOADING,
            loadFailed = catalogState.products.isEmpty() && loadState == ProductLoadState.FAILED
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), ShopUiState())

    init {
        viewModelScope.launch {
            productRepository.refreshShopCatalog()
        }
        val restoredCategory = _selectedCategoryId.value
        if (restoredCategory != null && restoredCategory !in setOf(Category.NEW_ARRIVALS_ID, Category.SALE_ID)) {
            viewModelScope.launch {
                val categories = productRepository.getCategories().first { it.isNotEmpty() }
                if (_selectedCategoryId.value == restoredCategory &&
                    categories.none { it.id == restoredCategory }
                ) {
                    selectCategory(null)
                }
            }
        }
    }

    fun retryCatalog() {
        if (!uiState.value.loadFailed) return
        viewModelScope.launch { productRepository.refreshShopCatalog(force = true) }
    }

    fun toggleFavorite(productId: String) {
        viewModelScope.launch { favoritesRepository.toggleFavorite(productId) }
    }

    fun setSearchQuery(query: String) {
        savedStateHandle["shop.query"] = query
    }

    fun submitSearch(query: String) {
        if (query.isNotBlank()) {
            viewModelScope.launch { searchRepository.addSearchQuery(query) }
        }
    }

    fun selectCategory(categoryId: String?) {
        savedStateHandle["shop.category"] = if (categoryId == Category.ALL_ID) null else categoryId
    }

    fun selectCategoryFromNavigation(categoryId: String?) {
        // A recreated category destination repeats its initial navigation effect.
        if (savedStateHandle.get<String>("shop.navigationCategory") == categoryId) return
        savedStateHandle["shop.navigationCategory"] = categoryId
        selectCategory(categoryId)
        setSearchQuery("")
        clearFilters()
    }

    fun setSortOption(option: SortOption) {
        _sortOption.value = option
        savedStateHandle["shop.sort"] = option.name
    }

    fun toggleSize(size: ProductSize) {
        _selectedSizes.update { current ->
            if (current.contains(size)) current - size else current + size
        }
        savedStateHandle["shop.sizes"] = ArrayList(_selectedSizes.value.map { it.rawValue })
    }

    fun setPriceRange(range: ClosedFloatingPointRange<Float>) {
        _priceRange.value = range
        savedStateHandle["shop.priceMin"] = range.start
        savedStateHandle["shop.priceMax"] = range.endInclusive
    }

    fun setPriceFilterActive(active: Boolean) {
        savedStateHandle["shop.priceActive"] = active
    }

    fun clearFilters() {
        setSortOption(SortOption.NEWEST)
        _selectedSizes.value = emptySet()
        savedStateHandle["shop.sizes"] = arrayListOf<String>()
        setPriceRange(0f..MAX_FILTER_PRICE)
        setPriceFilterActive(false)
    }

    fun trackFilterApplied() {
        val params = mutableMapOf(
            "sizes" to _selectedSizes.value.joinToString(",") { it.rawValue },
            "sort_option" to _sortOption.value.label
        )

        if (_priceFilterActive.value) {
            params["price_min"] = _priceRange.value.start.toLong().toString()
            params["price_max"] = _priceRange.value.endInclusive.toLong().toString()
        }

        _selectedCategoryId.value?.let { categoryId ->
            params["item_category"] = categoryId
        }

        analyticsTracker.trackEvent("filter_applied", params)
    }

    fun trackScreen() {
        analyticsTracker.trackEvent(
            "screen_view",
            mapOf(
                "screen_name" to "Shop",
                "screen_class" to "Shop"
            )
        )
    }

    fun trackSelectCategory(category: Category) {
        analyticsTracker.trackEvent(
            "select_content",
            mapOf(
                "content_type" to "category",
                "item_id" to category.id,
                "item_name" to category.name
            )
        )
    }

    fun removeSearchHistoryItem(query: String) {
        viewModelScope.launch { searchRepository.removeSearchQuery(query) }
    }

    fun clearSearchHistory() {
        viewModelScope.launch { searchRepository.clearSearchHistory() }
    }

    private data class FilterState(
        val query: String,
        val categoryId: String?,
        val sort: SortOption,
        val sizes: Set<ProductSize>,
        val priceRange: ClosedFloatingPointRange<Float>,
        val priceFilterActive: Boolean
    )

    private data class ShopCatalogUiState(
        val products: List<Product>,
        val filteredProducts: List<Product>,
        val menuRows: List<ShopMenuRow>,
        val visibleFilterSizes: List<ProductSize>,
        val categories: List<Category>,
        val selectedCategoryId: String?,
        val searchQuery: String,
        val sortOption: SortOption,
        val selectedSizes: Set<ProductSize>,
        val priceRange: ClosedFloatingPointRange<Float>,
        val priceFilterActive: Boolean
    )

    private data class CatalogProducts(
        val products: List<Product>,
        val homeCatalog: HomeCatalog?
    )

    private data class FilteredProducts(
        val productsBeforeSize: List<Product>,
        val filteredProducts: List<Product>
    )

    private fun applyFilters(
        products: List<Product>,
        homeCatalog: HomeCatalog?,
        filters: FilterState
    ): FilteredProducts {
        var result = applyPreSizeFilters(products, homeCatalog, filters)
        val productsBeforeSize = result

        // Size filter
        if (filters.sizes.isNotEmpty()) {
            result = result.filter { product ->
                product.sizes.any { it in filters.sizes }
            }
        }

        // Price filter
        if (filters.priceFilterActive) {
            result = result.filter {
                val price = it.price.toFloat()
                price in filters.priceRange
            }
        }

        // Sort
        result = when (filters.sort) {
            SortOption.NEWEST -> result
            SortOption.PRICE_ASC -> result.sortedBy { it.price }
            SortOption.PRICE_DESC -> result.sortedByDescending { it.price }
            SortOption.DISCOUNT -> result.sortedByDescending { it.discountPercentage ?: 0 }
        }

        return FilteredProducts(
            productsBeforeSize = productsBeforeSize,
            filteredProducts = result
        )
    }

    private fun applyPreSizeFilters(
        products: List<Product>,
        homeCatalog: HomeCatalog?,
        filters: FilterState
    ): List<Product> {
        var result = baseProductsForFilters(products, homeCatalog, filters.categoryId)

        filters.categoryId?.let { catId ->
            result = when (catId) {
                Category.NEW_ARRIVALS_ID -> result.filter { it.isNewArrival }
                Category.SALE_ID -> result.filter { it.hasDiscount }
                else -> result.filter { product -> product.matchesShopCategory(catId) }
            }
        }

        if (filters.query.isNotBlank()) {
            result = result.filter {
                it.name.contains(filters.query.trim(), ignoreCase = true) ||
                    it.description.contains(filters.query.trim(), ignoreCase = true)
            }
        }

        return result
    }

    private fun baseProductsForFilters(
        products: List<Product>,
        homeCatalog: HomeCatalog?,
        categoryId: String?
    ): List<Product> {
        return when (categoryId) {
            Category.NEW_ARRIVALS_ID -> uniqueProducts(products + homeCatalog?.newArrivals.orEmpty())
            Category.SALE_ID -> uniqueProducts(products + homeCatalog?.saleProducts.orEmpty())
            else -> products
        }
    }

    private fun uniqueProducts(products: List<Product>): List<Product> {
        val seen = mutableSetOf<String>()
        return products.filter { product -> seen.add(product.id) }
    }

    /** Rows for the type-menu landing: category name + live product count. */
    private fun menuRows(categories: List<Category>, products: List<Product>): List<ShopMenuRow> {
        val virtualIds = setOf(Category.ALL_ID, Category.NEW_ARRIVALS_ID, Category.SALE_ID)
        val ordered = categories.filterNot { it.id in virtualIds } + listOf(
            Category(id = Category.NEW_ARRIVALS_ID, name = "ШИНЭ ИРСЭН"),
            Category(id = Category.SALE_ID, name = "ХЯМДРАЛ")
        )
        return ordered.map { category ->
            val count = when (category.id) {
                Category.ALL_ID -> products.size
                Category.NEW_ARRIVALS_ID -> products.count { it.isNewArrival }
                Category.SALE_ID -> products.count { it.hasDiscount }
                else -> products.count { it.matchesShopCategory(category.id) }
            }
            ShopMenuRow(
                categoryId = category.id,
                title = category.name,
                count = count,
                saleBadgePercent = if (category.id == Category.SALE_ID) {
                    products.filter { it.hasDiscount }.mapNotNull { it.discountPercentage }.maxOrNull()
                } else {
                    null
                }
            )
        }
    }

    private fun shopCategories(source: List<Category>, products: List<Product>): List<Category> {
        val virtualCategories = buildList {
            add(Category(id = Category.ALL_ID, name = "БҮГД", icon = "square.grid.2x2", sortOrder = -30))
            if (products.isEmpty() || products.any { it.isNewArrival }) {
                add(Category(id = Category.NEW_ARRIVALS_ID, name = "ШИНЭ ИРСЭН", icon = "sparkles", sortOrder = -20))
            }
            if (products.isEmpty() || products.any { it.hasDiscount }) {
                add(Category(id = Category.SALE_ID, name = "ХЯМДРАЛ", icon = "tag", sortOrder = -10))
            }
        }
        return (virtualCategories + source)
            .distinctBy { it.id }
            .sortedWith(compareBy<Category> { it.sortOrder }.thenBy { it.name.lowercase() })
    }
}

private fun Product.matchesShopCategory(categoryId: String): Boolean {
    return when (categoryId) {
        Category.ALL_ID -> true
        "dresses" -> name.contains("платье", ignoreCase = true) ||
            name.contains("даашинз", ignoreCase = true)
        "tops" -> name.contains("цамц", ignoreCase = true) ||
            name.contains("блуз", ignoreCase = true)
        "bottoms" -> name.contains("өмд", ignoreCase = true) ||
            name.contains("юбка", ignoreCase = true)
        "outerwear" -> name.contains("хүрэм", ignoreCase = true) ||
            name.contains("куртк", ignoreCase = true)
        "shoes" -> name.contains("гутал", ignoreCase = true) ||
            name.contains("өсгий", ignoreCase = true)
        "accessories" -> name.contains("аксессуар", ignoreCase = true) ||
            name.contains("бүс", ignoreCase = true)
        else -> this.categoryId == categoryId
    }
}
