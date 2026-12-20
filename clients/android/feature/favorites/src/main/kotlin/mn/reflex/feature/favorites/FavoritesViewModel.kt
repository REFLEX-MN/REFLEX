package mn.reflex.feature.favorites

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import mn.reflex.core.common.AnalyticsTracker
import mn.reflex.core.domain.model.Product
import mn.reflex.core.domain.repository.FavoritesRepository
import mn.reflex.core.domain.repository.ProductRepository
import javax.inject.Inject

data class FavoritesUiState(
    val products: List<Product> = emptyList(),
    val favoriteIds: Set<String> = emptySet(),
    val error: String? = null,
    val isLoading: Boolean = true
)

@HiltViewModel
class FavoritesViewModel @Inject constructor(
    private val productRepository: ProductRepository,
    private val favoritesRepository: FavoritesRepository,
    private val analyticsTracker: AnalyticsTracker
) : ViewModel() {

    private val isRefreshingCatalog = MutableStateFlow(true)

    private val loadError = MutableStateFlow<String?>(null)

    val uiState = combine(
        productRepository.getProducts(),
        favoritesRepository.favoriteIds,
        isRefreshingCatalog,
        loadError
    ) { products, favoriteIds, isRefreshing, error ->
        val favoriteProducts = products.filter { favoriteIds.contains(it.id) }
        FavoritesUiState(
            products = favoriteProducts,
            favoriteIds = favoriteIds,
            error = error,
            isLoading = isRefreshing && favoriteIds.isNotEmpty() && products.isEmpty()
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), FavoritesUiState())

    init { reload() }

    fun reload() {
        viewModelScope.launch {
            isRefreshingCatalog.value = true
            loadError.value = null
            try {
                productRepository.refreshShopCatalog(force = true)
            } catch (cancelled: kotlinx.coroutines.CancellationException) {
                throw cancelled
            } catch (error: Exception) {
                loadError.value = "Таалагдсан бүтээгдэхүүнүүдийг ачаалж чадсангүй"
            } finally {
                isRefreshingCatalog.value = false
            }
        }
    }

    fun toggleFavorite(productId: String) {
        viewModelScope.launch { favoritesRepository.toggleFavorite(productId) }
    }

    fun trackScreen() {
        analyticsTracker.trackEvent(
            "screen_view",
            mapOf(
                "screen_name" to "Favorites",
                "screen_class" to "Favorites"
            )
        )
    }

}
