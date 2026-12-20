package mn.reflex.feature.profile

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import mn.reflex.core.domain.model.User
import mn.reflex.core.domain.repository.AuthRepository
import mn.reflex.core.domain.repository.UserRepository
import javax.inject.Inject

data class EditProfileUiState(
    val user: User? = null,
    val fullName: String = "",
    val email: String = "",
    val isLoading: Boolean = false,
    val isSaving: Boolean = false,
    val error: String? = null,
    val isSaved: Boolean = false
)

@HiltViewModel
class EditProfileViewModel @Inject constructor(
    private val authRepository: AuthRepository,
    private val userRepository: UserRepository
) : ViewModel() {

    private val _uiState = MutableStateFlow(EditProfileUiState(isLoading = true))
    val uiState = _uiState.asStateFlow()

    init {
        viewModelScope.launch {
            val authUser = authRepository.currentUser.first()
            if (authUser == null) {
                _uiState.update { it.copy(isLoading = false, error = "Нэвтэрч орно уу") }
                return@launch
            }

            val user = userRepository.getUser(authUser.id) ?: authUser
            _uiState.update {
                it.copy(
                    user = user,
                    fullName = user.fullName.orEmpty(),
                    email = user.email.orEmpty(),
                    isLoading = false
                )
            }
        }
    }

    fun updateFullName(value: String) {
        _uiState.update { it.copy(fullName = value, isSaved = false, error = null) }
    }

    fun updateEmail(value: String) {
        _uiState.update { it.copy(email = value, isSaved = false, error = null) }
    }

    fun save() {
        val user = _uiState.value.user ?: return
        viewModelScope.launch {
            _uiState.update { it.copy(isSaving = true, error = null) }
            try {
                userRepository.updateUser(
                    user.copy(
                        fullName = _uiState.value.fullName.ifBlank { null },
                        email = _uiState.value.email.ifBlank { null }
                    )
                )
                _uiState.update { it.copy(isSaving = false, isSaved = true) }
            } catch (e: Exception) {
                _uiState.update { it.copy(isSaving = false, error = "Алдаа гарлаа. Дахин оролдоно уу.") }
            }
        }
    }
}
