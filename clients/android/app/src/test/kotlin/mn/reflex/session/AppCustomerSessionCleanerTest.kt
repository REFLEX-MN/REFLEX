package mn.reflex.session

import android.content.Context
import io.mockk.Runs
import io.mockk.coEvery
import io.mockk.coVerify
import io.mockk.every
import io.mockk.just
import io.mockk.mockk
import io.mockk.mockkObject
import io.mockk.unmockkObject
import io.mockk.verify
import kotlinx.coroutines.test.runTest
import mn.reflex.OrderUpdateBadgeStore
import mn.reflex.core.data.notifications.NotificationRegistrationService
import mn.reflex.core.domain.repository.CartRepository
import mn.reflex.core.domain.repository.FavoritesRepository
import org.junit.Test

class AppCustomerSessionCleanerTest {

    @Test
    fun `account delete clears customer local data`() = runTest {
        val dependencies = cleanerDependencies()
        mockkObject(OrderUpdateBadgeStore)
        try {
            dependencies.stubNotificationCleanup()
            coEvery { dependencies.favoritesRepository.clearFavorites() } returns Unit
            coEvery { dependencies.cartRepository.clearCart() } returns Unit

            dependencies.cleaner.onCustomerAccountDeleted()

            verify(exactly = 1) { OrderUpdateBadgeStore.clear(dependencies.context) }
            coVerify(exactly = 1) { dependencies.notificationRegistrationService.deactivateCurrentInstallation() }
            verify(exactly = 1) { dependencies.notificationRegistrationService.clearLocalRegistrationState() }
            coVerify(exactly = 1) { dependencies.favoritesRepository.clearFavorites() }
            coVerify(exactly = 1) { dependencies.cartRepository.clearCart() }
        } finally {
            unmockkObject(OrderUpdateBadgeStore)
        }
    }

    @Test
    fun `sign out clears account scoped data after deactivating notifications`() = runTest {
        val dependencies = cleanerDependencies()
        mockkObject(OrderUpdateBadgeStore)
        try {
            dependencies.stubNotificationCleanup()

            dependencies.cleaner.onCustomerSignedOut()

            verify(exactly = 1) { OrderUpdateBadgeStore.clear(dependencies.context) }
            verify(exactly = 0) { dependencies.notificationRegistrationService.clearLocalRegistrationState() }
            coVerify(exactly = 1) { dependencies.favoritesRepository.clearFavorites() }
            coVerify(exactly = 1) { dependencies.cartRepository.clearCart() }
        } finally {
            unmockkObject(OrderUpdateBadgeStore)
        }
    }

    private fun CleanerDependencies.stubNotificationCleanup() {
        every { OrderUpdateBadgeStore.clear(context) } just Runs
        coEvery { notificationRegistrationService.deactivateCurrentInstallation() } returns Unit
        every { notificationRegistrationService.clearLocalRegistrationState() } just Runs
    }

    private fun cleanerDependencies(): CleanerDependencies {
        val context = mockk<Context>()
        val notificationRegistrationService = mockk<NotificationRegistrationService>()
        val cartRepository = mockk<CartRepository>()
        val favoritesRepository = mockk<FavoritesRepository>()
        return CleanerDependencies(
            context = context,
            notificationRegistrationService = notificationRegistrationService,
            cartRepository = cartRepository,
            favoritesRepository = favoritesRepository,
            cleaner = AppCustomerSessionCleaner(
                context = context,
                notificationRegistrationService = notificationRegistrationService,
                cartRepository = cartRepository,
                favoritesRepository = favoritesRepository
            )
        )
    }

    private data class CleanerDependencies(
        val context: Context,
        val notificationRegistrationService: NotificationRegistrationService,
        val cartRepository: CartRepository,
        val favoritesRepository: FavoritesRepository,
        val cleaner: AppCustomerSessionCleaner
    )
}
