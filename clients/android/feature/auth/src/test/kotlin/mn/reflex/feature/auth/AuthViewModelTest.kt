package mn.reflex.feature.auth

import androidx.lifecycle.SavedStateHandle
import io.mockk.every
import io.mockk.mockk
import io.mockk.verify
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import mn.reflex.core.common.SnackbarManager
import mn.reflex.core.domain.model.User
import mn.reflex.core.domain.repository.AuthRepository
import mn.reflex.core.network.firebase.FirebaseAuthDataSource
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class AuthViewModelTest {
    private val dispatcher = StandardTestDispatcher()
    private val users = MutableStateFlow<User?>(null)
    private val repository = mockk<AuthRepository> {
        every { currentUser } returns users
        every { isAuthenticated } returns flowOf(false)
    }
    private val dataSource = mockk<FirebaseAuthDataSource>(relaxed = true)

    @Before
    fun setUp() = Dispatchers.setMain(dispatcher)

    @After
    fun tearDown() = Dispatchers.resetMain()

    private fun viewModel(handle: SavedStateHandle) = AuthViewModel(
        repository, dataSource, mockk<SnackbarManager>(relaxed = true), handle
    )

    @Test
    fun `restoration keeps phone but drops OTP and never sends a code`() = runTest(dispatcher) {
        val handle = SavedStateHandle()
        val original = viewModel(handle)
        advanceUntilIdle()
        original.updatePhone("99112233")
        original.updateOtp("123456")
        val restored = viewModel(SavedStateHandle(handle.keys().associateWith { handle.get<Any?>(it) }))
        advanceUntilIdle()

        assertEquals("99112233", restored.uiState.value.phone)
        assertEquals("", restored.uiState.value.otp)
        assertFalse(restored.uiState.value.codeSent)
        assertFalse(restored.uiState.value.isLoading)
        assertEquals(0, restored.uiState.value.resendCountdown)
        assertNull(restored.uiState.value.user)
        verify(exactly = 0) { dataSource.sendOtp(any(), any(), any()) }
    }

    @Test
    fun `account change clears saved phone and verification draft`() = runTest(dispatcher) {
        users.value = User(id = "account-a", phone = "99112233")
        val handle = SavedStateHandle()
        val viewModel = viewModel(handle)
        advanceUntilIdle()
        viewModel.updatePhone("99112233")
        viewModel.updateOtp("123456")
        users.value = User(id = "account-b", phone = "99887766")
        advanceUntilIdle()

        assertEquals("", viewModel.uiState.value.phone)
        assertEquals("", viewModel.uiState.value.otp)
        assertNull(handle.get<String>("auth.phone"))
    }

    @Test
    fun `another account cannot restore the previous account phone`() = runTest(dispatcher) {
        users.value = User(id = "account-b", phone = "99887766")
        val restored = viewModel(SavedStateHandle(mapOf(
            "auth.owner" to "account-a", "auth.phone" to "99112233"
        )))
        advanceUntilIdle()

        assertEquals("", restored.uiState.value.phone)
    }
}
