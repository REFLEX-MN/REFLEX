package mn.reflex.core.data.repository

import com.google.firebase.auth.FirebaseAuth
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import mn.reflex.core.data.backend.CouponApi
import mn.reflex.core.data.backend.CouponApiClient
import mn.reflex.core.domain.model.CartItem
import mn.reflex.core.domain.model.Coupon
import mn.reflex.core.domain.model.CouponSignInRequiredException
import mn.reflex.core.domain.model.DeliveryOption
import mn.reflex.core.domain.model.OrderQuote
import mn.reflex.core.domain.model.QPayCheckoutItemRequest
import mn.reflex.core.domain.repository.CouponRepository

/**
 * Coupon list for one customer at a time. Each result is tagged with the uid
 * that asked for it; a result that lands after an account switch is dropped,
 * and a refresh for a new uid clears the old list before it loads.
 */
@Singleton
class CouponRepositoryImpl internal constructor(
    private val api: CouponApi,
    private val currentUserId: () -> String?,
    private val clock: () -> Long
) : CouponRepository {

    @Inject
    constructor(api: CouponApiClient, auth: FirebaseAuth) :
        this(api, { auth.currentUser?.uid }, System::currentTimeMillis)

    private val _coupons = MutableStateFlow<List<Coupon>>(emptyList())
    override val coupons: StateFlow<List<Coupon>> = _coupons.asStateFlow()

    private val mutex = Mutex()
    /** Whose list [_coupons] holds; null = signed out. */
    private var ownerId: String? = null
    private var loadedAtMillis: Long? = null

    override suspend fun refresh(force: Boolean) = mutex.withLock {
        val userId = signedInUserId()
        if (userId != ownerId) {
            ownerId = userId
            loadedAtMillis = null
            _coupons.value = emptyList()
        }
        val loadedAt = loadedAtMillis
        if (!force && loadedAt != null && clock() - loadedAt < FRESH_MILLIS) return@withLock
        val list = try {
            api.fetchCoupons(signedIn = userId != null)
        } catch (error: CancellationException) {
            throw error
        } catch (_: Exception) {
            return@withLock
        }
        // A sign-in change during the call makes this list someone else's.
        if (signedInUserId() != userId) return@withLock
        _coupons.value = list
        loadedAtMillis = clock()
    }

    override suspend fun claim(coupon: Coupon): Coupon {
        val userId = signedInUserId() ?: throw CouponSignInRequiredException()
        refresh() // Makes this customer the list owner before the claim lands.
        val claimed = api.claim(coupon.id)
        mutex.withLock {
            // The customer changed during the claim: the result is not theirs.
            if (signedInUserId() != userId || ownerId != userId) throw CancellationException("Customer changed")
            val current = _coupons.value
            _coupons.value = if (current.any { it.id == claimed.id }) {
                current.map { if (it.id == claimed.id) claimed else it }
            } else {
                current + claimed
            }
        }
        return claimed
    }

    override suspend fun quote(items: List<CartItem>, deliveryOption: DeliveryOption): OrderQuote? {
        if (signedInUserId() == null || items.isEmpty()) return null
        return try {
            api.quote(items.map(CartItem::toCheckoutItem), deliveryOption.name.lowercase())
        } catch (error: CancellationException) {
            throw error
        } catch (_: Exception) {
            // A failed or missing quote counts as no coupons, at full price.
            null
        }
    }

    private fun signedInUserId(): String? = currentUserId()?.takeIf { it.isNotBlank() }

    private companion object {
        const val FRESH_MILLIS = 60_000L
    }
}

/** Cart line as a checkout or quote request item. */
fun CartItem.toCheckoutItem() = QPayCheckoutItemRequest(
    productId = productId,
    size = size.rawValue,
    quantity = quantity,
    color = color
)
