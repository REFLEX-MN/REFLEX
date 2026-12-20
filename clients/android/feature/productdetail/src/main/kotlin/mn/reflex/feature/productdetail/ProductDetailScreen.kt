package mn.reflex.feature.productdetail

import android.content.Context
import android.content.Intent
import mn.reflex.core.domain.model.DeliveryOption
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.keyframes
import androidx.compose.animation.core.spring
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.outlined.FavoriteBorder
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Bolt
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.ChatBubbleOutline
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.IosShare
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.automirrored.filled.VolumeOff
import androidx.compose.material.icons.automirrored.filled.VolumeUp
import androidx.compose.material.icons.filled.ShoppingBag
import androidx.compose.material.icons.filled.SquareFoot
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.Straighten
import androidx.compose.material.icons.filled.TouchApp
import androidx.compose.material.icons.filled.Verified
import androidx.compose.material.icons.outlined.StarBorder
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import mn.reflex.core.designsystem.component.ReflexScreenScaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import mn.reflex.core.designsystem.component.CustomerProductLayout
import mn.reflex.core.designsystem.component.CachedImage
import mn.reflex.core.designsystem.component.ErrorState
import mn.reflex.core.designsystem.component.LoadingIndicator
import mn.reflex.core.designsystem.component.ReflexAlertDialog
import mn.reflex.core.designsystem.component.ReflexBottomSheet
import mn.reflex.core.designsystem.component.ReflexLoadingSpinner
import mn.reflex.core.designsystem.component.ReflexVideoSurface
import mn.reflex.core.designsystem.component.SaleBadge
import mn.reflex.core.designsystem.component.ProductCouponLine
import mn.reflex.core.domain.model.CouponClaimStatus
import mn.reflex.core.designsystem.component.ThumbnailSizePx
import mn.reflex.core.designsystem.component.reflexClickable
import mn.reflex.core.designsystem.theme.PlayfairDisplay
import mn.reflex.core.designsystem.theme.ReflexColors
import mn.reflex.core.designsystem.theme.ReflexTheme
import mn.reflex.core.domain.model.Product
import mn.reflex.core.domain.model.ProductImage
import mn.reflex.core.domain.model.ProductReview
import mn.reflex.core.domain.model.ProductSize
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.roundToInt

internal object ProductDetailTestTags {
    const val DESCRIPTION_HEADER = "pdp_section_description_header"
    const val DESCRIPTION_CONTENT = "pdp_section_description_content"
    const val REVIEWS_HEADER = "pdp_section_reviews_header"
    const val REVIEWS_CONTENT = "pdp_section_reviews_content"
    const val RECOMMENDATIONS_HEADER = "pdp_section_recommendations_header"
    const val RECOMMENDATIONS_CONTENT = "pdp_section_recommendations_content"
}

private fun Modifier.productDetailEntrance(progress: Float): Modifier = graphicsLayer {
    alpha = progress
    translationY = (1f - progress) * 20.dp.toPx()
}

@OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
@Composable
fun ProductDetailScreen(
    viewModel: ProductDetailViewModel,
    onBack: () -> Unit,
    onProductClick: (String) -> Unit,
    onBuyNow: (String, ProductSize, String?, DeliveryOption) -> Unit,
    onSignIn: () -> Unit = {}
) {
    val uiState by viewModel.uiState.collectAsState()
    val couponOffer by viewModel.couponOffer.collectAsState()
    var couponMessage by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(Unit) {
        viewModel.couponEvents.collect { event ->
            when (event) {
                CouponEvent.SignIn -> onSignIn()
                is CouponEvent.Message -> couponMessage = event.text
            }
        }
    }
    LaunchedEffect(couponMessage) {
        if (couponMessage != null) {
            delay(2500)
            couponMessage = null
        }
    }
    val checkoutDeliveryOption by viewModel.checkoutDeliveryOption.collectAsState()
    val context = LocalContext.current
    val haptic = LocalHapticFeedback.current
    var showPreorder by rememberSaveable { mutableStateOf(false) }
    var preorderDelivery by rememberSaveable { mutableStateOf<DeliveryOption?>(null) }
    var showWriteReviewSheet by rememberSaveable { mutableStateOf(false) }
    var reviewRating by rememberSaveable { mutableIntStateOf(0) }
    var reviewTitle by rememberSaveable { mutableStateOf("") }
    var reviewComment by rememberSaveable { mutableStateOf("") }
    var reviewSubmitErrorMessage by rememberSaveable { mutableStateOf<String?>(null) }
    var showSizeGuideSheet by rememberSaveable { mutableStateOf(false) }
    var isDescriptionExpanded by rememberSaveable { mutableStateOf(true) }
    var isReviewsExpanded by rememberSaveable { mutableStateOf(false) }
    var isRecommendationsExpanded by rememberSaveable { mutableStateOf(false) }
    var showAddedToCartToast by remember { mutableStateOf(false) }
    var sizeWarningPulse by remember { mutableIntStateOf(0) }
    var detailInfoAppeared by remember { mutableStateOf(false) }
    var detailOptionsAppeared by remember { mutableStateOf(false) }
    var detailSectionsAppeared by remember { mutableStateOf(false) }
    val productAppearanceKey = uiState.product?.id
    val detailInfoProgress by animateFloatAsState(
        targetValue = if (detailInfoAppeared) 1f else 0f,
        animationSpec = spring(stiffness = 520f, dampingRatio = 0.78f),
        label = "productDetailInfoAppearance"
    )
    val detailOptionsProgress by animateFloatAsState(
        targetValue = if (detailOptionsAppeared) 1f else 0f,
        animationSpec = spring(stiffness = 520f, dampingRatio = 0.78f),
        label = "productDetailOptionsAppearance"
    )
    val detailSectionsProgress by animateFloatAsState(
        targetValue = if (detailSectionsAppeared) 1f else 0f,
        animationSpec = spring(stiffness = 520f, dampingRatio = 0.78f),
        label = "productDetailSectionsAppearance"
    )
    val sizePromptOffset = remember { Animatable(0f) }
    val requestSizeSelection = {
        haptic.performHapticFeedback(HapticFeedbackType.LongPress)
        sizeWarningPulse += 1
    }

    fun openDirectCheckout(delivery: DeliveryOption) {
        val product = uiState.product ?: return
        val size = uiState.selectedSize ?: return
        if (product.variants.firstOrNull { it.size == size }?.isInStock != true) return
        if (product.colors.size > 1 && uiState.selectedColor == null) return
        viewModel.trackBuyNowAddToCart()
        onBuyNow(product.id, size, uiState.selectedColor ?: product.colors.firstOrNull(), delivery)
    }

    fun requestPurchase(delivery: DeliveryOption?) {
        val product = uiState.product ?: return
        if (uiState.selectedSize == null || (product.colors.size > 1 && uiState.selectedColor == null)) {
            requestSizeSelection()
            return
        }
        if (product.variants.firstOrNull { it.size == uiState.selectedSize }?.isInStock != true) return
        if (product.preorder != null) {
            preorderDelivery = delivery
            showPreorder = true
        } else if (delivery != null) {
            openDirectCheckout(delivery)
        } else {
            viewModel.addToCart()
        }
    }

    LaunchedEffect(productAppearanceKey) {
        if (productAppearanceKey == null) return@LaunchedEffect
        detailInfoAppeared = false
        detailOptionsAppeared = false
        detailSectionsAppeared = false
        delay(100)
        detailInfoAppeared = true
        delay(100)
        detailOptionsAppeared = true
        delay(100)
        detailSectionsAppeared = true
    }

    LaunchedEffect(sizeWarningPulse) {
        if (sizeWarningPulse > 0) {
            sizePromptOffset.snapTo(0f)
            sizePromptOffset.animateTo(
                targetValue = 0f,
                animationSpec = keyframes {
                    durationMillis = 500
                    -10f at 60
                    10f at 120
                    -8f at 180
                    8f at 240
                    -5f at 300
                    5f at 360
                    0f at 500
                }
            )
        }
    }

    LaunchedEffect(uiState.addedToCart) {
        if (uiState.addedToCart) {
            viewModel.resetAddedToCart()
            showAddedToCartToast = true
            delay(2000)
            showAddedToCartToast = false
        }
    }

    LaunchedEffect(uiState.reviewSubmitMessage) {
        val message = uiState.reviewSubmitMessage ?: return@LaunchedEffect
        if (uiState.reviewSubmitSucceeded == true) {
            showWriteReviewSheet = false
            reviewRating = 0
            reviewTitle = ""
            reviewComment = ""
        } else {
            reviewSubmitErrorMessage = message
        }
        viewModel.consumeReviewSubmitMessage()
    }

    val product = uiState.product
    if (product == null) {
        ReflexScreenScaffold { _ ->
            if (uiState.isLoading) LoadingIndicator()
            else ErrorState(
                message = uiState.productErrorMessage ?: "Бүтээгдэхүүн олдсонгүй",
                onRetry = viewModel::retryLoadProduct
            )
        }
    } else {
        val visibleMediaItems = remember(product, uiState.selectedColor) {
            product.mediaItemsFor(uiState.selectedColor)
        }
        CustomerProductLayout(
            scrollModifier = Modifier.testTag("product-scroll"),
            actions = {
                Column(
                    Modifier.fillMaxWidth().background(ReflexColors.BackgroundPrimary)
                ) {
                    HorizontalDivider(thickness = 1.dp, color = ReflexColors.Hairline)
                    // Side by side (Irmuun picked mock B): pickup left, buy right.
                    Row(Modifier.padding(start = ReflexTheme.spacing.screenPadding, end = ReflexTheme.spacing.screenPadding, top = 12.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        ProductDetailBottomActionButton(
                            onClick = { requestPurchase(DeliveryOption.PICKUP) },
                            modifier = Modifier.weight(1f).heightIn(min = 54.dp).testTag("product-pickup"),
                            backgroundColor = Color.Transparent, borderColor = ReflexColors.TextPrimary
                        ) {
                            // Large text wraps to a second line instead of ending in "…".
                            Text("Дэлгүүрээс авах", fontSize = 16.sp, color = ReflexColors.TextPrimary, textAlign = TextAlign.Center,
                                maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(horizontal = 6.dp))
                        }
                        ProductDetailBottomActionButton(
                            onClick = { requestPurchase(checkoutDeliveryOption) },
                            modifier = Modifier.weight(1f).heightIn(min = 54.dp).testTag("product-buy-now"),
                            backgroundColor = ReflexColors.TextPrimary
                        ) {
                            // Compose 1.7 has no auto-size, so the long preorder label
                            // steps down to 14 sp to fit a half-width button on 360 dp
                            // phones (iOS shrinks it to 80% the same way).
                            val isPreorder = uiState.product?.preorder != null
                            Text(if (isPreorder) "Урьдчилж захиалах" else "Шууд авах",
                                fontSize = if (isPreorder) 14.sp else 16.sp, color = ReflexColors.BackgroundPrimary, textAlign = TextAlign.Center,
                                maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(horizontal = 6.dp))
                        }
                    }
                    Text("Сагсанд нэмэх", fontSize = 14.sp, color = ReflexColors.TextPrimary,
                        textDecoration = TextDecoration.Underline, textAlign = TextAlign.Center,
                        modifier = Modifier.fillMaxWidth().testTag("product-add-to-cart")
                            .heightIn(min = 48.dp).reflexClickable { requestPurchase(null) }.padding(vertical = 14.dp))
                }
            },
            media = {
                key(product.id, uiState.selectedColor ?: "all-colors") {
                    ProductMediaGallery(
                        mediaItems = visibleMediaItems,
                        productVideoUrl = product.videoUrl,
                        videoPosterUrl = product.primaryImage?.url,
                        modifier = Modifier.fillMaxSize()
                    )
                }
            },
            header = {
                Box(Modifier.fillMaxWidth()) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(
                                start = ReflexTheme.spacing.screenPadding,
                                top = 12.dp,
                                end = ReflexTheme.spacing.screenPadding
                            )
                            .align(Alignment.TopCenter),
                        horizontalArrangement = Arrangement.Start,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        ProductHeaderIconButton(
                            icon = Icons.AutoMirrored.Filled.KeyboardArrowLeft,
                            tint = Color.White,
                            contentDescription = "Буцах",
                            onClick = onBack
                        )
                        Spacer(Modifier.weight(1f))
                        ProductHeaderFavoriteButton(uiState.isFavorite) { viewModel.toggleFavorite(uiState.isFavorite) }
                    }

                    if (showAddedToCartToast) {
                        AddedToCartToast(
                            modifier = Modifier
                                .align(Alignment.TopCenter)
                                .statusBarsPadding()
                                .padding(top = 20.dp)
                        )
                    }
                }
            },
            details = {
                Column(Modifier.fillMaxWidth()) {
                    Column(
                        modifier = Modifier
                            .padding(horizontal = ReflexTheme.spacing.screenPadding)
                            .padding(top = 16.dp)
                    ) {
                        Column(modifier = Modifier.productDetailEntrance(detailInfoProgress)) {
                            // Mock A1 .pr: red sale price, struck old price, -N%.
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                if (product.hasDiscount) {
                                    Text(
                                        text = product.displaySalePrice ?: "",
                                        fontSize = 23.sp,
                                        fontWeight = FontWeight.ExtraBold,
                                        color = ReflexColors.BrandRed,
                                        modifier = Modifier.testTag("pdp-sale-price")
                                    )
                                    Spacer(Modifier.width(7.dp))
                                    Text(
                                        text = product.displayPrice,
                                        fontSize = 15.sp,
                                        color = ReflexColors.TextSecondary,
                                        textDecoration = TextDecoration.LineThrough
                                    )
                                    product.discountPercentage?.let { discount ->
                                        Spacer(Modifier.width(7.dp))
                                        SaleBadge(percentage = discount)
                                    }
                                } else {
                                    Text(
                                        text = product.displayPrice,
                                        fontSize = 23.sp,
                                        fontWeight = FontWeight.ExtraBold,
                                        color = ReflexColors.TextPrimary
                                    )
                                }
                            }
                            Text(
                                text = product.name,
                                style = TextStyle(
                                    fontFamily = androidx.compose.ui.text.font.FontFamily.SansSerif,
                                    fontWeight = FontWeight.SemiBold,
                                    fontSize = 17.sp
                                ),
                                color = ReflexColors.TextPrimary,
                                modifier = Modifier.padding(top = 6.dp)
                            )
                            if (product.preorder != null) Row(Modifier.padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                Box(Modifier.size(7.dp).background(ReflexColors.BrandRed))
                                Text("УРЬДЧИЛСАН ЗАХИАЛГА", fontSize = 11.sp, fontWeight = FontWeight.Bold, letterSpacing = 1.sp, color = ReflexColors.TextPrimary)
                            }
                            // Mock A1 .meta: "★4.8 (126) · 340 зарагдсан", each part only above zero.
                            product.statsLine?.let { stats ->
                                Text(stats, fontSize = 14.sp, color = ReflexColors.TextSecondary,
                                    modifier = Modifier.padding(top = 4.dp).testTag("pdp-stats"))
                            }
                            couponOffer?.let { coupon ->
                                ProductCouponLine(
                                    headline = coupon.headline,
                                    text = coupon.productLineText,
                                    buttonLabel = coupon.claimLabel,
                                    claimed = coupon.claimStatus == CouponClaimStatus.CLAIMED,
                                    onClaim = if (coupon.canClaim) ({ viewModel.claimCoupon(coupon) }) else null,
                                    modifier = Modifier.padding(top = 10.dp).testTag("pdp-coupon")
                                )
                            }
                            couponMessage?.let { message ->
                                Text(message, fontSize = 13.sp, color = ReflexColors.TextSecondary, modifier = Modifier.padding(top = 6.dp))
                            }
                        }

                        Column(modifier = Modifier.productDetailEntrance(detailOptionsProgress)) {
                            Spacer(Modifier.height(16.dp))

                            val availableSizes = ProductSize.entries.filter { it in product.sizes }
                            androidx.compose.foundation.layout.FlowRow(horizontalArrangement = Arrangement.spacedBy(9.dp), verticalArrangement = Arrangement.spacedBy(9.dp)) {
                                availableSizes.forEach { size ->
                                    val variant = product.variants.firstOrNull { it.size == size }
                                    SizeSelectorItem(
                                        size = size,
                                        selected = uiState.selectedSize == size,
                                        isInStock = variant?.isInStock == true,
                                        isLowStock = variant?.isLowStock == true,
                                        // Back-in-stock notify toggle, auth-gated like the write-review flow
                                        showStockAlertToggle = uiState.isAuthenticated,
                                        stockAlertActive = size in uiState.stockAlertSizes,
                                        onSelect = {
                                            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                            viewModel.selectSize(size)
                                        },
                                        onToggleStockAlert = {
                                            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                            viewModel.toggleStockAlert(size)
                                        }
                                    )
                                }
                            }

                            if (uiState.selectedSize == null) {
                                Row(
                                    modifier = Modifier
                                        .offset(x = sizePromptOffset.value.dp)
                                        .padding(top = 4.dp),
                                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Icon(
                                        imageVector = Icons.Default.TouchApp,
                                        contentDescription = null,
                                        tint = ReflexColors.TextSecondary,
                                        modifier = Modifier.size(13.dp)
                                    )
                                    Text(
                                        "Хэмжээ сонгоно уу",
                                        color = ReflexColors.TextSecondary,
                                        fontSize = 13.sp,
                                        fontWeight = FontWeight.Medium
                                    )
                                }
                            }

                            if (product.colors.size > 1) {
                                Spacer(Modifier.height(ReflexTheme.spacing.lg))
                                ColorSelectorSection(
                                    colors = product.colors,
                                    selectedColor = uiState.selectedColor,
                                    warningOffset = sizePromptOffset.value,
                                    onColorSelect = { color ->
                                        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                        viewModel.selectColor(color)
                                    }
                                )
                            }

                            // product.videoUrl now plays as the last gallery page
                            // (see ProductMediaGallery) instead of an inline section.
                        }
                    }

                    val reviewsSummary = if (uiState.reviewStats.totalReviews > 0) {
                        String.format(
                            Locale.US,
                            "%.1f ★ · %d сэтгэгдэл",
                            uiState.reviewStats.averageRating,
                            uiState.reviewStats.totalReviews
                        )
                    } else {
                        "Үнэлгээ, сэтгэгдэл харах"
                    }

                    Column(modifier = Modifier.productDetailEntrance(detailSectionsProgress)) {
                        Spacer(Modifier.height(ReflexTheme.spacing.lg))
                        HorizontalDivider(
                            modifier = Modifier.padding(horizontal = ReflexTheme.spacing.screenPadding),
                            thickness = 0.5.dp,
                            color = ReflexColors.ReflexLightGray
                        )
                        Spacer(Modifier.height(20.dp))
                        CollapsibleDetailSection(
                            title = "ДЭЛГЭРЭНГҮЙ",
                            summary = summarizeDescription(product.description),
                            expanded = isDescriptionExpanded,
                            onExpandedChange = { expanded ->
                                isDescriptionExpanded = expanded
                                viewModel.trackProductDetailSectionToggle("description", expanded)
                            },
                            headerTag = ProductDetailTestTags.DESCRIPTION_HEADER,
                            contentTag = ProductDetailTestTags.DESCRIPTION_CONTENT
                        ) {
                            Text(
                                text = product.description,
                                fontSize = 14.sp,
                                lineHeight = 20.sp,
                                color = ReflexColors.TextPrimary
                            )
                        }

                        Spacer(Modifier.height(20.dp))
                        CollapsibleDetailSection(
                            title = "ҮНЭЛГЭЭ & СЭТГЭГДЭЛ",
                            summary = reviewsSummary,
                            expanded = isReviewsExpanded,
                            onExpandedChange = { expanded ->
                                isReviewsExpanded = expanded
                                viewModel.trackProductDetailSectionToggle("reviews", expanded)
                            },
                            headerTag = ProductDetailTestTags.REVIEWS_HEADER,
                            contentTag = ProductDetailTestTags.REVIEWS_CONTENT
                        ) {
                            ReviewSection(
                                uiState = uiState,
                                showHeader = false,
                                onWriteReview = {
                                    reviewRating = 0
                                    reviewTitle = ""
                                    reviewComment = ""
                                    showWriteReviewSheet = true
                                }
                            )
                        }

                        RecommendationsCollapsibleSection(
                            recommendations = uiState.recommendations,
                            expanded = isRecommendationsExpanded,
                            onExpandedChange = { expanded ->
                                isRecommendationsExpanded = expanded
                                viewModel.trackProductDetailSectionToggle("recommendations", expanded)
                            },
                            onProductClick = onProductClick
                        )
                    }
                }
            }
        )
    }

    if (showPreorder) uiState.product?.preorder?.let { preorder ->
        ReflexBottomSheet(onDismissRequest = { showPreorder = false }, shape = androidx.compose.ui.graphics.RectangleShape, showDragHandle = false) {
            Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = ReflexTheme.spacing.screenPadding).padding(top = 27.dp)) {
                Text("УРЬДЧИЛСАН ЗАХИАЛГА", fontSize = 13.sp, fontWeight = FontWeight.Bold, letterSpacing = 1.2.sp, color = ReflexColors.TextSecondary)
                Text(preorder.arrivalWindowText, fontSize = 36.sp, fontFamily = mn.reflex.core.designsystem.theme.ReflexDisplay,
                    fontWeight = FontWeight.Bold, color = ReflexColors.TextPrimary, modifier = Modifier.padding(top = 10.dp))
                Text("Энэ бараа одоогоор ирээгүй. Төлбөр төлснөөс хойш ${preorder.etaText}т ирнэ. Ирмэгц танд мэдэгдэнэ.",
                    fontSize = 15.sp, color = ReflexColors.TextSecondary, modifier = Modifier.padding(top = 10.dp))
                ProductDetailBottomActionButton(onClick = {
                    showPreorder = false
                    val delivery = preorderDelivery
                    if (delivery == null) viewModel.addToCart() else openDirectCheckout(delivery)
                },
                    modifier = Modifier.padding(top = 22.dp).fillMaxWidth().height(58.dp), backgroundColor = ReflexColors.TextPrimary) {
                    Text(if (preorderDelivery == null) "Ойлголоо, сагслах" else "Үргэлжлүүлэх",
                        fontSize = 17.sp, color = ReflexColors.BackgroundPrimary)
                }
                Text("Болих", fontSize = 15.sp, color = ReflexColors.TextSecondary,
                    modifier = Modifier.fillMaxWidth().reflexClickable { showPreorder = false }.padding(vertical = 16.dp), textAlign = TextAlign.Center)
            }
        }
    }
    if (showWriteReviewSheet) {
        ReflexBottomSheet(onDismissRequest = { showWriteReviewSheet = false }) {
            WriteReviewSheetContent(
                rating = reviewRating,
                onRatingChange = { reviewRating = it },
                title = reviewTitle,
                onTitleChange = { reviewTitle = it },
                comment = reviewComment,
                onCommentChange = { reviewComment = it.take(500) },
                isSubmitting = uiState.isSubmittingReview,
                isVerifiedPurchase = uiState.isVerifiedPurchase,
                onDismiss = { showWriteReviewSheet = false },
                onSubmit = {
                    viewModel.submitReview(
                        rating = reviewRating,
                        title = reviewTitle.takeIf { it.isNotEmpty() },
                        comment = reviewComment.take(500).takeIf { it.isNotEmpty() }
                    )
                }
            )
        }
    }

    reviewSubmitErrorMessage?.let { message ->
        ReflexAlertDialog(
            onDismissRequest = { reviewSubmitErrorMessage = null },
            title = "Алдаа",
            message = message,
            confirmText = "OK",
            onConfirm = { reviewSubmitErrorMessage = null }
        )
    }

    val sizeGuideProduct = uiState.product
    if (showSizeGuideSheet && sizeGuideProduct != null) {
        val guideKind = sizeGuideProduct.sizeGuideKind()
        if (guideKind != null) {
            ReflexBottomSheet(
                onDismissRequest = { showSizeGuideSheet = false },
                skipPartiallyExpanded = true
            ) {
                SizeGuideSheetContent(
                    product = sizeGuideProduct,
                    guideKind = guideKind,
                    onClose = { showSizeGuideSheet = false }
                )
            }
        }
    }
}

/**
 * One size chip in the selector. Out-of-stock sizes render a "Мэдэгдэх"
 * back-in-stock toggle below the chip; the armed state renders "Мэдэгдэнэ"
 * with a brand-red check (the sanctioned armed stock-alert signal). The
 * toggle is only shown to signed-in users.
 */
@Composable
private fun SizeSelectorItem(
    size: ProductSize,
    selected: Boolean,
    isInStock: Boolean,
    isLowStock: Boolean,
    showStockAlertToggle: Boolean,
    stockAlertActive: Boolean,
    onSelect: () -> Unit,
    onToggleStockAlert: () -> Unit
) {
    val interactionSource = remember { MutableInteractionSource() }
    val width = when (size.displayName.length) {
        in 0..2 -> 54.dp
        in 3..4 -> 64.dp
        else -> 76.dp
    }

    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        Box(
            modifier = Modifier
                .testTag("product-size-${size.rawValue}${if (selected) "-selected" else ""}")
                .width(width)
                .height(40.dp)
                .clickable(
                    enabled = isInStock,
                    interactionSource = interactionSource,
                    indication = null,
                    onClick = onSelect
                ),
            contentAlignment = Alignment.Center
        ) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(ReflexColors.BackgroundPrimary)
                    .border(1.dp, if (selected) ReflexColors.TextPrimary else ReflexColors.TextPrimary.copy(alpha = .16f))
            )
            Text(size.displayName, fontSize = 15.sp, fontWeight = FontWeight.SemiBold,
                textDecoration = if (isInStock) TextDecoration.None else TextDecoration.LineThrough,
                color = if (isInStock) ReflexColors.TextPrimary else ReflexColors.TextSecondary.copy(alpha = .45f))
        }

        if (!isInStock && showStockAlertToggle) {
            val toggleInteractionSource = remember { MutableInteractionSource() }
            Row(
                modifier = Modifier
                    .clickable(
                        interactionSource = toggleInteractionSource,
                        indication = null,
                        onClick = onToggleStockAlert
                    )
                    .semantics {
                        contentDescription = if (stockAlertActive) {
                            "${size.displayName} нөөцөд орвол мэдэгдэнэ"
                        } else {
                            "${size.displayName} нөөцөд орвол мэдэгдэх"
                        }
                    },
                horizontalArrangement = Arrangement.spacedBy(2.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                if (stockAlertActive) {
                    Icon(
                        imageVector = Icons.Default.Check,
                        contentDescription = null,
                        tint = ReflexColors.BrandRed,
                        modifier = Modifier.size(11.dp)
                    )
                }
                Text(
                    text = if (stockAlertActive) "Мэдэгдэнэ" else "Мэдэгдэх",
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Medium,
                    color = if (stockAlertActive) ReflexColors.TextPrimary else ReflexColors.TextSecondary
                )
            }
        }
    }
}

@Composable
private fun ProductDetailBottomActionButton(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    interactionSource: MutableInteractionSource = remember { MutableInteractionSource() },
    backgroundColor: Color,
    borderColor: Color? = null,
    content: @Composable () -> Unit
) {
    val shape = RectangleShape

    Box(
        modifier = modifier
            .clip(shape)
            .background(backgroundColor)
            .then(
                if (borderColor != null) {
                    Modifier.border(BorderStroke(1.dp, borderColor), shape)
                } else {
                    Modifier
                }
            )
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                onClick = onClick
            )
            .padding(horizontal = ReflexTheme.spacing.xs),
        contentAlignment = Alignment.Center
    ) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.xs),
            verticalAlignment = Alignment.CenterVertically
        ) {
            content()
        }
    }
}

@Composable
private fun ProductMediaGallery(
    mediaItems: List<ProductImage>,
    productVideoUrl: String?,
    videoPosterUrl: String?,
    modifier: Modifier = Modifier
) {
    // The product-level video (if any) is appended as the last pager page.
    val videoUrl = productVideoUrl?.takeIf { it.isNotBlank() }
    val pageCount = mediaItems.size + (if (videoUrl != null) 1 else 0)
    if (pageCount == 0) return

    val pagerState = rememberPagerState(pageCount = { pageCount })

    Box(modifier = modifier.background(ReflexColors.ReflexLightGray)) {
        HorizontalPager(
            state = pagerState,
            modifier = Modifier.fillMaxSize()
        ) { page ->
            // Videos only play on the settled page; swiping away pauses them.
            val isActivePage = pagerState.settledPage == page
            val media = mediaItems.getOrNull(page)
            when {
                media == null && videoUrl != null -> ProductVideoPage(
                    videoUrl = videoUrl,
                    posterUrl = videoPosterUrl,
                    isActivePage = isActivePage,
                    modifier = Modifier.fillMaxSize()
                )
                media != null && media.isVideo -> ProductVideoPage(
                    videoUrl = media.url,
                    posterUrl = videoPosterUrl,
                    isActivePage = isActivePage,
                    modifier = Modifier.fillMaxSize()
                )
                // The list thumbnail (usually cached) shows until the sharp photo lands.
                media != null -> CachedImage(
                    url = media.url,
                    contentDescription = null,
                    placeholderUrl = media.thumbnailUrl,
                    modifier = Modifier.fillMaxSize()
                )
            }
        }

        if (pageCount > 1) {
            Row(
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .padding(bottom = 10.dp),
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                repeat(pageCount) { index ->
                    val dotScale by animateFloatAsState(
                        targetValue = if (index == pagerState.currentPage) 1f else 0.85f,
                        label = "productMediaIndicatorScale"
                    )
                    Box(
                        modifier = Modifier
                            .width(17.dp).height(2.dp)
                            .background(
                                if (index == pagerState.currentPage) {
                                    Color.White
                                } else {
                                    Color.White.copy(alpha = 0.4f)
                                }
                            )
                    )
                }
            }
        }
    }
}

/**
 * A video page in the product gallery: muted autoplaying loop with the first
 * product image as poster. Tapping anywhere toggles the sound; playback only
 * runs while this is the settled pager page and the screen is resumed.
 */
@Composable
private fun ProductVideoPage(
    videoUrl: String,
    posterUrl: String?,
    isActivePage: Boolean,
    modifier: Modifier = Modifier
) {
    var soundOn by remember(videoUrl) { mutableStateOf(false) }

    Box(
        modifier = modifier
            .background(Color.Black)
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null
            ) { soundOn = !soundOn }
    ) {
        ReflexVideoSurface(
            videoUrl = videoUrl,
            posterUrl = posterUrl,
            isActive = isActivePage,
            soundOn = soundOn,
            cropToFill = false,
            modifier = Modifier.fillMaxSize()
        )

        Icon(
            imageVector = if (soundOn) {
                Icons.AutoMirrored.Filled.VolumeUp
            } else {
                Icons.AutoMirrored.Filled.VolumeOff
            },
            contentDescription = if (soundOn) "Дуу хаах" else "Дуу нээх",
            tint = Color.White.copy(alpha = 0.9f),
            modifier = Modifier
                .align(Alignment.TopEnd)
                .padding(ReflexTheme.spacing.lg)
                .size(24.dp)
        )
    }
}

@Composable
private fun BagPlusIcon(
    tint: Color,
    modifier: Modifier = Modifier
) {
    Box(modifier = modifier.size(14.dp)) {
        Icon(
            imageVector = Icons.Default.ShoppingBag,
            contentDescription = null,
            tint = tint,
            modifier = Modifier.matchParentSize()
        )
        Box(
            modifier = Modifier
                .align(Alignment.TopEnd)
                .size(7.dp)
                .clip(CircleShape)
                .background(tint),
            contentAlignment = Alignment.Center
        ) {
            Icon(
                imageVector = Icons.Default.Add,
                contentDescription = null,
                tint = ReflexColors.BackgroundPrimary,
                modifier = Modifier.size(5.dp)
            )
        }
    }
}

@Composable
private fun AddedToCartToast(modifier: Modifier = Modifier) {
    Row(
        modifier = modifier
            .clip(RoundedCornerShape(100.dp))
            .background(ReflexColors.Surface)
            .border(1.dp, ReflexColors.Hairline, RoundedCornerShape(100.dp))
            .padding(horizontal = ReflexTheme.spacing.lg, vertical = ReflexTheme.spacing.md),
        horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.sm),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(
            imageVector = Icons.Default.CheckCircle,
            contentDescription = null,
            tint = ReflexColors.Success,
            modifier = Modifier.size(20.dp)
        )
        Text(
            text = "Сагсанд нэмэгдлээ",
            fontSize = 14.sp,
            fontWeight = FontWeight.Medium,
            color = ReflexColors.TextPrimary
        )
    }
}

@Composable
private fun ColorSelectorSection(
    colors: List<String>,
    selectedColor: String?,
    warningOffset: Float,
    onColorSelect: (String) -> Unit
) {
    Column(verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.sm)) {
        Text(
            "ӨНГӨ",
            fontWeight = FontWeight.Medium,
            fontSize = 12.sp,
            letterSpacing = 2.sp,
            color = ReflexColors.TextSecondary
        )

        LazyRow(horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.sm)) {
            items(colors) { colorName ->
                val selected = selectedColor == colorName
                val interactionSource = remember { MutableInteractionSource() }
                Row(
                    modifier = Modifier
                        .testTag("product-color-$colorName${if (selected) "-selected" else ""}")
                        .height(40.dp)
                        .border(1.dp, if (selected) ReflexColors.TextPrimary else ReflexColors.TextPrimary.copy(alpha = .16f))
                        .clickable(
                            interactionSource = interactionSource,
                            indication = null,
                            onClick = { onColorSelect(colorName) }
                        )
                        .padding(horizontal = ReflexTheme.spacing.sm),
                    horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.xs),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Box(
                        modifier = Modifier
                            .size(18.dp)
                            .clip(CircleShape)
                            .background(productColorFor(colorName))
                            .border(1.dp, Color.White.copy(alpha = 0.18f), CircleShape)
                    )
                    Text(
                        text = colorName,
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = ReflexColors.TextPrimary
                    )
                }
            }
        }

        if (selectedColor == null) {
            Row(
                modifier = Modifier
                    .offset(x = warningOffset.dp)
                    .padding(top = 4.dp),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Icon(
                    imageVector = Icons.Default.TouchApp,
                    contentDescription = null,
                    tint = ReflexColors.TextSecondary,
                    modifier = Modifier.size(13.dp)
                )
                Text(
                    "Өнгө сонгоно уу",
                    color = ReflexColors.TextSecondary,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Medium
                )
            }
        }
    }
}

private fun productColorFor(value: String): Color {
    return when (value.trim().lowercase(Locale.ROOT)) {
        "black", "хар" -> Color.Black
        "white", "цагаан" -> Color.White
        "red", "улаан" -> Color.Red
        "orange", "улбар шар" -> Color(0xFFFF9800)
        "blue", "цэнхэр" -> Color.Blue
        "navy", "хар хөх" -> Color(0xFF0A1A3D)
        "green", "ногоон" -> Color.Green
        "yellow", "шар" -> Color.Yellow
        "brown", "бор" -> Color(0xFF8B5A2B)
        "beige", "шаргал" -> Color(0xFFBDA37D)
        "gray", "grey", "саарал" -> Color.Gray
        "pink", "ягаан" -> Color(0xFFE91E63)
        "purple", "нил ягаан" -> Color(0xFF7E57C2)
        else -> ReflexColors.BackgroundSecondary
    }
}

@Composable
private fun ProductHeaderIconButton(
    icon: ImageVector,
    contentDescription: String,
    tint: Color,
    onClick: () -> Unit
) {
    val interactionSource = remember { MutableInteractionSource() }
    Box(
        modifier = Modifier
            .size(36.dp)
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                onClick = onClick
            ),
        contentAlignment = Alignment.Center
    ) {
        Icon(
            imageVector = icon,
            contentDescription = contentDescription,
            tint = tint,
            modifier = Modifier.size(18.dp)
        )
    }
}

/** Square heart marker, red when saved, matching the iOS gallery overlay. */
@Composable
private fun ProductHeaderFavoriteButton(isFavorite: Boolean, onClick: () -> Unit) {
    Box(Modifier.size(44.dp).reflexClickable(onClick = onClick)
        .semantics { contentDescription = if (isFavorite) "Хадгалснаас хасах" else "Хадгалах" },
        contentAlignment = Alignment.Center) {
        Icon(if (isFavorite) Icons.Default.Favorite else Icons.Outlined.FavoriteBorder,
            contentDescription = null, tint = Color.White,
            modifier = Modifier.size(28.dp).background(if (isFavorite) ReflexColors.BrandRed else Color.Black.copy(alpha = .38f)).padding(7.dp))
    }
}

private enum class SizeGuideKind {
    APPAREL,
    SHOES
}

private fun Product.sizeGuideKind(): SizeGuideKind? {
    if (sizes.any { it.isShoeSize } || categoryId.equals("shoes", ignoreCase = true)) {
        return SizeGuideKind.SHOES
    }
    if (sizes.any { it.isApparelSize }) {
        return SizeGuideKind.APPAREL
    }
    return null
}

@Composable
private fun SizeGuideButton(
    guideKind: SizeGuideKind,
    onClick: () -> Unit
) {
    val accessibilityLabel = if (guideKind == SizeGuideKind.SHOES) {
        "Гутлын хэмжээний заавар үзэх"
    } else {
        "Хэмжээний хүснэгт үзэх"
    }

    ProductPlainTextAction(
        onClick = onClick,
        modifier = Modifier
            .semantics { contentDescription = accessibilityLabel }
            .padding(horizontal = 0.dp, vertical = 0.dp)
    ) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(4.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Icon(
                imageVector = Icons.Default.Straighten,
                contentDescription = null,
                tint = ReflexColors.TextSecondary,
                modifier = Modifier.size(12.dp)
            )
            Text(
                if (guideKind == SizeGuideKind.SHOES) "Гутлын хэмжээ" else "Хэмжээний хүснэгт",
                fontSize = 13.sp,
                fontWeight = FontWeight.Medium,
                color = ReflexColors.TextPrimary
            )
        }
    }
}

@Composable
private fun ProductPlainTextAction(
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    onClick: () -> Unit,
    content: @Composable () -> Unit
) {
    val interactionSource = remember { MutableInteractionSource() }

    Box(
        modifier = modifier.clickable(
            interactionSource = interactionSource,
            indication = null,
            enabled = enabled,
            onClick = onClick
        ),
        contentAlignment = Alignment.Center
    ) {
        content()
    }
}

@Composable
private fun SizeGuideSheetContent(
    product: Product,
    guideKind: SizeGuideKind,
    onClose: () -> Unit
) {
    val title = if (guideKind == SizeGuideKind.SHOES) "Гутлын хэмжээ" else "Хэмжээний хүснэгт"
    val introTitle = if (guideKind == SizeGuideKind.SHOES) {
        "Гутлын хэмжээг хэрхэн сонгох вэ?"
    } else {
        "Хэрхэн хэмжих вэ?"
    }
    val introBody = if (guideKind == SizeGuideKind.SHOES) {
        "Хөлийн уртаа хэмжиж доорх хүснэгттэй харьцуулан тохирох дугаарыг сонгоно уу."
    } else {
        "Өөрийн биеийн хэмжээг зөв хэмжиж, хүснэгттэй харьцуулна уу."
    }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = ReflexTheme.spacing.screenPadding)
            .padding(bottom = 28.dp)
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(top = 8.dp, bottom = 18.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Box(modifier = Modifier.weight(1f))
            Text(
                title,
                fontSize = 16.sp,
                fontWeight = FontWeight.SemiBold,
                color = ReflexColors.TextPrimary
            )
            Box(modifier = Modifier.weight(1f), contentAlignment = Alignment.CenterEnd) {
                ProductPlainTextAction(
                    onClick = onClose,
                    modifier = Modifier.padding(horizontal = 0.dp, vertical = 0.dp)
                ) {
                    Text("Хаах", fontSize = 14.sp, fontWeight = FontWeight.Medium, color = ReflexColors.TextSecondary)
                }
            }
        }

        Text(
            introTitle,
            fontFamily = PlayfairDisplay,
            fontSize = 20.sp,
            fontWeight = FontWeight.Medium,
            color = ReflexColors.TextPrimary
        )
        Spacer(Modifier.height(8.dp))
        Text(
            introBody,
            fontSize = 14.sp,
            color = ReflexColors.TextSecondary
        )

        Spacer(Modifier.height(20.dp))
        if (guideKind == SizeGuideKind.SHOES) {
            ShoeMeasurementInstructions()
        } else {
            ApparelMeasurementInstructions()
        }

        Spacer(Modifier.height(22.dp))
        HorizontalDivider(thickness = 0.5.dp, color = ReflexColors.ReflexLightGray)
        Spacer(Modifier.height(22.dp))

        if (guideKind == SizeGuideKind.SHOES) {
            ShoeSizeChartTable(product.sizes)
        } else {
            ApparelSizeChartTable(product.sizes)
        }

        Spacer(Modifier.height(22.dp))
        SizeGuideTips(guideKind = guideKind)
    }
}

@Composable
private fun ApparelMeasurementInstructions() {
    Column(verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.md)) {
        MeasurementRow(
            icon = Icons.Default.Straighten,
            title = "Цээж",
            description = "Цээжний хамгийн өргөн хэсгээр хэмжинэ"
        )
        MeasurementRow(
            icon = Icons.Default.Straighten,
            title = "Бэл",
            description = "Бэлний хамгийн нарийн хэсгээр хэмжинэ"
        )
        MeasurementRow(
            icon = Icons.Default.Straighten,
            title = "Ташаа",
            description = "Ташааны хамгийн өргөн хэсгээр хэмжинэ"
        )
    }
}

@Composable
private fun ShoeMeasurementInstructions() {
    Column(verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.md)) {
        MeasurementRow(
            icon = Icons.Default.SquareFoot,
            title = "Хөлөө тэгш тавих",
            description = "Зогсоо байрлалд цаасан дээр хөлөө бүтнээр нь тавина"
        )
        MeasurementRow(
            icon = Icons.Default.Edit,
            title = "Уртыг тэмдэглэх",
            description = "Өсгийн ар болон хамгийн урт хурууны үзүүрийг тэмдэглэнэ"
        )
        MeasurementRow(
            icon = Icons.Default.Straighten,
            title = "См-ээр хэмжих",
            description = "Хоёр тэмдэгтийн хоорондох зайг хэмжээд хүснэгттэй тулгана"
        )
    }
}

@Composable
private fun MeasurementRow(
    icon: ImageVector,
    title: String,
    description: String
) {
    Row(
        horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.md),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(
            modifier = Modifier
                .size(44.dp)
                .clip(CircleShape)
                .background(ReflexColors.Surface),
            contentAlignment = Alignment.Center
        ) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                tint = ReflexColors.TextSecondary,
                modifier = Modifier.size(18.dp)
            )
        }
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = ReflexColors.TextPrimary)
            Text(description, fontSize = 13.sp, color = ReflexColors.TextSecondary)
        }
    }
}

private data class ApparelSizeRow(
    val size: ProductSize,
    val chest: String,
    val waist: String,
    val hip: String
)

private data class ShoeSizeRow(
    val size: ProductSize,
    val footLength: String,
    val usWomen: String
)

@Composable
private fun ApparelSizeChartTable(sizes: List<ProductSize>) {
    val allRows = listOf(
        ApparelSizeRow(ProductSize.XS, "82-86", "62-66", "86-90"),
        ApparelSizeRow(ProductSize.S, "86-90", "66-70", "90-94"),
        ApparelSizeRow(ProductSize.M, "90-94", "70-74", "94-98"),
        ApparelSizeRow(ProductSize.L, "94-98", "74-78", "98-102"),
        ApparelSizeRow(ProductSize.XL, "98-102", "78-82", "102-106"),
        ApparelSizeRow(ProductSize.XXL, "102-108", "82-88", "106-112"),
        ApparelSizeRow(ProductSize.XXXL, "108-114", "88-94", "112-118"),
        ApparelSizeRow(ProductSize.XXXXL, "114-120", "94-100", "118-124")
    )
    val rows = allRows.filteredForSizes(sizes.filter { it.isApparelSize })

    SizeChartContainer {
        SizeChartRow(isHeader = true, cells = listOf("Хэмжээ", "Цээж (см)", "Бэл (см)", "Ташаа (см)"))
        rows.forEach { row ->
            SizeChartRow(
                sizeColumn = row.size.displayName,
                cells = listOf(row.size.displayName, row.chest, row.waist, row.hip)
            )
        }
    }
}

@Composable
private fun ShoeSizeChartTable(sizes: List<ProductSize>) {
    val allRows = listOf(
        ShoeSizeRow(ProductSize.SIZE_35, "22.5", "5"),
        ShoeSizeRow(ProductSize.SIZE_36, "23.0", "5.5"),
        ShoeSizeRow(ProductSize.SIZE_37, "23.5", "6.5"),
        ShoeSizeRow(ProductSize.SIZE_38, "24.0", "7"),
        ShoeSizeRow(ProductSize.SIZE_39, "24.5", "8"),
        ShoeSizeRow(ProductSize.SIZE_40, "25.0", "8.5"),
        ShoeSizeRow(ProductSize.SIZE_41, "25.5", "9.5"),
        ShoeSizeRow(ProductSize.SIZE_42, "26.0", "10"),
        ShoeSizeRow(ProductSize.SIZE_43, "26.5", "11"),
        ShoeSizeRow(ProductSize.SIZE_44, "27.0", "11.5"),
        ShoeSizeRow(ProductSize.SIZE_45, "27.5", "12.5"),
        ShoeSizeRow(ProductSize.SIZE_46, "28.0", "13")
    )
    val rows = allRows.filteredForSizes(sizes.filter { it.isShoeSize })

    SizeChartContainer {
        SizeChartRow(isHeader = true, cells = listOf("EU", "Хөлийн урт (см)", "US эмэгтэй"))
        rows.forEach { row ->
            SizeChartRow(
                sizeColumn = row.size.displayName,
                cells = listOf(row.size.displayName, row.footLength, row.usWomen)
            )
        }
    }
}

private fun <T> List<T>.filteredForSizes(sizes: List<ProductSize>): List<T> {
    if (sizes.isEmpty()) return this
    val allowed = sizes.toSet()
    return filter { row ->
        when (row) {
            is ApparelSizeRow -> allowed.contains(row.size)
            is ShoeSizeRow -> allowed.contains(row.size)
            else -> true
        }
    }
}

@Composable
private fun SizeChartContainer(content: @Composable () -> Unit) {
    Column(
        modifier = Modifier
            .clip(RoundedCornerShape(ReflexTheme.cornerRadius.medium))
            .border(1.dp, ReflexColors.ReflexLightGray, RoundedCornerShape(ReflexTheme.cornerRadius.medium))
    ) {
        content()
    }
}

@Composable
private fun SizeChartRow(
    cells: List<String>,
    isHeader: Boolean = false,
    sizeColumn: String? = null
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .background(if (isHeader) ReflexColors.Surface else Color.Transparent)
    ) {
        cells.forEach { cell ->
            val isSizeColumn = !isHeader && cell == sizeColumn
            Box(
                modifier = Modifier
                    .weight(1f)
                    .background(if (isSizeColumn) ReflexColors.BackgroundSecondary.copy(alpha = 0.5f) else Color.Transparent)
                    .padding(vertical = ReflexTheme.spacing.sm, horizontal = 4.dp),
                contentAlignment = Alignment.Center
            ) {
                Text(
                    cell,
                    fontSize = if (isHeader) 12.sp else 14.sp,
                    fontWeight = if (isHeader || isSizeColumn) FontWeight.SemiBold else FontWeight.Normal,
                    color = if (isHeader) ReflexColors.TextSecondary else ReflexColors.TextPrimary
                )
            }
        }
    }
    if (!isHeader) {
        HorizontalDivider(thickness = 0.5.dp, color = ReflexColors.ReflexLightGray)
    }
}

@Composable
private fun SizeGuideTips(guideKind: SizeGuideKind) {
    val tips = if (guideKind == SizeGuideKind.SHOES) {
        listOf(
            "Өдрийн төгсгөлд хэмжвэл хөлийн бодит хэмжээнд илүү ойр байдаг",
            "Зузаан оймстой өмсөх бол 0.5 см илүү зайтай хэмжээг сонгоно уу",
            "Тухайн загварт зөвхөн бүтээгдэхүүн дээр харагдаж буй size-ууд зарагдана"
        )
    } else {
        listOf(
            "Хоёр хэмжээний завсар байвал сул өмсөх бол том хэмжээг сонгоно уу",
            "Материалын суналт, эсгүүрээс шалтгаалан бага зэрэг зөрүү гарч болно",
            "Загвар бүрийн available size зөвхөн тухайн бүтээгдэхүүн дээр харагдана"
        )
    }

    Column(
        modifier = Modifier
            .clip(RoundedCornerShape(ReflexTheme.cornerRadius.medium))
            .background(ReflexColors.BackgroundSecondary)
            .padding(ReflexTheme.spacing.md)
    ) {
        Text(
            "Зөвлөмж",
            fontFamily = PlayfairDisplay,
            fontSize = 18.sp,
            fontWeight = FontWeight.Medium,
            color = ReflexColors.TextPrimary
        )
        Spacer(Modifier.height(ReflexTheme.spacing.md))
        Column(verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.sm)) {
            tips.forEach { tip ->
                Row(
                    horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.sm),
                    verticalAlignment = Alignment.Top
                ) {
                    Icon(
                        imageVector = Icons.Default.CheckCircle,
                        contentDescription = null,
                        tint = ReflexColors.Success,
                        modifier = Modifier.size(16.dp)
                    )
                    Text(tip, fontSize = 14.sp, color = ReflexColors.TextSecondary)
                }
            }
        }
    }
}

@Composable
private fun DetailChromeButton(
    icon: ImageVector,
    contentDescription: String,
    tint: Color = ReflexColors.TextPrimary,
    onClick: () -> Unit
) {
    val interactionSource = remember { MutableInteractionSource() }
    val isPressed by interactionSource.collectIsPressedAsState()
    val buttonScale by animateFloatAsState(
        targetValue = if (isPressed) 0.9f else 1f,
        label = "detailChromeButtonScale"
    )

    // Floats over the photo gallery: flat scrim circle with a light icon.
    Box(
        modifier = Modifier
            .size(40.dp)
            .scale(buttonScale)
            .clip(CircleShape)
            .background(Color.Black.copy(alpha = 0.45f))
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                onClick = onClick
            ),
        contentAlignment = Alignment.Center
    ) {
        Icon(
            imageVector = icon,
            contentDescription = contentDescription,
            tint = tint,
            modifier = Modifier.size(14.dp)
        )
    }
}

private fun shareProduct(context: Context, productUrl: String) {
    val intent = Intent(Intent.ACTION_SEND).apply {
        type = "text/plain"
        putExtra(Intent.EXTRA_TEXT, productUrl)
    }
    context.startActivity(Intent.createChooser(intent, "Хуваалцах"))
}

@Composable
internal fun CollapsibleDetailSection(
    title: String,
    summary: String,
    expanded: Boolean,
    onExpandedChange: (Boolean) -> Unit,
    headerTag: String,
    contentTag: String,
    content: @Composable () -> Unit
) {
    val haptic = LocalHapticFeedback.current

    // Flat v2 surface: hairline stroke, no rounded card chrome.
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(ReflexColors.Surface)
            .border(0.75.dp, ReflexColors.Hairline)
            .padding(ReflexTheme.spacing.md),
        verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.md)
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .testTag(headerTag)
                .reflexClickable { onExpandedChange(!expanded) },
            verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.xs)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    text = title,
                    fontWeight = FontWeight.Medium,
                    fontSize = 12.sp,
                    letterSpacing = 2.sp,
                    color = ReflexColors.TextSecondary
                )
                Spacer(Modifier.weight(1f))
                Icon(
                    imageVector = Icons.Default.KeyboardArrowDown,
                    contentDescription = null,
                    tint = ReflexColors.TextSecondary,
                    modifier = Modifier
                        .size(12.dp)
                        .rotate(if (expanded) 180f else 0f)
                )
            }
            Text(
                text = summary,
                color = ReflexColors.TextSecondary,
                fontSize = 13.sp,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis
            )
        }

        AnimatedVisibility(
            visible = expanded,
            enter = expandVertically() + fadeIn(),
            exit = shrinkVertically() + fadeOut(),
            modifier = Modifier.testTag(contentTag)
        ) {
            Column {
                content()
            }
        }
    }
}

@Composable
internal fun RecommendationsCollapsibleSection(
    recommendations: List<Product>,
    expanded: Boolean,
    onExpandedChange: (Boolean) -> Unit,
    onProductClick: (String) -> Unit
) {
    if (recommendations.isEmpty()) return

    Spacer(Modifier.height(20.dp))
    CollapsibleDetailSection(
        title = "ТӨСТЭЙ БАРАА",
        summary = "${recommendations.size} төстэй бүтээгдэхүүн",
        expanded = expanded,
        onExpandedChange = onExpandedChange,
        headerTag = ProductDetailTestTags.RECOMMENDATIONS_HEADER,
        contentTag = ProductDetailTestTags.RECOMMENDATIONS_CONTENT
    ) {
        LazyRow(
            horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.sm)
        ) {
            items(recommendations) { rec ->
                RecommendationCard(
                    product = rec,
                    onClick = { onProductClick(rec.id) }
                )
            }
        }
    }
}

@Composable
private fun RecommendationCard(
    product: Product,
    onClick: () -> Unit
) {
    val interactionSource = remember { MutableInteractionSource() }
    val isPressed by interactionSource.collectIsPressedAsState()
    val cardScale by animateFloatAsState(
        targetValue = if (isPressed) 0.97f else 1f,
        label = "recommendationCardScale"
    )

    Column(
        modifier = Modifier
            .width(120.dp)
            .scale(cardScale)
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                onClick = onClick
            ),
        verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.xs)
    ) {
        CachedImage(
            url = product.primaryImage?.let { it.thumbnailUrl ?: it.url },
            contentDescription = null,
            targetSizePx = ThumbnailSizePx,
            modifier = Modifier
                .width(120.dp)
                .height(150.dp)
                .border(0.75.dp, ReflexColors.Hairline)
        )

        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                text = product.name,
                fontSize = 13.sp,
                fontWeight = FontWeight.Medium,
                color = ReflexColors.TextPrimary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            Text(
                text = if (product.hasDiscount) product.displaySalePrice.orEmpty() else product.displayPrice,
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold,
                color = ReflexColors.TextPrimary,
                maxLines = 1
            )
        }
    }
}

private fun summarizeDescription(description: String): String {
    if (description.isBlank()) return "Дэлгэрэнгүй мэдээлэл үзэх"
    val compact = description.replace("\\s+".toRegex(), " ").trim()
    val firstPunctuationIndex = compact.indexOfFirst { it == '.' || it == '!' || it == '?' }
    if (firstPunctuationIndex >= 0) {
        val firstSentence = compact.take(firstPunctuationIndex + 1).trim()
        return if (firstSentence.length > 90) "${firstSentence.take(90)}..." else firstSentence
    }
    return if (compact.length > 90) "${compact.take(90)}..." else compact
}

@Composable
internal fun ReviewSection(
    uiState: ProductDetailUiState,
    showHeader: Boolean = true,
    onWriteReview: () -> Unit
) {
    Column(verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.md)) {
        if (showHeader) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    text = "ҮНЭЛГЭЭ & СЭТГЭГДЭЛ",
                    fontWeight = FontWeight.Medium,
                    fontSize = 12.sp,
                    letterSpacing = 2.sp,
                    color = ReflexColors.TextSecondary
                )
                Spacer(Modifier.weight(1f))
                if (uiState.isAuthenticated && !uiState.hasReviewed) {
                    WriteReviewTextAction(onClick = onWriteReview)
                }
            }
        }

        if (!showHeader && uiState.isAuthenticated && !uiState.hasReviewed) {
            Row(modifier = Modifier.fillMaxWidth()) {
                Spacer(Modifier.weight(1f))
                WriteReviewTextAction(onClick = onWriteReview)
            }
        }

        if (uiState.isReviewLoading) {
            ReviewsLoadingSkeleton()
            return
        }

        if (uiState.reviewStats.totalReviews == 0) {
            NoReviewsPanel(
                isAuthenticated = uiState.isAuthenticated,
                onWriteReview = onWriteReview
            )
            return
        }

        RatingSummaryCard(uiState = uiState)

        uiState.reviews.take(3).forEach { review ->
            ReviewCard(review = review)
        }

        if (uiState.reviews.size > 3) {
            ProductPlainTextAction(
                onClick = {},
                modifier = Modifier.padding(horizontal = 0.dp)
            ) {
                Text(
                    text = "Бүх сэтгэгдэл үзэх (${uiState.reviews.size})",
                    color = ReflexColors.TextPrimary,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Medium
                )
            }
        }
    }
}

@Composable
private fun WriteReviewTextAction(onClick: () -> Unit) {
    ProductPlainTextAction(
        onClick = onClick,
        modifier = Modifier.padding(horizontal = 0.dp)
    ) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(4.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Icon(
                imageVector = Icons.Default.Edit,
                contentDescription = null,
                tint = ReflexColors.TextPrimary,
                modifier = Modifier.size(12.dp)
            )
            Text(
                text = "Сэтгэгдэл бичих",
                color = ReflexColors.TextPrimary,
                fontSize = 12.sp,
                fontWeight = FontWeight.Medium
            )
        }
    }
}

@Composable
private fun ReviewsLoadingSkeleton() {
    ProductSecondarySurface {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(ReflexTheme.spacing.md),
            horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.lg),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.xs)) {
                SkeletonBlock(width = 60.dp, height = 40.dp)
                SkeletonBlock(width = 80.dp, height = 14.dp)
            }
            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                repeat(5) {
                    SkeletonBlock(width = 160.dp, height = 6.dp)
                }
            }
        }
    }
}

@Composable
private fun SkeletonBlock(width: androidx.compose.ui.unit.Dp, height: androidx.compose.ui.unit.Dp) {
    Box(
        modifier = Modifier
            .width(width)
            .height(height)
            .clip(RoundedCornerShape(4.dp))
            .background(ReflexColors.ReflexLightGray)
    )
}

@Composable
private fun NoReviewsPanel(
    isAuthenticated: Boolean,
    onWriteReview: () -> Unit
) {
    ProductSecondarySurface {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(vertical = ReflexTheme.spacing.lg, horizontal = ReflexTheme.spacing.md),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.sm)
        ) {
            Box(contentAlignment = Alignment.Center) {
                Icon(
                    imageVector = Icons.Default.ChatBubbleOutline,
                    contentDescription = null,
                    tint = ReflexColors.ReflexGray,
                    modifier = Modifier.size(40.dp)
                )
                Text(
                    text = "★",
                    color = ReflexColors.ReflexGray,
                    fontSize = 13.sp,
                    modifier = Modifier.offset(y = (-2).dp)
                )
            }
            Text(
                text = "Сэтгэгдэл байхгүй байна",
                fontSize = 14.sp,
                fontWeight = FontWeight.Medium,
                color = ReflexColors.TextPrimary
            )
            if (isAuthenticated) {
                ProductPlainTextAction(onClick = onWriteReview) {
                    Text(
                        text = "Эхний сэтгэгдэл бичих",
                        color = ReflexColors.TextPrimary,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Medium
                    )
                }
            }
        }
    }
}

@Composable
private fun RatingSummaryCard(uiState: ProductDetailUiState) {
    ProductSecondarySurface {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(ReflexTheme.spacing.md),
            horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.lg),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.xxs)
            ) {
                Text(
                    text = String.format(Locale.US, "%.1f", uiState.reviewStats.averageRating),
                    fontSize = 36.sp,
                    fontWeight = FontWeight.Medium,
                    color = ReflexColors.TextPrimary
                )
                ReviewStars(rating = uiState.reviewStats.averageRating.roundToInt().coerceIn(0, 5), size = 14)
                Text(
                    text = "${uiState.reviewStats.totalReviews} сэтгэгдэл",
                    color = ReflexColors.TextSecondary,
                    fontSize = 12.sp
                )
            }

            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(4.dp)
            ) {
                (5 downTo 1).forEach { star ->
                    RatingDistributionRow(
                        star = star,
                        count = uiState.reviewStats.ratingDistribution[star] ?: 0,
                        total = uiState.reviewStats.totalReviews
                    )
                }
            }
        }
    }
}

@Composable
private fun RatingDistributionRow(
    star: Int,
    count: Int,
    total: Int
) {
    val fraction = if (total > 0) count.toFloat() / total.toFloat() else 0f
    Row(
        horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.xs),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            text = star.toString(),
            fontSize = 12.sp,
            color = ReflexColors.TextSecondary,
            modifier = Modifier.width(12.dp)
        )
        Icon(
            imageVector = Icons.Default.Star,
            contentDescription = null,
            tint = Color(0xFFFFC107),
            modifier = Modifier.size(10.dp)
        )
        Box(
            modifier = Modifier
                .weight(1f)
                .height(6.dp)
                .clip(RoundedCornerShape(2.dp))
                .background(ReflexColors.ReflexLightGray)
        ) {
            Box(
                modifier = Modifier
                    .fillMaxWidth(fraction.coerceIn(0f, 1f))
                    .height(6.dp)
                    .background(ReflexColors.TextPrimary)
            )
        }
        Text(
            text = count.toString(),
            fontSize = 11.sp,
            color = ReflexColors.TextSecondary,
            modifier = Modifier.width(24.dp)
        )
    }
}

@Composable
private fun ReviewCard(review: ProductReview) {
    ProductSecondarySurface {
        Column(
            modifier = Modifier.padding(ReflexTheme.spacing.md),
            verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.sm)
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(
                    modifier = Modifier
                        .size(36.dp)
                        .clip(CircleShape)
                        .background(ReflexColors.Hairline),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = review.userName.take(1),
                        color = ReflexColors.TextPrimary,
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                }
                Spacer(Modifier.width(ReflexTheme.spacing.sm))
                Column(modifier = Modifier.weight(1f)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            text = review.userName,
                            fontSize = 14.sp,
                            fontWeight = FontWeight.Medium,
                            color = ReflexColors.TextPrimary
                        )
                        if (review.isVerifiedPurchase) {
                            Spacer(Modifier.width(ReflexTheme.spacing.xs))
                            Row(
                                horizontalArrangement = Arrangement.spacedBy(2.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Icon(
                                    imageVector = Icons.Default.Verified,
                                    contentDescription = null,
                                    tint = ReflexColors.Success,
                                    modifier = Modifier.size(10.dp)
                                )
                                Text(
                                    "Баталгаажсан",
                                    color = ReflexColors.Success,
                                    fontSize = 10.sp,
                                    fontWeight = FontWeight.Medium
                                )
                            }
                        }
                    }
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.xs),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        ReviewStars(rating = review.rating, size = 10)
                        Text(
                            text = formatReviewDate(review.createdAt),
                            color = ReflexColors.TextSecondary,
                            fontSize = 11.sp
                        )
                    }
                }
            }
            review.title?.let {
                Text(
                    text = it,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = ReflexColors.TextPrimary
                )
            }
            review.comment?.let {
                Text(
                    text = it,
                    fontSize = 13.sp,
                    color = ReflexColors.TextSecondary
                )
            }
        }
    }
}

@Composable
private fun ProductSecondarySurface(
    modifier: Modifier = Modifier,
    content: @Composable () -> Unit
) {
    // Flat v2 surface: hairline stroke, no rounded card chrome.
    Box(
        modifier = modifier
            .fillMaxWidth()
            .background(ReflexColors.Surface)
            .border(0.75.dp, ReflexColors.Hairline)
    ) {
        content()
    }
}

@Composable
private fun ReviewStars(rating: Int, size: Int = 12) {
    Row(horizontalArrangement = Arrangement.spacedBy(2.dp)) {
        repeat(5) { index ->
            Icon(
                imageVector = if (index < rating) Icons.Default.Star else Icons.Outlined.StarBorder,
                contentDescription = null,
                tint = if (index < rating) Color(0xFFFFC107) else ReflexColors.ReflexGray,
                modifier = Modifier.size(size.dp)
            )
        }
    }
}

@Composable
internal fun WriteReviewSheetContent(
    rating: Int,
    onRatingChange: (Int) -> Unit,
    title: String,
    onTitleChange: (String) -> Unit,
    comment: String,
    onCommentChange: (String) -> Unit,
    isSubmitting: Boolean,
    isVerifiedPurchase: Boolean,
    onDismiss: () -> Unit,
    onSubmit: () -> Unit
) {
    val haptic = LocalHapticFeedback.current

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = ReflexTheme.spacing.screenPadding)
            .padding(top = ReflexTheme.spacing.md, bottom = ReflexTheme.spacing.lg)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Box(modifier = Modifier.weight(1f), contentAlignment = Alignment.CenterStart) {
                ProductPlainTextAction(onClick = onDismiss) {
                    Text("Болих", color = ReflexColors.TextSecondary)
                }
            }
            Text(
                text = "Сэтгэгдэл бичих",
                fontSize = 16.sp,
                fontWeight = FontWeight.SemiBold,
                color = ReflexColors.TextPrimary
            )
            Box(modifier = Modifier.weight(1f), contentAlignment = Alignment.CenterEnd) {
                ProductPlainTextAction(
                    onClick = onSubmit,
                    enabled = rating > 0 && !isSubmitting
                ) {
                    if (isSubmitting) {
                        ReflexLoadingSpinner(spinnerSize = 18.dp)
                    } else {
                        Text(
                            "Илгээх",
                            color = if (rating > 0) ReflexColors.TextPrimary else ReflexColors.TextSecondary,
                            fontWeight = FontWeight.SemiBold
                        )
                    }
                }
            }
        }
        Spacer(Modifier.height(ReflexTheme.spacing.lg))
        Text(
            text = "Бүтээгдэхүүнийг үнэлнэ үү",
            fontSize = 14.sp,
            fontWeight = FontWeight.Medium,
            color = ReflexColors.TextPrimary,
            modifier = Modifier.align(Alignment.CenterHorizontally)
        )
        Spacer(Modifier.height(12.dp))
        Row(
            horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.sm),
            modifier = Modifier.align(Alignment.CenterHorizontally)
        ) {
            (1..5).forEach { star ->
                val interactionSource = remember { MutableInteractionSource() }
                val starScale by animateFloatAsState(
                    targetValue = if (star <= rating) 1.1f else 1f,
                    label = "writeReviewStarScale"
                )
                Icon(
                    imageVector = if (star <= rating) Icons.Default.Star else Icons.Outlined.StarBorder,
                    contentDescription = null,
                    tint = if (star <= rating) Color(0xFFFFC107) else ReflexColors.ReflexGray,
                    modifier = Modifier
                        .size(36.dp)
                        .scale(starScale)
                        .clickable(
                            interactionSource = interactionSource,
                            indication = null
                        ) {
                            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            onRatingChange(star)
                        }
                )
            }
        }

        Spacer(Modifier.height(ReflexTheme.spacing.lg))
        ReviewInputField(
            label = "Гарчиг (заавал биш)",
            value = title,
            onValueChange = onTitleChange,
            placeholder = "Товч дүгнэлт...",
            keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences),
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        Spacer(Modifier.height(16.dp))
        ReviewInputField(
            label = "Сэтгэгдэл (заавал биш)",
            value = comment,
            onValueChange = onCommentChange,
            placeholder = "",
            keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences),
            singleLine = false,
            modifier = Modifier.fillMaxWidth()
        )
        Text(
            text = "${comment.length}/500",
            fontSize = 11.sp,
            color = ReflexColors.TextSecondary,
            modifier = Modifier.align(Alignment.End)
        )
        if (isVerifiedPurchase) {
            Spacer(Modifier.height(ReflexTheme.spacing.lg))
            Row(
                modifier = Modifier
                    .clip(RoundedCornerShape(ReflexTheme.cornerRadius.small))
                    .background(ReflexColors.Success.copy(alpha = 0.12f))
                    .padding(ReflexTheme.spacing.sm),
                horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.xs),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Icon(
                    imageVector = Icons.Default.Verified,
                    contentDescription = null,
                    tint = ReflexColors.Success,
                    modifier = Modifier.size(18.dp)
                )
                Text(
                    text = "Баталгаажсан худалдан авалт",
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Medium,
                    color = ReflexColors.Success
                )
            }
        }
        Spacer(Modifier.height(80.dp))
    }
}

@Composable
private fun ReviewInputField(
    label: String,
    value: String,
    onValueChange: (String) -> Unit,
    placeholder: String,
    keyboardOptions: KeyboardOptions,
    singleLine: Boolean,
    modifier: Modifier = Modifier
) {
    Column(modifier = modifier) {
        Text(
            text = label,
            fontSize = 12.sp,
            fontWeight = FontWeight.Medium,
            color = ReflexColors.TextSecondary,
            letterSpacing = 1.sp
        )
        Spacer(Modifier.height(6.dp))
        BasicTextField(
            value = value,
            onValueChange = onValueChange,
            singleLine = singleLine,
            keyboardOptions = keyboardOptions,
            textStyle = TextStyle(
                fontSize = 14.sp,
                color = ReflexColors.TextPrimary
            ),
            cursorBrush = SolidColor(ReflexColors.TextPrimary),
            modifier = if (singleLine) {
                Modifier.fillMaxWidth()
            } else {
                Modifier
                    .fillMaxWidth()
                    .height(100.dp)
            },
            decorationBox = { innerTextField ->
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(ReflexTheme.cornerRadius.medium))
                        .background(ReflexColors.BackgroundSecondary)
                        .padding(if (singleLine) ReflexTheme.spacing.md else ReflexTheme.spacing.sm),
                    contentAlignment = Alignment.TopStart
                ) {
                    if (value.isEmpty() && placeholder.isNotEmpty()) {
                        Text(
                            text = placeholder,
                            fontSize = 14.sp,
                            color = ReflexColors.TextSecondary
                        )
                    }
                    innerTextField()
                }
            }
        )
    }
}

private fun formatReviewDate(createdAt: Long): String {
    val formatter = SimpleDateFormat("yyyy.MM.dd", Locale.US)
    return formatter.format(Date(createdAt))
}
