package mn.reflex.navigation

import kotlinx.serialization.Serializable

/**
 * Type-safe navigation routes for the REFLEX app.
 * Using Kotlin Serialization for type-safe navigation in Navigation Compose 2.8+
 */

// Main tab routes
@Serializable
object HomeRoute

@Serializable
object ShopRoute

@Serializable
object CartRoute

@Serializable
object FavoritesRoute

@Serializable
object ProfileRoute

// Detail routes
@Serializable
data class ProductDetailRoute(val productId: String)

@Serializable
data class CategoryRoute(
    val categoryId: String,
    val title: String
)

/** A home section as its own screen (reflex://collection/<sectionId>). */
@Serializable
data class CollectionRoute(val sectionId: String)

// Search
@Serializable
object SearchRoute

// Checkout flow
@Serializable
data class CheckoutRoute(
    val orderId: String? = null,
    val deliveryOption: String = "DELIVERY",
    val buyNowProductId: String? = null,
    val buyNowSize: String? = null,
    val buyNowColor: String? = null
)

@Serializable
data class QPayPaymentRoute(
    val orderId: String,
    val amount: Long,
    val returnProductId: String? = null
)

@Serializable
data class OrderConfirmationRoute(
    val orderId: String,
    val amount: Long = 0L,
    val deliveryOption: String = "delivery",
    val returnProductId: String? = null
)

// Orders
@Serializable
object OrderHistoryRoute

@Serializable
data class OrderDetailRoute(val orderId: String)

@Serializable
object OrderLookupRoute

// Auth
@Serializable
object AuthRoute

@Serializable
data class OtpVerificationRoute(val phoneNumber: String)

// Profile sub-screens
@Serializable
object SettingsRoute

@Serializable
object EditProfileRoute

@Serializable
object AddressesRoute

@Serializable
object NotificationSettingsRoute

@Serializable
object HelpRoute

@Serializable
object ContactRoute

@Serializable
object TermsRoute

@Serializable
object PrivacyPolicyRoute
