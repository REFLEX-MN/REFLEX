package mn.reflex

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import mn.reflex.core.common.ConnectivityMonitor
import mn.reflex.core.domain.repository.CartRepository
import mn.reflex.core.domain.repository.ProductRepository
import javax.inject.Inject

@HiltViewModel
class AppShellViewModel @Inject constructor(
    connectivityMonitor: ConnectivityMonitor,
    private val cartRepository: CartRepository,
    private val productRepository: ProductRepository,
    orderUpdateMonitor: OrderUpdateMonitor
) : ViewModel() {
    private val _transientError = MutableStateFlow<String?>(null)
    val transientError = _transientError.asStateFlow()

    val isOnline = connectivityMonitor.isOnline
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), true)

    val cartItemCount = cartRepository.cartItemCount
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), 0)

    init {
        orderUpdateMonitor.start(viewModelScope)
        viewModelScope.launch {
            productRepository.fetchHomeCatalog()
        }
    }

    fun showTransientError(message: String) {
        _transientError.value = message
    }

    fun refreshHomeCatalogIfStale() {
        viewModelScope.launch {
            productRepository.refreshHomeCatalogIfStale(HOME_CATALOG_FOREGROUND_STALE_MS)
        }
    }

    fun consumeTransientError() {
        _transientError.value = null
    }
}

private const val HOME_CATALOG_FOREGROUND_STALE_MS = 60_000L
