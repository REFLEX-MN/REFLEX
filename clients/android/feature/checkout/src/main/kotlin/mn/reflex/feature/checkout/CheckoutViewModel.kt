package mn.reflex.feature.checkout

import android.app.Activity
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.distinctUntilChangedBy
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import mn.reflex.core.common.AnalyticsTracker
import mn.reflex.core.common.Constants
import mn.reflex.core.common.StorefrontInfo
import mn.reflex.core.data.local.UserPreferencesDataStore
import mn.reflex.core.data.session.CheckoutSessionStore
import mn.reflex.core.domain.model.BoxfoxDistrict
import mn.reflex.core.domain.model.BoxfoxHoroo
import mn.reflex.core.domain.model.CartItem
import mn.reflex.core.domain.model.CartQuoteState
import mn.reflex.core.domain.model.CartSummary
import mn.reflex.core.domain.model.CouponException
import mn.reflex.core.domain.model.cartQuoteKey
import mn.reflex.core.domain.model.claimedIds
import mn.reflex.core.domain.model.couponIdsFor
import mn.reflex.core.domain.model.DeliveryOption
import mn.reflex.core.domain.model.ProductSize
import mn.reflex.core.domain.model.QPayCheckoutItemRequest
import mn.reflex.core.domain.model.QPayInvoice
import mn.reflex.core.domain.model.StructuredDeliveryAddress
import mn.reflex.core.domain.model.User
import mn.reflex.core.domain.repository.AuthRepository
import mn.reflex.core.domain.repository.CartRepository
import mn.reflex.core.domain.repository.CouponRepository
import mn.reflex.core.domain.repository.cartQuotes
import mn.reflex.core.domain.repository.ProductRepository
import mn.reflex.core.network.firebase.FirebaseAuthDataSource
import mn.reflex.core.network.firebase.FirestoreDeliveryMetadataDataSource
import mn.reflex.core.network.qpay.CheckoutBusyException
import mn.reflex.core.network.qpay.CheckoutRecoveryRequiredException
import mn.reflex.core.network.qpay.EarlierOrderPaidException
import mn.reflex.core.network.qpay.QPayDataSource

enum class PhoneVerificationState {
    UNVERIFIED,
    CODE_SENT,
    VERIFIED
}

data class CheckoutUiState(
    val items: List<CartItem> = emptyList(),
    val summary: CartSummary = CartSummary(emptyList()),
    val deliveryOption: DeliveryOption = DeliveryOption.DELIVERY,
    val district: String = "",
    val districtId: Int? = null,
    val districts: List<BoxfoxDistrict> = emptyList(),
    val khoroo: String = "",
    val horooId: Int? = null,
    val allHoroos: List<BoxfoxHoroo> = emptyList(),
    val availableHoroos: List<BoxfoxHoroo> = emptyList(),
    val building: String = "",
    val apartment: String = "",
    val phone: String = "",
    val otp: String = "",
    val otpRequestedPhone: String? = null,
    val notes: String = "",
    val phoneVerificationState: PhoneVerificationState = PhoneVerificationState.UNVERIFIED,
    val verifiedPhone: String? = null,
    val verificationError: String? = null,
    val resendCountdown: Int = 0,
    val isOtpLoading: Boolean = false,
    val phoneVerificationWarningEvent: Int = 0,
    val isLoading: Boolean = false,
    val isMetadataLoading: Boolean = true,
    val isBuyNowCheckout: Boolean = false,
    val error: String? = null,
    val invoice: QPayInvoice? = null,
    val orderId: String? = null,
    val paymentAmount: Long? = null,
    /** Coupon quote for this exact cart; pay waits while it is pending. */
    val quoteState: CartQuoteState = CartQuoteState(),
    /** The busy error can be retried with the same checkout key. */
    val canRetryPayment: Boolean = false,
    /** Set when the earlier QPay order turned out paid; the screen opens it. */
    val earlierPaidOrderId: String? = null
) {
    /** Totals with the coupon discount once the quote settles. */
    val pricedSummary: CartSummary
        get() = summary.copy(quote = quoteState.quote)
}

@HiltViewModel
class CheckoutViewModel @Inject constructor(
    savedStateHandle: SavedStateHandle,
    private val cartRepository: CartRepository,
    private val productRepository: ProductRepository,
    private val authRepository: AuthRepository,
    private val authDataSource: FirebaseAuthDataSource,
    private val qpayDataSource: QPayDataSource,
    private val userPrefs: UserPreferencesDataStore,
    private val checkoutSessionStore: CheckoutSessionStore,
    private val analyticsTracker: AnalyticsTracker,
    private val deliveryMetadataDataSource: FirestoreDeliveryMetadataDataSource,
    private val couponRepository: CouponRepository
) : ViewModel() {

    private val _uiState = MutableStateFlow(CheckoutUiState())
    val uiState = _uiState.asStateFlow()

    private val draft = CheckoutDraftState(savedStateHandle)
    private var otpRequestGeneration = 0L
    private var verificationGeneration = 0L
    private var verificationPhone: String? = null
    private var draftOwnerInitialized = false
    private var deliveryOptionApplied = false
    private var submissionInFlight = false
    private var resendJob: Job? = null
    private var currentUserId: String = ""
    private var trustedVerifiedPhone: String? = null
    private var trustedVerifiedAtMs: Long = 0L
    private var trustedVerifiedUserId: String = ""
    private var hasTrackedCheckoutAppear = false
    private val buyNowProductId: String? = savedStateHandle.get<String>("buyNowProductId")?.takeIf { it.isNotBlank() }
    private val buyNowSize: String? = savedStateHandle.get<String>("buyNowSize")?.takeIf { it.isNotBlank() }
    private val buyNowColor: String? = savedStateHandle.get<String>("buyNowColor")?.takeIf { it.isNotBlank() }
    private val isBuyNowCheckout: Boolean = buyNowProductId != null
    /** Bumped after a coupon error so the next pay uses a fresh quote. */
    private val quoteRetry = MutableStateFlow(0)

    init {
        viewModelScope.launch {
            couponRepository.cartQuotes(
                userId = authRepository.currentUser.map { it?.id },
                items = _uiState.map { it.items },
                deliveryOption = _uiState.map { it.deliveryOption },
                retry = quoteRetry
            ).collect { (key, settled) ->
                _uiState.update { it.copy(quoteState = it.quoteState.next(key, settled)) }
            }
        }
        viewModelScope.launch {
            var firstAccount = true
            var observedUserId = ""
            authRepository.currentUser.distinctUntilChangedBy { it?.id }.collectLatest { user ->
                val accountUserId = user?.id.orEmpty()
                val accountPhone = user.checkoutPhone()
                // Only an explicit guest OTP sign-in can transfer the current draft.
                val transferGuestDraft = !firstAccount && observedUserId.isBlank() && accountUserId.isNotBlank() &&
                    accountPhone.isNotBlank() && (verificationPhone == accountPhone ||
                        (currentUserId == accountUserId && _uiState.value.verifiedPhone == accountPhone))

                val accountChanged = !transferGuestDraft && (!firstAccount || draft.hasOtherOwner(accountUserId))
                firstAccount = false
                observedUserId = accountUserId
                currentUserId = accountUserId
                draftOwnerInitialized = true
                if (transferGuestDraft) {
                    draft.save(currentUserId, _uiState.value)
                } else {
                    invalidatePhoneVerification()
                    resendJob?.cancel()
                    trustedVerifiedPhone = null
                    trustedVerifiedAtMs = 0L
                    trustedVerifiedUserId = ""
                    _uiState.value = draft.restore(
                        currentUserId,
                        CheckoutUiState(
                            phone = if (accountChanged) accountPhone else "",
                            deliveryOption = _uiState.value.deliveryOption,
                            isBuyNowCheckout = isBuyNowCheckout
                        )
                    )
                    if (accountChanged) saveDraft()
                }

                // A guest sign-in cancels the previous load, so finish initialization here too.
                val items = loadInitialCheckoutItems()
                val lastPhone = userPrefs.lastCheckoutPhone.first()
                val lastVerifiedPhone = userPrefs.lastVerifiedCheckoutPhone.first()
                val lastVerifiedPhoneAtMs = userPrefs.lastVerifiedCheckoutPhoneAtMs.first()
                val lastVerifiedPhoneUserId = userPrefs.lastVerifiedCheckoutPhoneUserId.first()
                val lastDistrict = userPrefs.lastCheckoutDistrict.first()
                val lastDistrictId = userPrefs.lastCheckoutDistrictId.first()
                val lastKhoroo = userPrefs.lastCheckoutKhoroo.first()
                val lastHorooId = userPrefs.lastCheckoutHorooId.first()
                val lastBuilding = userPrefs.lastCheckoutBuilding.first()
                val lastApartment = userPrefs.lastCheckoutApartment.first()
                currentCoroutineContext().ensureActive()
                if (!isPhoneVerified) {
                    trustedVerifiedPhone = lastVerifiedPhone.ifBlank { null }
                    trustedVerifiedAtMs = lastVerifiedPhoneAtMs
                    trustedVerifiedUserId = lastVerifiedPhoneUserId
                }

                val prefilledPhone = when {
                    accountPhone.isNotBlank() -> accountPhone
                    !accountChanged -> lastPhone
                    else -> ""
                }
                val restoredPhone = draft.hasPhone(currentUserId)
                val verifiedAtStart = !restoredPhone && isTrustedPhone(prefilledPhone)
                // OTP verification may have completed while items or preferences were loading.
                _uiState.update { current ->
                    val restored = draft.restore(
                        currentUserId,
                        current.copy(
                            phone = prefilledPhone,
                            district = if (accountChanged) "" else lastDistrict,
                            districtId = if (accountChanged) null else lastDistrictId,
                            khoroo = if (accountChanged) "" else lastKhoroo,
                            horooId = if (accountChanged) null else lastHorooId,
                            building = if (accountChanged) "" else lastBuilding,
                            apartment = if (accountChanged) "" else lastApartment
                        )
                    )
                    restored.copy(
                        items = items,
                        summary = CartSummary(items, restored.deliveryOption),
                        phoneVerificationState = if (verifiedAtStart) PhoneVerificationState.VERIFIED else current.phoneVerificationState,
                        verifiedPhone = if (verifiedAtStart) prefilledPhone else current.verifiedPhone,
                        isMetadataLoading = true,
                        error = if (isBuyNowCheckout && items.isEmpty()) {
                            "Бүтээгдэхүүний мэдээлэл олдсонгүй. Буцаж дахин оролдоно уу."
                        } else {
                            null
                        }
                    )
                }
                loadMetadata()
            }
        }
    }

    private suspend fun loadInitialCheckoutItems(): List<CartItem> {
        val productId = buyNowProductId ?: return cartRepository.cartItems.first()
        val size = buyNowSize?.let { raw ->
            ProductSize.entries.firstOrNull { it.rawValue == raw || it.name == raw }
        } ?: return emptyList()
        val product = productRepository.getProduct(productId) ?: return emptyList()
        if (product.variants.firstOrNull { it.size == size }?.isInStock != true) return emptyList()
        if (buyNowColor != null && buyNowColor !in product.colors) return emptyList()

        val productImage = product.primaryImage
        return listOf(
            CartItem(
                productId = product.id,
                productName = product.name,
                productImageUrl = productImage?.thumbnailUrl ?: productImage?.url,
                size = size,
                color = buyNowColor ?: product.colors.firstOrNull(),
                unitPrice = product.effectivePrice,
                preorder = product.preorder,
                    originalUnitPrice = product.price.takeIf { product.hasDiscount }
            )
        )
    }

    fun updateDistrict(district: BoxfoxDistrict) {
        _uiState.update { current ->
            current.copy(
                district = district.name,
                districtId = district.id,
                khoroo = "",
                horooId = null,
                availableHoroos = current.allHoroos.filter { it.duuregId == district.id },
                error = null
            )
        }
        saveDraft("district", "districtId", "khoroo", "horooId")
    }

    fun updateKhoroo(horoo: BoxfoxHoroo) {
        _uiState.update { it.copy(khoroo = horoo.name, horooId = horoo.id, error = null) }
        saveDraft("khoroo", "horooId")
    }

    fun updateBuilding(value: String) {
        _uiState.update { it.copy(building = value, error = null) }
        saveDraft("building")
    }

    fun updateApartment(value: String) {
        _uiState.update { it.copy(apartment = value, error = null) }
        saveDraft("apartment")
    }

    fun updatePhone(value: String) {
        val filtered = value.filter { it.isDigit() }.take(Constants.PHONE_LENGTH)
        if (filtered != _uiState.value.phone) invalidatePhoneVerification()

        _uiState.update { state ->
            val phoneChanged = filtered != state.phone
            if (phoneChanged && state.phoneVerificationState == PhoneVerificationState.CODE_SENT) {
                resendJob?.cancel()
            }

            if (!phoneChanged) {
                state.copy(
                    phone = filtered,
                    verificationError = null,
                    error = null
                )
            } else if (isTrustedPhone(filtered)) {
                state.copy(
                    phone = filtered,
                    otp = "",
                    otpRequestedPhone = null,
                    phoneVerificationState = PhoneVerificationState.VERIFIED,
                    verifiedPhone = filtered,
                    resendCountdown = 0,
                    verificationError = null,
                    isOtpLoading = false,
                    error = null
                )
            } else {
                state.copy(
                    phone = filtered,
                    otp = "",
                    otpRequestedPhone = null,
                    phoneVerificationState = PhoneVerificationState.UNVERIFIED,
                    verifiedPhone = null,
                    resendCountdown = 0,
                    verificationError = null,
                    isOtpLoading = false,
                    error = null
                )
            }
        }
        saveDraft("phone")
    }

    fun updateOtp(value: String) {
        val filtered = value.filter { it.isDigit() }.take(Constants.OTP_LENGTH)
        _uiState.update { it.copy(otp = filtered, verificationError = null) }
    }

    fun updateNotes(value: String) {
        _uiState.update { it.copy(notes = value, error = null) }
        saveDraft("notes")
    }

    fun retryLoadMetadata() {
        viewModelScope.launch {
            loadMetadata()
        }
    }

    val isBaseFormValid: Boolean
        get() {
            val s = _uiState.value
            val destinationValid = if (s.deliveryOption == DeliveryOption.PICKUP) {
                true
            } else {
                s.districtId != null &&
                s.horooId != null &&
                    s.building.isNotBlank() &&
                    s.apartment.hasCompleteCheckoutApartmentParts()
            }
            return destinationValid &&
                s.phone.length == Constants.PHONE_LENGTH &&
                s.items.isNotEmpty()
        }

    val isPhoneVerified: Boolean
        get() {
            val s = _uiState.value
            return s.phoneVerificationState == PhoneVerificationState.VERIFIED && s.verifiedPhone == s.phone
        }

    val canAttemptPayment: Boolean
        get() {
            val s = _uiState.value
            val locationValidated = !s.isMetadataLoading &&
                s.districts.any { it.id == s.districtId } &&
                s.availableHoroos.any { it.id == s.horooId }
            return isBaseFormValid && (s.deliveryOption == DeliveryOption.PICKUP || locationValidated)
        }

    fun setDeliveryOption(option: DeliveryOption) {
        // The route repeats its initial option after recreation; retain the saved choice.
        if (!deliveryOptionApplied && draft.hasDelivery(currentUserId)) {
            deliveryOptionApplied = true
            return
        }
        deliveryOptionApplied = true
        _uiState.update {
            it.copy(
                deliveryOption = option,
                summary = CartSummary(it.items, option),
                notes = if (option == DeliveryOption.PICKUP) "" else it.notes,
                error = null
            )
        }
        saveDraft("delivery", "notes")
    }

    private fun saveDraft(vararg fields: String) {
        if (draftOwnerInitialized) draft.save(currentUserId, _uiState.value, *fields)
    }

    fun trackCheckoutAppeared() {
        if (hasTrackedCheckoutAppear) return
        val state = _uiState.value
        if (state.items.isEmpty()) return

        hasTrackedCheckoutAppear = true
        analyticsTracker.trackEvent(
            "screen_view",
            mapOf(
                "screen_name" to if (state.isBuyNowCheckout) "BuyNow" else "Checkout",
                "screen_class" to if (state.isBuyNowCheckout) "BuyNow" else "Checkout"
            )
        )
        analyticsTracker.trackEvent(
            name = "begin_checkout",
            params = mapOf(
                "items_count" to state.items.sumOf { it.quantity }.toString(),
                "value" to state.summary.total.toString(),
                "currency" to "MNT"
            )
        )
    }

    fun trackCheckoutAbandoned() {
        val state = _uiState.value
        if (state.items.isEmpty()) return

        analyticsTracker.trackEvent(
            "checkout_abandoned",
            mapOf(
                "checkout_step" to "checkout_form",
                "value" to state.summary.total.toString(),
                "currency" to "MNT",
                "items_count" to state.items.sumOf { it.quantity }.toString()
            )
        )
    }

    fun sendOtp(activity: Activity) {
        val state = _uiState.value
        val requestedPhone = state.phone
        if (requestedPhone.length != Constants.PHONE_LENGTH) {
            _uiState.update { it.copy(verificationError = "8 оронтой дугаар оруулна уу") }
            return
        }

        if (state.phoneVerificationState == PhoneVerificationState.CODE_SENT && state.resendCountdown > 0) {
            return
        }

        if (isPhoneVerified) return

        invalidatePhoneVerification()
        val requestGeneration = otpRequestGeneration
        _uiState.update {
            it.copy(
                isOtpLoading = true,
                verificationError = null,
                otpRequestedPhone = requestedPhone
            )
        }

        authDataSource.sendOtp(requestedPhone, activity) callback@{ success, _, automatic ->
            if (requestGeneration != otpRequestGeneration) return@callback
            _uiState.update { current ->
                if (current.phone != requestedPhone) {
                    current
                } else if (success && !automatic) {
                    current.copy(
                        isOtpLoading = false,
                        phoneVerificationState = PhoneVerificationState.CODE_SENT,
                        otpRequestedPhone = requestedPhone,
                        verificationError = null
                    )
                } else if (!success) {
                    current.copy(
                        isOtpLoading = false,
                        verificationError = "Код илгээж чадсангүй"
                    )
                } else {
                    current
                }
            }
            if (success && automatic && _uiState.value.phone == requestedPhone) {
                completePhoneVerification(requestedPhone, otp = null)
            }
            if (success && !automatic) startResendCountdown(requestedPhone)
        }
    }

    fun verifyOtp() {
        val state = _uiState.value
        val phone = state.phone
        if (phone.length != Constants.PHONE_LENGTH) {
            _uiState.update { it.copy(verificationError = "Дугаараа шалгана уу") }
            return
        }
        if (state.phoneVerificationState != PhoneVerificationState.CODE_SENT || state.otpRequestedPhone != phone) {
            _uiState.update { it.copy(verificationError = "Дугаараа дахин баталгаажуулна уу") }
            return
        }
        if (state.otp.length != Constants.OTP_LENGTH) {
            _uiState.update { it.copy(verificationError = "6 оронтой код оруулна уу") }
            return
        }

        completePhoneVerification(phone, otp = state.otp)
    }

    private fun completePhoneVerification(phone: String, otp: String?) {
        // Manual retries keep automatic callbacks for this SMS request valid.
        verificationGeneration++
        val generation = verificationGeneration
        verificationPhone = phone
        _uiState.update { it.copy(isOtpLoading = true, verificationError = null) }
        viewModelScope.launch {
            try {
                if (generation != verificationGeneration) return@launch
                val verifiedUser = authDataSource.verifyCheckoutOtp(phone, otp)
                currentCoroutineContext().ensureActive()
                if (generation != verificationGeneration) return@launch
                val authenticatedUserId = authRepository.currentUser.first()?.id
                currentCoroutineContext().ensureActive()
                if (generation != verificationGeneration || authenticatedUserId != verifiedUser.id) {
                    return@launch
                }
                val verifiedAtMs = System.currentTimeMillis()
                currentUserId = verifiedUser.id
                saveDraft()
                userPrefs.saveVerifiedCheckoutPhone(phone, currentUserId, verifiedAtMs)
                currentCoroutineContext().ensureActive()
                if (generation != verificationGeneration || currentUserId != verifiedUser.id) return@launch
                trustedVerifiedPhone = phone
                trustedVerifiedAtMs = verifiedAtMs
                trustedVerifiedUserId = currentUserId
                otpRequestGeneration++
                resendJob?.cancel()

                _uiState.update {
                    it.copy(
                        otp = "",
                        otpRequestedPhone = null,
                        isOtpLoading = false,
                        phoneVerificationState = PhoneVerificationState.VERIFIED,
                        verifiedPhone = phone,
                        verificationError = null,
                        resendCountdown = 0
                    )
                }
            } catch (error: Exception) {
                if (error is CancellationException) throw error
                currentCoroutineContext().ensureActive()
                if (generation == verificationGeneration) {
                    _uiState.update {
                        it.copy(
                            isOtpLoading = false,
                            otp = "",
                            verificationError = "Код буруу байна"
                        )
                    }
                }
            } finally {
                if (generation == verificationGeneration) {
                    verificationPhone = null
                    _uiState.update { it.copy(isOtpLoading = false) }
                }
            }
        }
    }

    private fun invalidatePhoneVerification() {
        otpRequestGeneration++
        verificationGeneration++
        verificationPhone = null
    }

    fun retryQuote() {
        if (_uiState.value.quoteState.failed) quoteRetry.update { it + 1 }
    }

    fun proceedToPayment() {
        val state = _uiState.value
        if (state.isLoading || submissionInFlight || !canAttemptPayment) return
        // Never price an unfinished quote as "no coupons".
        if (state.quoteState.couponIds == null) return

        val structuredDelivery = if (state.deliveryOption == DeliveryOption.DELIVERY) {
            state.toStructuredDeliveryAddress()
        } else {
            null
        }
        if (state.deliveryOption == DeliveryOption.DELIVERY && structuredDelivery == null) {
            _uiState.update { it.copy(error = "Дүүрэг, хороо, хаягаа дахин шалгана уу") }
            return
        }

        if (!isPhoneVerified) {
            analyticsTracker.trackEvent("checkout_blocked_unverified_phone")
            _uiState.update {
                it.copy(
                    verificationError = "Дугаараа баталгаажуулна уу",
                    phoneVerificationWarningEvent = it.phoneVerificationWarningEvent + 1
                )
            }
            return
        }

        submissionInFlight = true
        _uiState.update { it.copy(isLoading = true, error = null, canRetryPayment = false) }

        viewModelScope.launch {
            var submissionKey: String? = null
            try {
                saveLastCheckoutInfo(state.phone)

                val userId = authRepository.currentUser.first()?.id
                    ?: throw IllegalStateException("Нэвтэрч орно уу")

                check(userId == currentUserId) { "Нэвтэрч орно уу" }
                // The quote must be for this exact cart, customer and claimed coupons.
                val liveKey = cartQuoteKey(
                    userId, state.items, state.deliveryOption, couponRepository.coupons.value.claimedIds, quoteRetry.value
                )
                val couponIds = _uiState.value.quoteState.cartQuote.couponIdsFor(liveKey)
                if (couponIds == null) {
                    _uiState.update { it.copy(isLoading = false) }
                    return@launch
                }
                val requestFingerprint = state.checkoutRequestFingerprint(
                    currentUserId = userId,
                    structuredDelivery = structuredDelivery,
                    couponIds = couponIds
                )
                val requestKey = checkoutSessionStore.pendingRequestKey(requestFingerprint)
                submissionKey = requestKey
                val session = qpayDataSource.createCheckoutSession(
                    items = state.items.map { item ->
                        QPayCheckoutItemRequest(
                            productId = item.productId,
                            size = item.size.rawValue,
                            quantity = item.quantity,
                            color = item.color
                        )
                    },
                    deliveryOption = state.deliveryOption.name.lowercase(),
                    deliveryAddress = structuredDelivery?.deliveryAddress ?: StorefrontInfo.ADDRESS,
                    structuredDelivery = structuredDelivery,
                    notes = if (state.deliveryOption == DeliveryOption.DELIVERY) {
                        state.notes.trim().takeIf { it.isNotBlank() }
                    } else {
                        null
                    },
                    idempotencyKey = requestKey,
                    couponIds = couponIds
                )

                if (currentUserId != userId) return@launch
                analyticsTracker.trackEvent(
                    "add_payment_info",
                    mapOf("payment_method" to "qpay")
                )
                val accepted = checkoutSessionStore.setPendingSession(
                    orderId = session.orderId,
                    invoice = session.invoice,
                    amount = session.total,
                    deliveryOption = state.deliveryOption.name.lowercase(),
                    itemCount = state.items.count(),
                    clearCartOnSuccess = !isBuyNowCheckout,
                    requestKey = requestKey
                )
                if (!accepted) {
                    _uiState.update { it.copy(isLoading = false) }
                    return@launch
                }
                _uiState.update {
                    it.copy(
                        isLoading = false,
                        invoice = session.invoice,
                        orderId = session.orderId,
                        paymentAmount = session.total
                    )
                }
            } catch (error: Exception) {
                if (error is CancellationException) throw error
                if (error is CheckoutRecoveryRequiredException) {
                    submissionKey?.let(checkoutSessionStore::clearPendingRequest)
                }
                analyticsTracker.trackEvent(
                    "checkout_error",
                    mapOf("reason_code" to "checkout_creation_error")
                )
                when (error) {
                    // The earlier QPay order was paid after all: open it, cart stays as is.
                    is EarlierOrderPaidException -> _uiState.update {
                        it.copy(isLoading = false, earlierPaidOrderId = error.orderId)
                    }
                    is CheckoutBusyException -> _uiState.update {
                        it.copy(isLoading = false, error = error.message, canRetryPayment = true)
                    }
                    is CouponException -> {
                        // Re-price first so the next Төлөх sends fresh coupons.
                        _uiState.update { it.copy(isLoading = false, error = error.message) }
                        quoteRetry.update { it + 1 }
                        viewModelScope.launch { couponRepository.refresh(force = true) }
                    }
                    else -> _uiState.update { it.copy(isLoading = false, error = error.message ?: "Алдаа гарлаа") }
                }
            } finally {
                submissionInFlight = false
            }
        }
    }

    fun consumeInvoiceNavigation() {
        _uiState.update { it.copy(invoice = null, paymentAmount = null) }
    }

    fun consumeEarlierPaidOrder() {
        _uiState.update { it.copy(earlierPaidOrderId = null) }
    }

    private suspend fun loadMetadata() {
        _uiState.update { it.copy(isMetadataLoading = true) }

        runCatching { deliveryMetadataDataSource.getBoxfoxGeoMetadata() }
            .onSuccess { metadata ->
                currentCoroutineContext().ensureActive()
                _uiState.update { current ->
                    val resolvedDistrict = when {
                        current.districtId != null -> metadata.districts.firstOrNull { it.id == current.districtId }
                        current.district.isNotBlank() -> metadata.findDistrictByName(current.district)
                        else -> null
                    }
                    val resolvedDistrictId = resolvedDistrict?.id
                    val resolvedDistrictName = resolvedDistrict?.name ?: ""
                    val availableHoroos = metadata.horoosForDistrict(resolvedDistrictId)
                    val resolvedHoroo = metadata.findHoroo(
                        districtId = resolvedDistrictId,
                        horooId = current.horooId,
                        horooName = if (current.horooId == null) current.khoroo else ""
                    )

                    current.copy(
                        district = resolvedDistrictName,
                        districtId = resolvedDistrictId,
                        districts = metadata.districts,
                        allHoroos = metadata.horoos,
                        khoroo = resolvedHoroo?.name ?: "",
                        horooId = resolvedHoroo?.id,
                        availableHoroos = availableHoroos,
                        isMetadataLoading = false,
                        error = current.error
                    )
                }
                saveDraft("district", "districtId", "khoroo", "horooId")
            }
            .onFailure { error ->
                if (error is CancellationException) throw error
                currentCoroutineContext().ensureActive()
                _uiState.update {
                    it.copy(
                        districts = emptyList(),
                        allHoroos = emptyList(),
                        availableHoroos = emptyList(),
                        isMetadataLoading = false,
                        error = error.message ?: "Хүргэлтийн байршлын мэдээлэл ачаалж чадсангүй"
                    )
                }
            }
    }

    private suspend fun saveLastCheckoutInfo(phone: String) {
        val state = _uiState.value
        if (state.deliveryOption == DeliveryOption.PICKUP) {
            return
        }
        userPrefs.saveLastCheckoutInfo(
            phone = phone,
            district = state.district,
            districtId = state.districtId,
            khoroo = state.khoroo,
            horooId = state.horooId,
            building = state.building,
            apartment = state.apartment
        )
    }

    private fun startResendCountdown(requestedPhone: String) {
        resendJob?.cancel()
        _uiState.update {
            if (it.phone == requestedPhone && it.otpRequestedPhone == requestedPhone) {
                it.copy(resendCountdown = Constants.OTP_RESEND_INTERVAL_SECONDS)
            } else {
                it.copy(resendCountdown = 0)
            }
        }
        if (_uiState.value.phone != requestedPhone || _uiState.value.otpRequestedPhone != requestedPhone) return

        resendJob = viewModelScope.launch {
            var count = Constants.OTP_RESEND_INTERVAL_SECONDS
            while (count > 0) {
                delay(1000)
                count--
                val shouldStop = _uiState.value.phone != requestedPhone ||
                    _uiState.value.otpRequestedPhone != requestedPhone ||
                    _uiState.value.phoneVerificationState != PhoneVerificationState.CODE_SENT
                if (shouldStop) return@launch
                _uiState.update { it.copy(resendCountdown = count) }
            }
        }
    }

    private fun isTrustedPhone(phone: String): Boolean {
        if (phone.length != Constants.PHONE_LENGTH) return false
        val storedPhone = trustedVerifiedPhone ?: return false
        if (storedPhone != phone) return false
        if (currentUserId.isBlank() || trustedVerifiedUserId.isBlank() || currentUserId != trustedVerifiedUserId) return false
        if (trustedVerifiedAtMs <= 0L) return false
        return (System.currentTimeMillis() - trustedVerifiedAtMs) <= Constants.PHONE_VERIFICATION_TRUST_WINDOW_MS
    }
}

private fun CheckoutUiState.toStructuredDeliveryAddress(): StructuredDeliveryAddress? {
    val resolvedDistrictId = districtId ?: return null
    val resolvedHorooId = horooId ?: return null
    if (district.isBlank() || khoroo.isBlank() || building.isBlank() || !apartment.hasCompleteCheckoutApartmentParts()) return null
    return StructuredDeliveryAddress(
        district = district,
        districtId = resolvedDistrictId,
        khoroo = khoroo,
        horooId = resolvedHorooId,
        building = building.trim(),
        apartment = apartment.trim()
    )
}

private fun String.hasCompleteCheckoutApartmentParts(): Boolean {
    return split(",")
        .map { it.trim() }
        .filter { it.isNotBlank() }
        .size >= 3
}

/**
 * Identity of a checkout request; the saved idempotency key is reused while it
 * matches. Coupons join it only when present, so a coupon-free checkout keeps
 * the fingerprint (and saved key) it had before coupons.
 */
internal fun CheckoutUiState.checkoutRequestFingerprint(
    currentUserId: String,
    structuredDelivery: StructuredDeliveryAddress?,
    couponIds: List<String> = emptyList()
): String {
    val itemFingerprint = items.joinToString(separator = "|") { item ->
        "${item.productId}:${item.size.rawValue}:${item.quantity}:${item.color?.length ?: -1}:${item.color.orEmpty()}"
    }
    val deliveryFingerprint = if (deliveryOption == DeliveryOption.DELIVERY && structuredDelivery != null) {
        listOf(
            deliveryOption.name.lowercase(),
            structuredDelivery.districtId.toString(),
            structuredDelivery.horooId.toString(),
            structuredDelivery.building.trim(),
            structuredDelivery.apartment.trim()
        ).joinToString(separator = "|")
    } else {
        deliveryOption.name.lowercase()
    }
    val normalizedNotes = if (deliveryOption == DeliveryOption.DELIVERY) notes.trim() else ""
    return (listOf(
        currentUserId,
        itemFingerprint,
        deliveryFingerprint,
        normalizedNotes
    ) + listOfNotNull(couponIds.takeIf { it.isNotEmpty() }?.joinToString(",", prefix = "coupons:"))).joinToString(separator = "||")
}

private fun User?.checkoutPhone(): String = this?.phone
    ?.filter { it.isDigit() }
    ?.takeLast(Constants.PHONE_LENGTH)
    .orEmpty()

/** Saves form values only. Payment recovery and phone verification keep their existing owners. */
internal class CheckoutDraftState(private val state: SavedStateHandle) {
    private val fields = listOf(
        "delivery", "district", "districtId", "khoroo", "horooId", "building", "apartment", "phone", "notes"
    )

    fun hasPhone(userId: String): Boolean =
        state.get<String>("checkout.draft.owner") == userId && state.contains("checkout.draft.phone")

    fun hasDelivery(userId: String): Boolean =
        state.get<String>("checkout.draft.owner") == userId && state.contains("checkout.draft.delivery")

    fun hasOtherOwner(userId: String): Boolean =
        state.get<String>("checkout.draft.owner")?.let { it != userId } == true

    fun restore(userId: String, fallback: CheckoutUiState): CheckoutUiState {
        val owner = state.get<String>("checkout.draft.owner")
        if (owner != userId) {
            fields.forEach { state.remove<Any?>("checkout.draft.$it") }
            state.remove<String>("checkout.draft.owner")
            return fallback
        }
        val delivery = DeliveryOption.entries.firstOrNull {
            it.name == state.get<String>("checkout.draft.delivery")
        } ?: fallback.deliveryOption
        return fallback.copy(
            deliveryOption = delivery,
            district = state["checkout.draft.district"] ?: fallback.district,
            districtId = if (state.contains("checkout.draft.districtId")) state["checkout.draft.districtId"] else fallback.districtId,
            khoroo = state["checkout.draft.khoroo"] ?: fallback.khoroo,
            horooId = if (state.contains("checkout.draft.horooId")) state["checkout.draft.horooId"] else fallback.horooId,
            building = state["checkout.draft.building"] ?: fallback.building,
            apartment = state["checkout.draft.apartment"] ?: fallback.apartment,
            phone = state["checkout.draft.phone"] ?: fallback.phone,
            notes = state["checkout.draft.notes"] ?: fallback.notes
        )
    }

    fun save(userId: String, draft: CheckoutUiState, vararg changedFields: String) {
        state["checkout.draft.owner"] = userId
        if (changedFields.isEmpty() || "delivery" in changedFields) state["checkout.draft.delivery"] = draft.deliveryOption.name
        if (changedFields.isEmpty() || "district" in changedFields) state["checkout.draft.district"] = draft.district
        if (changedFields.isEmpty() || "districtId" in changedFields) state["checkout.draft.districtId"] = draft.districtId
        if (changedFields.isEmpty() || "khoroo" in changedFields) state["checkout.draft.khoroo"] = draft.khoroo
        if (changedFields.isEmpty() || "horooId" in changedFields) state["checkout.draft.horooId"] = draft.horooId
        if (changedFields.isEmpty() || "building" in changedFields) state["checkout.draft.building"] = draft.building
        if (changedFields.isEmpty() || "apartment" in changedFields) state["checkout.draft.apartment"] = draft.apartment
        if (changedFields.isEmpty() || "phone" in changedFields) state["checkout.draft.phone"] = draft.phone
        if (changedFields.isEmpty() || "notes" in changedFields) state["checkout.draft.notes"] = draft.notes
    }
}
