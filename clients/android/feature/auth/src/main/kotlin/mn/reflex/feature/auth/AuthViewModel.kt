package mn.reflex.feature.auth

import android.app.Activity
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import mn.reflex.core.common.Constants
import mn.reflex.core.common.SnackbarManager
import mn.reflex.core.domain.model.User
import mn.reflex.core.domain.repository.AuthRepository
import mn.reflex.core.network.firebase.FirebaseAuthDataSource
import javax.inject.Inject

data class AuthUiState(
    val phone: String = "",
    val otp: String = "",
    val isLoading: Boolean = false,
    val codeSent: Boolean = false,
    val error: String? = null,
    val resendCountdown: Int = 0,
    val user: User? = null
)

@HiltViewModel
class AuthViewModel @Inject constructor(
    private val authRepository: AuthRepository,
    private val authDataSource: FirebaseAuthDataSource,
    private val snackbarManager: SnackbarManager,
    private val savedStateHandle: SavedStateHandle = SavedStateHandle()
) : ViewModel() {

    private val _uiState = MutableStateFlow(AuthUiState())
    val uiState = _uiState.asStateFlow()
    private var resendCountdownJob: Job? = null

    val isAuthenticated = authRepository.isAuthenticated
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), false)

    val currentUser = authRepository.currentUser
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), null)

    init {
        viewModelScope.launch {
            authRepository.currentUser.collect { user ->
                val owner = user?.id.orEmpty()
                val previousOwner = savedStateHandle.get<String>("auth.owner")
                if (previousOwner != null && previousOwner != owner) {
                    val signedInUser = _uiState.value.user?.takeIf { it.id == owner }
                    resetState()
                    _uiState.value = _uiState.value.copy(user = signedInUser)
                } else if (_uiState.value == AuthUiState()) {
                    _uiState.value = AuthUiState(phone = savedStateHandle["auth.phone"] ?: "")
                }
                savedStateHandle["auth.owner"] = owner
            }
        }
    }

    fun updatePhone(phone: String) {
        if (phone.length <= Constants.PHONE_LENGTH && phone.all { it.isDigit() }) {
            _uiState.value = _uiState.value.copy(phone = phone, error = null)
            savedStateHandle["auth.phone"] = phone
        }
    }

    fun updateOtp(otp: String) {
        if (otp.length <= Constants.OTP_LENGTH && otp.all { it.isDigit() }) {
            _uiState.value = _uiState.value.copy(otp = otp, error = null)
        }
    }

    fun returnToPhoneEntry() {
        _uiState.value = _uiState.value.copy(
            codeSent = false,
            otp = "",
            error = null
        )
    }

    fun sendOtp(activity: Activity) {
        val phone = _uiState.value.phone
        if (phone.length != Constants.PHONE_LENGTH) {
            _uiState.value = _uiState.value.copy(error = "Утасны дугаараа зөв оруулна уу")
            return
        }

        _uiState.value = _uiState.value.copy(isLoading = true, error = null)
        authDataSource.sendOtp(phone, activity) { success, _, automatic ->
            if (_uiState.value.phone != phone) return@sendOtp
            _uiState.value = if (success && !automatic) {
                _uiState.value.copy(isLoading = false, codeSent = true)
            } else if (!success) {
                _uiState.value.copy(
                    isLoading = false,
                    error = "Код илгээхэд алдаа гарлаа. Дахин оролдоно уу"
                )
            } else {
                _uiState.value
            }
            if (success && automatic) completeAutomaticVerification(phone)
            if (success && !automatic) startResendCountdown()
        }
    }

    private fun completeAutomaticVerification(phone: String) {
        viewModelScope.launch {
            try {
                val user = authDataSource.verifyAutomaticOtp(phone)
                _uiState.value = _uiState.value.copy(isLoading = false, user = user)
            } catch (_: Exception) {
                _uiState.value = _uiState.value.copy(
                    isLoading = false,
                    error = "Утасны дугаарыг автоматаар баталгаажуулж чадсангүй"
                )
            }
        }
    }

    fun verifyOtp() {
        val state = _uiState.value
        if (state.otp.length != Constants.OTP_LENGTH || state.isLoading) return
        _uiState.value = state.copy(isLoading = true, error = null)
        viewModelScope.launch {
            try {
                val user = authRepository.verifyOtp(state.phone, state.otp)
                _uiState.value = _uiState.value.copy(isLoading = false, user = user)
            } catch (e: Exception) {
                _uiState.value = _uiState.value.copy(
                    isLoading = false,
                    otp = "",
                    error = "Баталгаажуулах код буруу байна"
                )
            }
        }
    }

    fun signOut() {
        viewModelScope.launch {
            authRepository.signOut()
            resetState()
        }
    }

    fun resetState() {
        resendCountdownJob?.cancel()
        resendCountdownJob = null
        _uiState.value = AuthUiState()
        savedStateHandle.remove<String>("auth.phone")
    }

    private fun startResendCountdown() {
        resendCountdownJob?.cancel()
        _uiState.value = _uiState.value.copy(resendCountdown = Constants.OTP_RESEND_INTERVAL_SECONDS)
        resendCountdownJob = viewModelScope.launch {
            var count = Constants.OTP_RESEND_INTERVAL_SECONDS
            while (count > 0) {
                delay(1000)
                count--
                _uiState.value = _uiState.value.copy(resendCountdown = count)
            }
            resendCountdownJob = null
        }
    }
}
