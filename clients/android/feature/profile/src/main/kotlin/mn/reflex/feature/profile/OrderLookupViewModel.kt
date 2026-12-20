package mn.reflex.feature.profile

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import mn.reflex.core.domain.model.Order
import mn.reflex.core.domain.repository.AuthRepository
import mn.reflex.core.domain.repository.OrderRepository
import javax.inject.Inject

data class OrderLookupUiState(
    val orders: List<Order> = emptyList(),
    val isLoading: Boolean = false,
    val isAuthenticated: Boolean = false,
    val error: String? = null
)

@HiltViewModel
class OrderLookupViewModel @Inject constructor(
    private val orderRepository: OrderRepository,
    private val authRepository: AuthRepository
) : ViewModel() {

    private val _uiState = MutableStateFlow(OrderLookupUiState(isLoading = true))
    val uiState = _uiState
    private var allOrders: List<Order> = emptyList()
    private var currentUserId: String? = null
    private var ordersJob: Job? = null

    init {
        observeOrders()
    }

    private fun observeOrders() {
        viewModelScope.launch {
            authRepository.currentUser.collectLatest { user ->
                if (user == null) {
                    currentUserId = null
                    ordersJob?.cancel()
                    allOrders = emptyList()
                    _uiState.value = OrderLookupUiState(
                        orders = emptyList(),
                        isLoading = false,
                        isAuthenticated = false,
                        error = null
                    )
                    return@collectLatest
                }

                currentUserId = user.id
                startOrdersObservation(user.id)
            }
        }
    }

    fun retryLoadOrders() {
        val userId = currentUserId ?: return
        startOrdersObservation(userId)
    }

    private fun startOrdersObservation(userId: String) {
        ordersJob?.cancel()
        _uiState.update {
            it.copy(
                isAuthenticated = true,
                isLoading = true,
                error = null
            )
        }
        ordersJob = viewModelScope.launch {
            orderRepository.getOrdersByUser(userId)
                .catch {
                    _uiState.update {
                        it.copy(
                            orders = visibleOrders(allOrders),
                            isLoading = false,
                            error = "Захиалга ачаалахад алдаа гарлаа"
                        )
                    }
                }
                .collect { orders ->
                    allOrders = orders
                    _uiState.update {
                        it.copy(
                            orders = visibleOrders(orders),
                            isLoading = false,
                            error = null
                        )
                    }
                }
        }
    }

    suspend fun hideOrderFromHistory(order: Order): String? {
        if (!order.isCompleted) {
            return "Зөвхөн хүргэгдсэн захиалгыг түүхээс устгах боломжтой"
        }
        return runCatching {
            orderRepository.hideOrderFromHistory(order.id)
            applyHideMutation(order.id, System.currentTimeMillis())
        }.fold(
            onSuccess = { null },
            onFailure = { error -> error.message ?: "Захиалгыг түүхээс устгах үед алдаа гарлаа" }
        )
    }

    private fun applyHideMutation(orderId: String, archivedAt: Long?) {
        allOrders = allOrders.map { order ->
            if (order.id == orderId) {
                order.copy(customerArchivedAt = archivedAt)
            } else {
                order
            }
        }

        _uiState.update {
            it.copy(
                orders = visibleOrders(allOrders),
                error = null
            )
        }
    }

    private fun visibleOrders(orders: List<Order>): List<Order> = orders.filter { !it.isArchived }
}
