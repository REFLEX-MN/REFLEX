package mn.reflex.core.common

import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.asSharedFlow
import javax.inject.Inject
import javax.inject.Singleton

data class SnackbarMessage(
    val message: String,
    val isError: Boolean = false
)

@Singleton
class SnackbarManager @Inject constructor() {
    private val _messages = MutableSharedFlow<SnackbarMessage>(extraBufferCapacity = 1)
    val messages = _messages.asSharedFlow()

    fun showMessage(message: String) {
        _messages.tryEmit(SnackbarMessage(message))
    }

    fun showError(message: String) {
        _messages.tryEmit(SnackbarMessage(message, isError = true))
    }
}
