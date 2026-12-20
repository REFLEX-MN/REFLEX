package mn.reflex.core.domain.repository

import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.transformLatest
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import mn.reflex.core.domain.model.CartItem
import mn.reflex.core.domain.model.CartQuote
import mn.reflex.core.domain.model.Coupon
import mn.reflex.core.domain.model.CouponException
import mn.reflex.core.domain.model.CouponSignInRequiredException
import mn.reflex.core.domain.model.DeliveryOption
import mn.reflex.core.domain.model.OrderQuote
import mn.reflex.core.domain.model.cartQuoteKey
import mn.reflex.core.domain.model.claimedIds

/**
 * Coupon cards, claims and cart quotes for the signed-in customer. Every call
 * degrades quietly: a backend without the coupon routes leaves [coupons] empty
 * and quotes null, so the coupon UI stays hidden.
 */
interface CouponRepository {
    /** Live coupons for the current viewer. Never holds another customer's list. */
    val coupons: StateFlow<List<Coupon>>

    /** Loads `GET /v1/coupons`. Skips the call while the list is fresh for this viewer. */
    suspend fun refresh(force: Boolean = false)

    /**
     * `POST /v1/coupons/:id/claim`. Throws [mn.reflex.core.domain.model.CouponSignInRequiredException]
     * when signed out, [mn.reflex.core.domain.model.CouponException] for coupon codes, and
     * [kotlinx.coroutines.CancellationException] when the customer changed during the call.
     */
    suspend fun claim(coupon: Coupon): Coupon

    /** `POST /v1/orders/quote`. null when signed out, the route is missing, or the call fails. */
    suspend fun quote(items: List<CartItem>, deliveryOption: DeliveryOption): OrderQuote?
}

/**
 * Quote progress for a changing cart. Each new cart (see [cartQuoteKey]) first
 * emits its key with a null quote (pending), then its settled [CartQuote]; a
 * newer cart cancels the older request. A signed-out viewer or an empty cart
 * settles at once with no quote. Fold the emissions with
 * [mn.reflex.core.domain.model.CartQuoteState.next].
 */
@OptIn(ExperimentalCoroutinesApi::class)
fun CouponRepository.cartQuotes(
    userId: Flow<String?>,
    items: Flow<List<CartItem>>,
    deliveryOption: Flow<DeliveryOption>,
    retry: Flow<Int>
): Flow<Pair<String, CartQuote?>> = combine(
    userId.distinctUntilChanged(),
    items.distinctUntilChanged(),
    deliveryOption.distinctUntilChanged(),
    coupons.map { it.claimedIds }.distinctUntilChanged(),
    retry.distinctUntilChanged()
) { user, lines, delivery, claimed, attempt ->
    QuoteInput(user?.takeIf { it.isNotBlank() }, lines, delivery, cartQuoteKey(user, lines, delivery, claimed, attempt))
}.transformLatest { input ->
    emit(input.key to null)
    if (input.userId == null || input.items.isEmpty()) {
        emit(input.key to CartQuote(input.key, null))
        return@transformLatest
    }
    // A fresh list may add claimed coupons; that changes the key and re-quotes.
    refresh()
    emit(input.key to CartQuote(input.key, quote(input.items, input.deliveryOption)))
}

private data class QuoteInput(
    val userId: String?,
    val items: List<CartItem>,
    val deliveryOption: DeliveryOption,
    val key: String
)

/** What a tap on "Авах" led to. */
sealed interface ClaimOutcome {
    data object Claimed : ClaimOutcome
    /** Signed out: open sign-in. */
    data object SignInRequired : ClaimOutcome
    /** The customer changed during the claim; its result was dropped. Show nothing. */
    data object Dropped : ClaimOutcome
    data class Failed(val message: String) : ClaimOutcome
}

/** Claims [coupon] and turns every result into a [ClaimOutcome] the screen can show. */
suspend fun CouponRepository.claimOutcome(coupon: Coupon): ClaimOutcome {
    if (!coupon.canClaim) return ClaimOutcome.Dropped
    return try {
        claim(coupon)
        ClaimOutcome.Claimed
    } catch (_: CouponSignInRequiredException) {
        ClaimOutcome.SignInRequired
    } catch (error: CancellationException) {
        // A cancelled caller still cancels; a claim dropped after an account switch shows nothing.
        currentCoroutineContext().ensureActive()
        ClaimOutcome.Dropped
    } catch (error: CouponException) {
        ClaimOutcome.Failed(error.code.message)
    } catch (_: Exception) {
        ClaimOutcome.Failed("Купон авч чадсангүй. Дахин оролдоно уу.")
    }
}
