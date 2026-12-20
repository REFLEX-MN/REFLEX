package mn.reflex.feature.profile

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import mn.reflex.core.domain.model.Order
import mn.reflex.core.domain.model.OrderTimeline
import mn.reflex.core.domain.repository.OrderRepository
import javax.inject.Inject

data class OrderDetailUiState(
    val order: Order? = null,
    // Server-derived timeline; null means unavailable and the screen falls back
    // to the locally synthesized steps.
    val timeline: OrderTimeline? = null,
    val isLoading: Boolean = false,
    val error: String? = null
)

@HiltViewModel
class OrderDetailViewModel @Inject constructor(
    private val orderRepository: OrderRepository
) : ViewModel() {

    private val _uiState = MutableStateFlow(OrderDetailUiState(isLoading = true))
    val uiState = _uiState.asStateFlow()
    private var loadJob: Job? = null
    private var timelineJob: Job? = null

    fun loadOrder(orderId: String) {
        loadJob?.cancel()
        _uiState.value = OrderDetailUiState(isLoading = true)
        loadTimeline(orderId)
        loadJob = viewModelScope.launch {
            orderRepository.listenToOrder(orderId)
                .catch {
                    _uiState.update {
                        it.copy(
                            order = null,
                            isLoading = false,
                            error = "Захиалга ачаалахад алдаа гарлаа"
                        )
                    }
                }
                .collect { order ->
                    _uiState.update {
                        if (order == null) {
                            it.copy(
                                order = null,
                                isLoading = false,
                                error = "Захиалга олдсонгүй"
                            )
                        } else {
                            it.copy(order = order, isLoading = false, error = null)
                        }
                    }
                }
        }
    }

    private fun loadTimeline(orderId: String) {
        timelineJob?.cancel()
        timelineJob = viewModelScope.launch {
            val timeline = runCatching { orderRepository.getOrderTimeline(orderId) }.getOrNull()
            _uiState.update { it.copy(timeline = timeline) }
        }
    }
}
