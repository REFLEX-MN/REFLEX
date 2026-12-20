package mn.reflex.core.data.repository

import dagger.Lazy
import io.mockk.Runs
import io.mockk.coEvery
import io.mockk.coVerify
import io.mockk.coVerifyOrder
import io.mockk.every
import io.mockk.just
import io.mockk.mockk
import io.mockk.verify
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runTest
import mn.reflex.core.data.backend.AccountApiClient
import mn.reflex.core.data.local.UserPreferencesDataStore
import mn.reflex.core.data.session.CheckoutSessionStore
import mn.reflex.core.domain.repository.CustomerSessionCleaner
import mn.reflex.core.network.firebase.FirebaseAuthDataSource
import org.junit.Assert.assertSame
import org.junit.Assert.assertNull
import org.junit.Assert.fail
import org.junit.Test

class AuthRepositoryImplTest {

    @Test
    fun `checking the startup session does not open encrypted checkout storage`() = runTest {
        val dependencies = authRepositoryDependencies()
        coEvery { dependencies.authDataSource.getCurrentUser() } returns null

        assertNull(dependencies.repository.checkSession())

        verify(exactly = 0) { dependencies.checkoutSessionProvider.get() }
    }

    @Test
    fun `sign out finishes all checkout cleanup after navigation cancels the caller`() = runTest {
        val dependencies = authRepositoryDependencies()
        coEvery { dependencies.customerSessionCleaner.onCustomerSignedOut() } returns Unit
        coEvery { dependencies.userPreferencesDataStore.clearCheckoutIdentity() } returns Unit
        every { dependencies.checkoutSessionStore.clear() } just Runs
        val signOut = launch(start = CoroutineStart.LAZY) { dependencies.repository.signOut() }
        coEvery { dependencies.authDataSource.signOut() } coAnswers { signOut.cancel() }

        signOut.start()
        signOut.join()

        coVerify(exactly = 1) { dependencies.userPreferencesDataStore.clearCheckoutIdentity() }
        verify(exactly = 1) { dependencies.checkoutSessionStore.clear() }
    }

    @Test
    fun `sign out clears saved checkout identity`() = runTest {
        val dependencies = authRepositoryDependencies()
        coEvery { dependencies.customerSessionCleaner.onCustomerSignedOut() } returns Unit
        coEvery { dependencies.authDataSource.signOut() } returns Unit
        coEvery { dependencies.userPreferencesDataStore.clearCheckoutIdentity() } returns Unit
        every { dependencies.checkoutSessionStore.clear() } just Runs

        dependencies.repository.signOut()

        coVerifyOrder {
            dependencies.customerSessionCleaner.onCustomerSignedOut()
            dependencies.authDataSource.signOut()
            dependencies.userPreferencesDataStore.clearCheckoutIdentity()
        }
        verify(exactly = 1) { dependencies.checkoutSessionStore.clear() }
        coVerify(exactly = 0) { dependencies.customerSessionCleaner.onCustomerAccountDeleted() }
        coVerify(exactly = 0) { dependencies.accountApiClient.deleteAccount() }
    }

    @Test
    fun `delete account clears local account data only after backend succeeds`() = runTest {
        val dependencies = authRepositoryDependencies()
        coEvery { dependencies.accountApiClient.deleteAccount() } returns Unit
        coEvery { dependencies.customerSessionCleaner.onCustomerAccountDeleted() } returns Unit
        coEvery { dependencies.authDataSource.signOut() } returns Unit
        coEvery { dependencies.userPreferencesDataStore.clearCheckoutIdentity() } returns Unit
        every { dependencies.checkoutSessionStore.clear() } just Runs

        dependencies.repository.deleteAccount()

        coVerifyOrder {
            dependencies.accountApiClient.deleteAccount()
            dependencies.customerSessionCleaner.onCustomerAccountDeleted()
            dependencies.authDataSource.signOut()
            dependencies.userPreferencesDataStore.clearCheckoutIdentity()
        }
        verify(exactly = 1) { dependencies.checkoutSessionStore.clear() }
        coVerify(exactly = 0) { dependencies.customerSessionCleaner.onCustomerSignedOut() }
    }

    @Test
    fun `delete account keeps local data when backend delete fails`() = runTest {
        val dependencies = authRepositoryDependencies()
        val error = IllegalStateException("delete failed")
        coEvery { dependencies.accountApiClient.deleteAccount() } throws error

        try {
            dependencies.repository.deleteAccount()
            fail("Expected deleteAccount to throw")
        } catch (caught: IllegalStateException) {
            assertSame(error, caught)
        }

        coVerify(exactly = 1) { dependencies.accountApiClient.deleteAccount() }
        coVerify(exactly = 0) { dependencies.customerSessionCleaner.onCustomerAccountDeleted() }
        coVerify(exactly = 0) { dependencies.authDataSource.signOut() }
        coVerify(exactly = 0) { dependencies.userPreferencesDataStore.clearCheckoutIdentity() }
        verify(exactly = 0) { dependencies.checkoutSessionStore.clear() }
    }

    private fun TestScope.authRepositoryDependencies(): AuthRepositoryDependencies {
        val authDataSource = mockk<FirebaseAuthDataSource>()
        val accountApiClient = mockk<AccountApiClient>()
        val userPreferencesDataStore = mockk<UserPreferencesDataStore>()
        val checkoutSessionStore = mockk<CheckoutSessionStore>()
        val checkoutSessionProvider = mockk<Lazy<CheckoutSessionStore>>()
        val customerSessionCleaner = mockk<CustomerSessionCleaner>()

        every { authDataSource.authStateFlow } returns flowOf(null)
        every { checkoutSessionProvider.get() } returns checkoutSessionStore

        val repository = AuthRepositoryImpl(
            authDataSource = authDataSource,
            accountApiClient = accountApiClient,
            userPreferencesDataStore = userPreferencesDataStore,
            checkoutSessionStore = checkoutSessionProvider,
            customerSessionCleaner = customerSessionCleaner,
            ioDispatcher = StandardTestDispatcher(testScheduler)
        )

        return AuthRepositoryDependencies(
            repository = repository,
            authDataSource = authDataSource,
            accountApiClient = accountApiClient,
            userPreferencesDataStore = userPreferencesDataStore,
            checkoutSessionStore = checkoutSessionStore,
            checkoutSessionProvider = checkoutSessionProvider,
            customerSessionCleaner = customerSessionCleaner
        )
    }

    private data class AuthRepositoryDependencies(
        val repository: AuthRepositoryImpl,
        val authDataSource: FirebaseAuthDataSource,
        val accountApiClient: AccountApiClient,
        val userPreferencesDataStore: UserPreferencesDataStore,
        val checkoutSessionStore: CheckoutSessionStore,
        val checkoutSessionProvider: Lazy<CheckoutSessionStore>,
        val customerSessionCleaner: CustomerSessionCleaner
    )
}
