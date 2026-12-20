package mn.reflex.session

import android.content.Context
import dagger.hilt.android.qualifiers.ApplicationContext
import javax.inject.Inject
import mn.reflex.OrderUpdateBadgeStore
import mn.reflex.core.data.notifications.NotificationRegistrationService
import mn.reflex.core.domain.repository.CartRepository
import mn.reflex.core.domain.repository.CustomerSessionCleaner
import mn.reflex.core.domain.repository.FavoritesRepository

class AppCustomerSessionCleaner @Inject constructor(
    @ApplicationContext private val context: Context,
    private val notificationRegistrationService: NotificationRegistrationService,
    private val cartRepository: CartRepository,
    private val favoritesRepository: FavoritesRepository
) : CustomerSessionCleaner {
    override suspend fun onCustomerSignedOut() {
        OrderUpdateBadgeStore.clear(context)
        runCatching {
            notificationRegistrationService.deactivateCurrentInstallation()
        }
        runCatching { favoritesRepository.clearFavorites() }
        runCatching { cartRepository.clearCart() }
    }

    override suspend fun onCustomerAccountDeleted() {
        onCustomerSignedOut()
        notificationRegistrationService.clearLocalRegistrationState()
    }
}
