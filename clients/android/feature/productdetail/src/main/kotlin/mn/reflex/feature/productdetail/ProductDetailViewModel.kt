package mn.reflex.feature.productdetail

import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import mn.reflex.core.common.AnalyticsTracker
import mn.reflex.core.data.local.UserPreferencesDataStore
import mn.reflex.core.domain.model.CartItem
import mn.reflex.core.domain.model.Coupon
import mn.reflex.core.domain.model.bestOffer
import mn.reflex.core.domain.model.DeliveryOption
import mn.reflex.core.domain.model.Product
import mn.reflex.core.domain.model.ProductReview
import mn.reflex.core.domain.model.ProductSize
import mn.reflex.core.domain.model.ReviewStats
import mn.reflex.core.domain.model.StockAlertStatus
import mn.reflex.core.domain.model.User
import mn.reflex.core.domain.repository.AuthRepository
import mn.reflex.core.domain.repository.CartRepository
import mn.reflex.core.domain.repository.ClaimOutcome
import mn.reflex.core.domain.repository.CouponRepository
import mn.reflex.core.domain.repository.claimOutcome
import mn.reflex.core.domain.repository.FavoritesRepository
import mn.reflex.core.domain.repository.ProductRepository
import mn.reflex.core.domain.repository.RecentlyViewedRepository
import mn.reflex.core.domain.repository.ReviewRepository
import mn.reflex.core.domain.repository.StockAlertRepository
import javax.inject.Inject

/** What a tap on the product coupon line led to. */
sealed interface CouponEvent {
    data object SignIn : CouponEvent
    data class Message(val text: String) : CouponEvent
}

data class ProductDetailUiState(
    val product: Product? = null,
    val selectedSize: ProductSize? = null,
    val selectedColor: String? = null,
    val isFavorite: Boolean = false,
    val isLoading: Boolean = true,
    val productErrorMessage: String? = null,
    val addedToCart: Boolean = false,
    val recommendations: List<Product> = emptyList(),
    val reviews: List<ProductReview> = emptyList(),
    val reviewStats: ReviewStats = ReviewStats.Empty,
    val isReviewLoading: Boolean = false,
    val hasReviewed: Boolean = false,
    val isVerifiedPurchase: Boolean = false,
    val isAuthenticated: Boolean = false,
    val isSubmittingReview: Boolean = false,
    val reviewSubmitMessage: String? = null,
    val reviewSubmitSucceeded: Boolean? = null,
    val stockAlertSizes: Set<ProductSize> = emptySet()
)

@HiltViewModel
class ProductDetailViewModel @Inject constructor(
    private val savedStateHandle: SavedStateHandle,
    private val productRepository: ProductRepository,
    private val cartRepository: CartRepository,
    private val favoritesRepository: FavoritesRepository,
    private val recentlyViewedRepository: RecentlyViewedRepository,
    private val authRepository: AuthRepository,
    private val reviewRepository: ReviewRepository,
    private val stockAlertRepository: StockAlertRepository,
    private val analyticsTracker: AnalyticsTracker,
    userPreferences: UserPreferencesDataStore,
    private val couponRepository: CouponRepository
) : ViewModel() {

    val checkoutDeliveryOption = userPreferences.checkoutDeliveryOption.stateIn(
        viewModelScope, SharingStarted.WhileSubscribed(5000), DeliveryOption.DELIVERY
    )

    private val productId: String = savedStateHandle.get<String>("productId") ?: ""

    private val _product = MutableStateFlow<Product?>(null)
    private val _selectedSize = MutableStateFlow(ProductSize.fromRaw(savedStateHandle["product.size"]))
    private val _selectedColor = savedStateHandle.getStateFlow<String?>("product.color", null)
    private val _addedToCart = MutableStateFlow(false)
    private val _reviews = MutableStateFlow<List<ProductReview>>(emptyList())
    private val _reviewStats = MutableStateFlow(ReviewStats.Empty)
    private val _isReviewLoading = MutableStateFlow(false)
    private val _hasReviewed = MutableStateFlow(false)
    private val _isVerifiedPurchase = MutableStateFlow(false)
    private val _currentUser = MutableStateFlow<User?>(null)
    private val _isSubmittingReview = MutableStateFlow(false)
    private val _reviewSubmitMessage = MutableStateFlow<String?>(null)
    private val _reviewSubmitSucceeded = MutableStateFlow<Boolean?>(null)
    private val _recommendations = MutableStateFlow<List<Product>>(emptyList())
    private val _isProductLoading = MutableStateFlow(true)
    private val _productErrorMessage = MutableStateFlow<String?>(null)
    private val _stockAlertSizes = MutableStateFlow<Set<ProductSize>>(emptySet())

    val uiState = combine(
        _product,
        _selectedSize,
        _selectedColor,
        favoritesRepository.favoriteIds,
        _addedToCart,
        _reviews,
        _reviewStats,
        _isReviewLoading,
        _hasReviewed,
        _isVerifiedPurchase,
        _currentUser,
        _isSubmittingReview,
        _reviewSubmitMessage,
        _reviewSubmitSucceeded,
        _recommendations,
        _isProductLoading,
        _productErrorMessage,
        _stockAlertSizes
    ) { values ->
        val product = values[0] as Product?
        val selectedSize = values[1] as ProductSize?
        val selectedColor = values[2] as String?
        @Suppress("UNCHECKED_CAST")
        val favorites = values[3] as Set<String>
        val addedToCart = values[4] as Boolean
        @Suppress("UNCHECKED_CAST")
        val reviews = values[5] as List<ProductReview>
        val reviewStats = values[6] as ReviewStats
        val isReviewLoading = values[7] as Boolean
        val hasReviewed = values[8] as Boolean
        val isVerifiedPurchase = values[9] as Boolean
        val currentUser = values[10] as User?
        val isSubmittingReview = values[11] as Boolean
        val reviewSubmitMessage = values[12] as String?
        val reviewSubmitSucceeded = values[13] as Boolean?
        @Suppress("UNCHECKED_CAST")
        val recommendations = values[14] as List<Product>
        val isProductLoading = values[15] as Boolean
        val productErrorMessage = values[16] as String?
        @Suppress("UNCHECKED_CAST")
        val stockAlertSizes = values[17] as Set<ProductSize>
        ProductDetailUiState(
            product = product,
            selectedSize = selectedSize,
            selectedColor = selectedColor,
            isFavorite = favorites.contains(productId),
            isLoading = isProductLoading,
            productErrorMessage = productErrorMessage,
            addedToCart = addedToCart,
            recommendations = recommendations,
            reviews = reviews,
            reviewStats = reviewStats,
            isReviewLoading = isReviewLoading,
            hasReviewed = hasReviewed,
            isVerifiedPurchase = isVerifiedPurchase,
            isAuthenticated = currentUser != null,
            isSubmittingReview = isSubmittingReview,
            reviewSubmitMessage = reviewSubmitMessage,
            reviewSubmitSucceeded = reviewSubmitSucceeded,
            stockAlertSizes = stockAlertSizes
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), ProductDetailUiState())

    /** The best claimable or claimed coupon this product's price reaches; null hides the line. */
    val couponOffer = combine(_product, couponRepository.coupons) { product, coupons ->
        product?.let { coupons.bestOffer(it.effectivePrice) }
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), null)

    private val _couponEvents = MutableSharedFlow<CouponEvent>(extraBufferCapacity = 2)
    /** Sign-in requests and claim messages for the coupon line. */
    val couponEvents: SharedFlow<CouponEvent> = _couponEvents.asSharedFlow()

    init {
        viewModelScope.launch {
            // Claim status belongs to the signed-in customer: reload per account.
            authRepository.currentUser.map { it?.id }.distinctUntilChanged().collect { couponRepository.refresh() }
        }
        viewModelScope.launch {
            authRepository.currentUser.collect { user ->
                _currentUser.value = user
                refreshHasReviewed(user)
                refreshVerifiedPurchase(user)
                refreshStockAlerts(user)
            }
        }

        viewModelScope.launch {
            productRepository.refreshShopCatalog()
        }

        viewModelScope.launch {
            loadProduct()
        }
    }

    fun retryLoadProduct() {
        viewModelScope.launch {
            productRepository.refreshShopCatalog(force = true)
            loadProduct()
        }
    }

    fun selectSize(size: ProductSize) {
        if (_product.value?.variants?.firstOrNull { it.size == size }?.isInStock != true) return
        _selectedSize.value = size
        savedStateHandle["product.size"] = size.rawValue
    }

    /**
     * Toggles a back-in-stock alert for an out-of-stock size (auth required).
     * Optimistic update, reverted when the request fails.
     */
    fun toggleStockAlert(size: ProductSize) {
        if (_currentUser.value == null) return
        val product = _product.value ?: return
        if (product.variants.firstOrNull { it.size == size }?.isInStock == true) return

        val hadAlert = size in _stockAlertSizes.value
        _stockAlertSizes.value = if (hadAlert) {
            _stockAlertSizes.value - size
        } else {
            _stockAlertSizes.value + size
        }

        viewModelScope.launch {
            val result = runCatching {
                if (hadAlert) {
                    stockAlertRepository.deleteAlert(product.id, size)
                } else {
                    stockAlertRepository.createAlert(product.id, size)
                }
            }
            if (result.isFailure) {
                _stockAlertSizes.value = if (hadAlert) {
                    _stockAlertSizes.value + size
                } else {
                    _stockAlertSizes.value - size
                }
            }
        }
    }

    fun selectColor(color: String) {
        if (color !in _product.value?.colors.orEmpty()) return
        savedStateHandle["product.color"] = color
    }

    fun toggleFavorite(wasFavorite: Boolean) {
        val product = _product.value
        viewModelScope.launch {
            favoritesRepository.toggleFavorite(productId)
            if (wasFavorite) {
                analyticsTracker.trackEvent(
                    name = "remove_from_wishlist",
                    params = mapOf("item_id" to productId)
                )
            } else if (product != null) {
                analyticsTracker.trackEvent(
                    name = "add_to_wishlist",
                    params = product.productAnalyticsParams()
                )
            }
        }
    }

    fun addToCart() {
        val product = _product.value ?: return
        val size = _selectedSize.value ?: return
        if (product.variants.firstOrNull { it.size == size }?.isInStock != true) return
        val color = _selectedColor.value ?: product.colors.firstOrNull()
        val productImage = product.primaryImage
        viewModelScope.launch {
            cartRepository.addItem(
                CartItem(
                    productId = product.id,
                    productName = product.name,
                    productImageUrl = productImage?.thumbnailUrl ?: productImage?.url,
                    size = size,
                    color = color,
                    unitPrice = product.effectivePrice,
                    preorder = product.preorder,
                    originalUnitPrice = product.price.takeIf { product.hasDiscount }
                )
            )
            analyticsTracker.trackEvent(
                name = "add_to_cart",
                params = product.productAnalyticsParams(size = size, quantity = 1)
            )
            _addedToCart.value = true
        }
    }

    fun trackBuyNowAddToCart() {
        val product = _product.value ?: return
        val size = _selectedSize.value ?: return
        if (product.variants.firstOrNull { it.size == size }?.isInStock != true) return
        analyticsTracker.trackEvent(
            name = "add_to_cart",
            params = product.productAnalyticsParams(size = size, quantity = 1)
        )
    }

    fun claimCoupon(coupon: Coupon) {
        viewModelScope.launch {
            when (val outcome = couponRepository.claimOutcome(coupon)) {
                ClaimOutcome.Claimed -> _couponEvents.emit(CouponEvent.Message("Купон авлаа"))
                ClaimOutcome.SignInRequired -> _couponEvents.emit(CouponEvent.SignIn)
                ClaimOutcome.Dropped -> Unit
                is ClaimOutcome.Failed -> _couponEvents.emit(CouponEvent.Message(outcome.message))
            }
        }
    }

    fun resetAddedToCart() {
        _addedToCart.value = false
    }

    fun loadReviews() {
        viewModelScope.launch {
            val targetProductId = _product.value?.id ?: productId
            _isReviewLoading.value = true
            runCatching {
                val reviews = reviewRepository.fetchProductReviews(targetProductId)
                val stats = reviewRepository.fetchReviewStats(targetProductId)
                _reviews.value = reviews
                _reviewStats.value = stats
            }
            _isReviewLoading.value = false
        }
    }

    fun submitReview(
        rating: Int,
        title: String?,
        comment: String?
    ) {
        val user = _currentUser.value ?: return
        val product = _product.value ?: return
        if (rating !in 1..5 || _isSubmittingReview.value) return

        viewModelScope.launch {
            _isSubmittingReview.value = true
            val result = runCatching {
                val isVerifiedPurchase = _isVerifiedPurchase.value ||
                    reviewRepository.hasUserPurchased(product.id, user.id)
                _isVerifiedPurchase.value = isVerifiedPurchase
                val submittedReview = reviewRepository.submitProductReview(
                    productId = product.id,
                    userId = user.id,
                    userName = user.fullName?.takeIf { it.isNotBlank() } ?: user.displayName,
                    rating = rating,
                    title = title,
                    comment = comment,
                    isVerifiedPurchase = isVerifiedPurchase
                )
                _hasReviewed.value = true
                _isVerifiedPurchase.value = submittedReview.isVerifiedPurchase
            }
            _isSubmittingReview.value = false
            if (result.isSuccess) {
                _reviewSubmitSucceeded.value = true
                _reviewSubmitMessage.value = "Сэтгэгдэл хяналтад илгээгдлээ."
                loadReviews()
            } else {
                _reviewSubmitSucceeded.value = false
                _reviewSubmitMessage.value = "Сэтгэгдэл илгээхэд алдаа гарлаа. Дахин оролдоно уу."
            }
        }
    }

    fun consumeReviewSubmitMessage() {
        _reviewSubmitMessage.value = null
        _reviewSubmitSucceeded.value = null
    }

    fun trackShareProduct(method: String = "share_sheet") {
        val product = _product.value ?: return
        analyticsTracker.trackEvent(
            name = "share",
            params = mapOf(
                "item_id" to product.id,
                "method" to method
            )
        )
    }

    fun trackProductDetailSectionToggle(section: String, expanded: Boolean) {
        analyticsTracker.trackEvent(
            name = "pdp_section_toggled",
            params = mapOf(
                "section" to section,
                "expanded" to expanded.toString()
            )
        )
    }

    fun trackSizeGuideViewed() {
        val product = _product.value ?: return
        analyticsTracker.trackEvent(
            name = "size_guide_viewed",
            params = mapOf("product_id" to product.id)
        )
    }

    private fun refreshHasReviewed(user: User?) {
        val targetProductId = _product.value?.id ?: productId
        if (user == null || targetProductId.isBlank()) {
            _hasReviewed.value = false
            return
        }

        viewModelScope.launch {
            _hasReviewed.value = runCatching {
                reviewRepository.hasUserReviewed(targetProductId, user.id)
            }.getOrDefault(false)
        }
    }

    private fun refreshStockAlerts(user: User?) {
        if (user == null) {
            _stockAlertSizes.value = emptySet()
            return
        }

        viewModelScope.launch {
            val targetProductId = _product.value?.id ?: productId
            _stockAlertSizes.value = runCatching {
                stockAlertRepository.fetchAlerts()
                    // Only armed alerts render as PDP chips; recently triggered
                    // alerts belong to the home "Ирлээ" card.
                    .filter { it.productId == targetProductId && it.status == StockAlertStatus.ACTIVE }
                    .map { it.size }
                    .toSet()
            }.getOrDefault(emptySet())
        }
    }

    private fun refreshVerifiedPurchase(user: User?) {
        val targetProductId = _product.value?.id ?: productId
        if (user == null || targetProductId.isBlank()) {
            _isVerifiedPurchase.value = false
            return
        }

        viewModelScope.launch {
            _isVerifiedPurchase.value = runCatching {
                reviewRepository.hasUserPurchased(targetProductId, user.id)
            }.getOrDefault(false)
        }
    }

    private suspend fun loadProduct() {
        _isProductLoading.value = true
        _productErrorMessage.value = null

        val product = productRepository.getProduct(productId)
        _product.value = product
        if (product != null) {
            val selectedSize = _selectedSize.value
            if (selectedSize !in product.sizes ||
                product.variants.firstOrNull { it.size == selectedSize }?.isInStock != true
            ) {
                _selectedSize.value = product.sizes.firstOrNull { size ->
                    product.variants.firstOrNull { it.size == size }?.isInStock == true
                }
            }
            savedStateHandle["product.size"] = _selectedSize.value?.rawValue
            if (_selectedColor.value !in product.colors) {
                savedStateHandle.set<String?>("product.color", null)
            }
        }
        _isProductLoading.value = false

        if (product == null) {
            _productErrorMessage.value = "Бүтээгдэхүүн олдсонгүй. Дахин оролдоно уу."
            return
        }

        recentlyViewedRepository.addProductId(product.id)
        analyticsTracker.trackEvent(
            name = "view_item",
            params = product.productAnalyticsParams()
        )
        loadReviews()
        loadSimilarProducts(product.id)
        refreshHasReviewed(_currentUser.value)
        refreshVerifiedPurchase(_currentUser.value)
        refreshStockAlerts(_currentUser.value)
    }

    // Backend-ranked "Төстэй бараа" rail; the repository falls back to a local
    // heuristic when the endpoint is unreachable.
    private fun loadSimilarProducts(id: String) {
        viewModelScope.launch {
            _recommendations.value = runCatching {
                productRepository.getSimilarProducts(id)
            }.getOrDefault(emptyList())
        }
    }

    private fun Product.productAnalyticsParams(
        size: ProductSize? = null,
        quantity: Int? = null
    ): Map<String, String> {
        val params = mutableMapOf(
            "item_id" to id,
            "item_name" to name,
            "item_category" to (categoryId ?: "unknown"),
            "price" to effectivePrice.toString(),
            "currency" to "MNT"
        )
        if (size != null) {
            params["item_variant"] = size.rawValue
        }
        if (quantity != null) {
            params["quantity"] = quantity.toString()
        }
        return params
    }
}
