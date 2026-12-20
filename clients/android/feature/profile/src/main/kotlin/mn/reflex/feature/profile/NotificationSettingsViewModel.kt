package mn.reflex.feature.profile

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import mn.reflex.core.data.local.UserPreferencesDataStore
import mn.reflex.core.data.notifications.NotificationRegistrationService
import javax.inject.Inject

data class NotificationSettingsUiState(
    val orders: Boolean = true,
    val promos: Boolean = true,
    val newArrivals: Boolean = false,
    val isLoading: Boolean = false
)

@HiltViewModel
class NotificationSettingsViewModel @Inject constructor(
    private val prefs: UserPreferencesDataStore,
    private val notificationRegistrationService: NotificationRegistrationService
) : ViewModel() {

    private val _uiState = MutableStateFlow(NotificationSettingsUiState())
    val uiState = _uiState.asStateFlow()

    init {
        viewModelScope.launch {
            combine(
                prefs.orderNotifications,
                prefs.promoNotifications,
                prefs.newArrivalNotifications
            ) { orders, promos, newArrivals ->
                NotificationSettingsUiState(
                    orders = orders,
                    promos = promos,
                    newArrivals = newArrivals
                )
            }.collect { state ->
                _uiState.value = state
            }
        }
    }

    fun loadPreferences() {
        viewModelScope.launch {
            _uiState.update { it.copy(isLoading = true) }
            try {
                notificationRegistrationService.loadPreferences()
            } catch (_: Exception) {
                // Keep local/default preferences, matching iOS fallback behavior.
            } finally {
                _uiState.update { it.copy(isLoading = false) }
            }
        }
    }

    fun setOrders(value: Boolean) {
        viewModelScope.launch {
            _uiState.update { it.copy(isLoading = true) }
            try {
                prefs.setOrderNotifications(value)
                notificationRegistrationService.syncPreferences()
            } finally {
                _uiState.update { it.copy(isLoading = false) }
            }
        }
        _uiState.update { it.copy(orders = value) }
    }

    fun setPromos(value: Boolean) {
        viewModelScope.launch {
            _uiState.update { it.copy(isLoading = true) }
            try {
                prefs.setPromoNotifications(value)
                notificationRegistrationService.syncPreferences()
            } finally {
                _uiState.update { it.copy(isLoading = false) }
            }
        }
        _uiState.update { it.copy(promos = value) }
    }

    fun setNewArrivals(value: Boolean) {
        viewModelScope.launch {
            _uiState.update { it.copy(isLoading = true) }
            try {
                prefs.setNewArrivalNotifications(value)
                notificationRegistrationService.syncPreferences()
            } finally {
                _uiState.update { it.copy(isLoading = false) }
            }
        }
        _uiState.update { it.copy(newArrivals = value) }
    }
}
