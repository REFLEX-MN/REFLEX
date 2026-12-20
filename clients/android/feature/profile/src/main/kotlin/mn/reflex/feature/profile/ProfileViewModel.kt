package mn.reflex.feature.profile

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import mn.reflex.core.common.AnalyticsTracker
import mn.reflex.core.domain.model.StockAlert
import mn.reflex.core.domain.repository.StockAlertRepository
import mn.reflex.core.domain.repository.ProductRepository
import mn.reflex.core.domain.model.User
import mn.reflex.core.domain.repository.AuthRepository
import mn.reflex.core.domain.repository.FavoritesRepository
import javax.inject.Inject

data class ProfileStockAlertLine(val name: String, val alert: StockAlert)

data class ProfileUiState(
    val user: User? = null,
    val isAuthenticated: Boolean = false,
    val favoritesCount: Int = 0,
    val isDeletingAccount: Boolean = false,
    val deleteAccountError: String? = null,
    val accountDeleted: Boolean = false
)

private data class ProfileActionState(
    val isDeletingAccount: Boolean = false,
    val deleteAccountError: String? = null,
    val accountDeleted: Boolean = false
)

@HiltViewModel
class ProfileViewModel @Inject constructor(
    private val authRepository: AuthRepository,
    private val favoritesRepository: FavoritesRepository,
    private val productRepository: ProductRepository,
    private val stockAlertRepository: StockAlertRepository,
    private val analyticsTracker: AnalyticsTracker
) : ViewModel() {

    private val actionState = MutableStateFlow(ProfileActionState())
    private val alerts = MutableStateFlow<List<StockAlert>>(emptyList())
    val stockAlertLines = combine(alerts, productRepository.getProducts()) { alerts, products ->
        alerts.sortedBy { it.status.ordinal }.mapNotNull { alert ->
            products.firstOrNull { it.id == alert.productId }?.let { ProfileStockAlertLine(it.name, alert) }
        }
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), emptyList())

    init {
        viewModelScope.launch {
            authRepository.currentUser.collectLatest { user ->
                alerts.value = if (user == null) emptyList()
                    else runCatching { stockAlertRepository.fetchAlerts() }.getOrDefault(emptyList())
                if (alerts.value.isNotEmpty()) runCatching { productRepository.refreshShopCatalog() }
            }
        }
    }

    val uiState = combine(
        authRepository.currentUser,
        authRepository.isAuthenticated,
        favoritesRepository.favoriteIds,
        actionState
    ) { user, isAuth, favorites, action ->
        ProfileUiState(
            user = user,
            isAuthenticated = isAuth,
            favoritesCount = favorites.size,
            isDeletingAccount = action.isDeletingAccount,
            deleteAccountError = action.deleteAccountError,
            accountDeleted = action.accountDeleted
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), ProfileUiState())

    fun signOut() {
        viewModelScope.launch { runCatching { authRepository.signOut() } }
    }

    fun deleteAccount() {
        viewModelScope.launch {
            if (actionState.value.isDeletingAccount) return@launch

            actionState.update {
                it.copy(
                    isDeletingAccount = true,
                    deleteAccountError = null,
                    accountDeleted = false
                )
            }

            runCatching {
                authRepository.deleteAccount()
            }.onSuccess {
                actionState.update {
                    it.copy(
                        isDeletingAccount = false,
                        accountDeleted = true
                    )
                }
            }.onFailure { error ->
                actionState.update {
                    it.copy(
                        isDeletingAccount = false,
                        deleteAccountError = error.message ?: "Бүртгэл устгаж чадсангүй"
                    )
                }
            }
        }
    }

    fun clearDeleteAccountError() {
        actionState.update { it.copy(deleteAccountError = null) }
    }

    fun clearAccountDeleted() {
        actionState.update { it.copy(accountDeleted = false) }
    }

    fun trackScreen() {
        analyticsTracker.trackEvent(
            "screen_view",
            mapOf(
                "screen_name" to "Profile",
                "screen_class" to "Profile"
            )
        )
    }
}
