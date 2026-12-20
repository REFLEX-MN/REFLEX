package mn.reflex.core.data.repository

import dagger.Lazy
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.withContext
import mn.reflex.core.common.IoDispatcher
import mn.reflex.core.data.backend.AccountApiClient
import mn.reflex.core.data.local.UserPreferencesDataStore
import mn.reflex.core.data.session.CheckoutSessionStore
import mn.reflex.core.domain.model.User
import mn.reflex.core.domain.repository.AuthRepository
import mn.reflex.core.domain.repository.CustomerSessionCleaner
import mn.reflex.core.network.firebase.FirebaseAuthDataSource
import javax.inject.Inject
import javax.inject.Singleton

@Singleton
class AuthRepositoryImpl @Inject constructor(
    private val authDataSource: FirebaseAuthDataSource,
    private val accountApiClient: AccountApiClient,
    private val userPreferencesDataStore: UserPreferencesDataStore,
    private val checkoutSessionStore: Lazy<CheckoutSessionStore>,
    private val customerSessionCleaner: CustomerSessionCleaner,
    @IoDispatcher private val ioDispatcher: CoroutineDispatcher
) : AuthRepository {

    override val currentUser: Flow<User?> = authDataSource.authStateFlow

    override val isAuthenticated: Flow<Boolean> = authDataSource.authStateFlow.map { it != null }

    override suspend fun sendOtp(phone: String) {
        // OTP sending requires Activity context, handled via ViewModel
        throw UnsupportedOperationException("Use FirebaseAuthDataSource.sendOtp directly with Activity")
    }

    override suspend fun verifyOtp(phone: String, code: String): User =
        authDataSource.verifyOtp(phone, code)

    override suspend fun signOut() {
        customerSessionCleaner.onCustomerSignedOut()
        authDataSource.signOut()
        clearCheckoutState()
    }

    override suspend fun deleteAccount() {
        accountApiClient.deleteAccount()
        customerSessionCleaner.onCustomerAccountDeleted()
        authDataSource.signOut()
        clearCheckoutState()
    }

    override suspend fun checkSession(): User? = authDataSource.getCurrentUser()

    private suspend fun clearCheckoutState() = withContext(ioDispatcher + NonCancellable) {
        userPreferencesDataStore.clearCheckoutIdentity()
        checkoutSessionStore.get().clear()
    }
}
