package mn.reflex.core.domain.repository

import kotlinx.coroutines.flow.Flow
import mn.reflex.core.domain.model.User

interface AuthRepository {
    val currentUser: Flow<User?>
    val isAuthenticated: Flow<Boolean>
    suspend fun sendOtp(phone: String)
    suspend fun verifyOtp(phone: String, code: String): User
    suspend fun signOut()
    suspend fun deleteAccount()
    suspend fun checkSession(): User?
}
