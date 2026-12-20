package mn.reflex.feature.home

import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import mn.reflex.core.common.AnalyticsTracker
import mn.reflex.core.domain.model.Product
import mn.reflex.core.domain.repository.FavoritesRepository
import mn.reflex.core.domain.repository.ProductRepository

/** [title] is null while the home payload loads or when no section has this id. */
data class CollectionUiState(
    val title: String? = null,
    val products: List<Product> = emptyList(),
    val favoriteIds: Set<String> = emptySet(),
    val isLoading: Boolean = true
)

/**
 * One home section shown as its own screen (reflex://collection/<sectionId>),
 * like iOS CollectionView. Products come from the home payload; a cold start
 * from a push fetches it first.
 */
@HiltViewModel
class CollectionViewModel @Inject constructor(
    savedStateHandle: SavedStateHandle,
    private val productRepository: ProductRepository,
    private val favoritesRepository: FavoritesRepository,
    private val analyticsTracker: AnalyticsTracker
) : ViewModel() {

    private val sectionId: String = savedStateHandle.get<String>("sectionId").orEmpty()
    private val isFetching = MutableStateFlow(true)

    val uiState = combine(
        productRepository.getHomeCatalog(),
        favoritesRepository.favoriteIds,
        isFetching
    ) { catalog, favoriteIds, fetching ->
        val section = catalog?.homeSections?.firstOrNull { it.id == sectionId }
        CollectionUiState(
            title = section?.title,
            products = section?.products.orEmpty().distinctBy { it.id },
            favoriteIds = favoriteIds,
            isLoading = section == null && fetching
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), CollectionUiState())

    init {
        viewModelScope.launch {
            // Cheap when home already loaded: the repository returns its fresh cache.
            productRepository.fetchHomeCatalog()
            isFetching.value = false
        }
    }

    fun toggleFavorite(productId: String) {
        viewModelScope.launch { favoritesRepository.toggleFavorite(productId) }
    }

    fun trackScreen() {
        analyticsTracker.trackEvent(
            "screen_view",
            mapOf("screen_name" to "Collection", "screen_class" to "Collection")
        )
    }
}
