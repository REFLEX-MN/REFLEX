package mn.reflex.feature.home

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.ui.platform.testTag
import androidx.lifecycle.compose.LifecycleResumeEffect
import mn.reflex.core.designsystem.component.ReflexToastHost
import mn.reflex.core.designsystem.component.ReflexToastMessage
import mn.reflex.core.designsystem.component.ReflexToastType
import mn.reflex.core.domain.model.Category
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import mn.reflex.core.designsystem.component.CachedImage
import mn.reflex.core.designsystem.component.ReflexVideoSurface
import mn.reflex.core.designsystem.component.prefetchImages
import mn.reflex.core.designsystem.component.reflexClickable
import mn.reflex.core.designsystem.theme.ReflexColors
import mn.reflex.core.designsystem.theme.ReflexGradients
import mn.reflex.core.designsystem.theme.ReflexTheme
import mn.reflex.core.domain.model.HomeCampaign
import mn.reflex.core.domain.model.HomeTakeover
import mn.reflex.core.domain.model.Product

/**
 * A1 "Marketplace classic" home (iOS #41): sticky search and category tabs,
 * then on Бүгд the promo strip, state cards, round category icons, coupon
 * cards, flash sale and campaign cover, then the endless feed.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun HomeScreen(
    viewModel: HomeViewModel,
    onProductClick: (String) -> Unit,
    onOrderClick: (String) -> Unit,
    onSearchClick: () -> Unit,
    onOpenDeepLink: (String) -> Unit,
    onCategoryClick: (id: String, title: String) -> Unit = { _, _ -> },
    onSignIn: () -> Unit = {}
) {
    val uiState by viewModel.uiState.collectAsState()
    val imagePrefetch by viewModel.imagePrefetch.collectAsState()
    val context = LocalContext.current
    var quickAddProduct by remember { mutableStateOf<Product?>(null) }
    var toast by remember { mutableStateOf<ReflexToastMessage?>(null) }
    LaunchedEffect(Unit) { viewModel.trackHomeAppeared() }
    LifecycleResumeEffect(Unit) {
        viewModel.onResume()
        onPauseOrDispose { }
    }
    LaunchedEffect(Unit) {
        viewModel.events.collect { event ->
            when (event) {
                HomeEvent.SignIn -> onSignIn()
                is HomeEvent.Toast -> toast = ReflexToastMessage(event.message,
                    if (event.success) ReflexToastType.Success else ReflexToastType.Error)
            }
        }
    }
    // Warm rail thumbnails and covers as soon as home data lands, like iOS.
    LaunchedEffect(imagePrefetch) {
        val prefetch = imagePrefetch ?: return@LaunchedEffect
        withContext(Dispatchers.Default) { prefetchImages(context, prefetch.thumbnails, prefetch.covers) }
    }
    BoxWithConstraints(Modifier.fillMaxSize().background(ReflexColors.BackgroundPrimary)) {
        val viewportHeight = maxHeight
        val columns = feedColumns(maxWidth)
        LazyColumn(modifier = Modifier.fillMaxSize().testTag("home-list")) {
            stickyHeader {
                HomeSearchHeader(uiState.categoryTabs, uiState.selectedTabId, viewModel::selectTab, onSearchClick)
            }
            if (uiState.selectedTabId == Category.ALL_ID) {
                item { HomePromoStrip(uiState.deliveryFee, uiState.couponNote); HomeGap() }
                // Your state when it exists: live stream, event, order, restock.
                uiState.live?.let { live ->
                    item { HomeLiveRow(live) { onOpenDeepLink(live.url) } }
                }
                uiState.takeover?.let { takeover ->
                    item { TakeoverCover(takeover, onOpenDeepLink, viewportHeight * .72f) }
                }
                uiState.activeOrder?.let { order ->
                    item {
                        HomeStatusCard("Захиалга #${order.shortId}", order.statusLine, { LiveDot() }) {
                            onOrderClick(order.orderId)
                        }
                    }
                }
                uiState.restock?.let { restock ->
                    item {
                        HomeStatusCard("${restock.productName} · ${restock.sizeLabel}",
                            "Захиалсан размер нөөцөд орлоо", { HomeTagBadge("Ирлээ") }) { onProductClick(restock.productId) }
                    }
                }
                if (uiState.categoryCircles.isNotEmpty()) {
                    item { HomeCategoryCircles(uiState.categoryCircles) { onCategoryClick(it.id, it.name) }; HomeGap() }
                }
                if (uiState.coupons.isNotEmpty()) {
                    item { HomeCouponCards(uiState.coupons, viewModel::claimCoupon); HomeGap() }
                }
                uiState.flashEndsAtMillis?.let { endsAt ->
                    item { HomeGap(4.dp); FlashSaleRail(uiState.flashProducts, endsAt, onProductClick); HomeGap() }
                }
                uiState.campaign?.let { campaign ->
                    item { HomeGap(4.dp); CampaignCover(campaign, onOpenDeepLink, (viewportHeight * .6f).coerceAtMost(307.dp)); HomeGap() }
                }
            }
            item { HomeGap(4.dp); HomeBlockTitle("ТАНД ЗОРИУЛСАН"); HomeGap(9.dp) }
            val rows = uiState.feed.chunked(columns)
            itemsIndexed(rows, key = { _, row -> "feed-" + row.first().id }) { index, row ->
                Row(Modifier.fillMaxWidth().padding(horizontal = 10.dp), horizontalArrangement = Arrangement.spacedBy(7.dp)) {
                    row.forEach { product ->
                        FeedProductCard(
                            product = product,
                            isFavorite = product.id in uiState.favoriteIds,
                            onClick = { onProductClick(product.id) },
                            onToggleFavorite = { viewModel.toggleFavorite(product.id) },
                            onQuickAdd = { quickAddProduct = product },
                            modifier = Modifier.weight(1f)
                        )
                    }
                    repeat(columns - row.size) { Spacer(Modifier.weight(1f)) }
                }
                // Endless feed: the last row asks for the next page.
                if (index == rows.lastIndex) LaunchedEffect(uiState.feed.size) { viewModel.loadMoreFeed() }
            }
            item { Spacer(Modifier.navigationBarsPadding().height(85.dp)) }
        }
        ReflexToastHost(toast, onDismiss = { toast = null },
            modifier = Modifier.align(Alignment.TopCenter).statusBarsPadding().padding(top = 8.dp))
    }
    quickAddProduct?.let { product ->
        QuickAddSheet(product, onDismiss = { quickAddProduct = null }) { size, color ->
            viewModel.quickAdd(product, size, color)
            quickAddProduct = null
        }
    }
}

@Composable
private fun HomeGap(height: Dp = 14.dp) = Spacer(Modifier.height(height))

/** Compact hairline card for the active order / restock states. */
@Composable
private fun HomeStatusCard(
    title: String,
    statusLine: String,
    trailing: @Composable () -> Unit,
    onClick: () -> Unit
) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(
                horizontal = ReflexTheme.spacing.screenPadding,
                vertical = ReflexTheme.spacing.xs
            )
            .border(1.dp, ReflexColors.Hairline)
            .reflexClickable(onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 11.dp)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                text = title,
                fontSize = 13.sp,
                fontWeight = FontWeight.Bold,
                color = ReflexColors.TextPrimary,
                modifier = Modifier.weight(1f, fill = false)
            )
            trailing()
        }
        Spacer(Modifier.height(2.dp))
        Text(
            text = statusLine,
            fontSize = 11.sp,
            color = ReflexColors.TextSecondary
        )
    }
}

/** The live order dot: one of the few sanctioned uses of brand red. */
@Composable
private fun LiveDot() {
    Box(
        modifier = Modifier
            .size(8.dp)
            .clip(CircleShape)
            .background(ReflexColors.BrandRed)
    )
}

/**
 * Small brand-red tag, like iOS HomeTagBadge: "Ирлээ" on the restock card,
 * "ШИНЭ" on the campaign kicker, "EVENT" on the takeover.
 */
@Composable
private fun HomeTagBadge(text: String) {
    Text(
        text = text,
        fontSize = 9.sp,
        fontWeight = FontWeight.Bold,
        letterSpacing = 0.5.sp,
        color = ReflexColors.TextPrimary,
        modifier = Modifier
            .background(ReflexColors.BrandRed)
            .padding(horizontal = 5.dp, vertical = 2.dp)
    )
}

/** Campaign cover block: image + kicker + black title + underlined "Үзэх". */
@Composable
private fun CampaignCover(
    campaign: HomeCampaign,
    onOpenDeepLink: (String) -> Unit,
    coverHeight: Dp
) {
    val deepLink = campaign.deepLink

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .height(coverHeight)
            .then(
                if (deepLink != null) Modifier.reflexClickable { onOpenDeepLink(deepLink) } else Modifier
            )
    ) {
        HomeCoverMedia(
            imageUrl = campaign.imageUrl,
            videoUrl = campaign.videoUrl,
            contentDescription = campaign.title
        )
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(ReflexGradients.HeroScrim)
        )
        Column(
            modifier = Modifier
                .align(Alignment.BottomStart)
                .padding(
                    horizontal = ReflexTheme.spacing.screenPadding,
                    vertical = ReflexTheme.spacing.md
                )
        ) {
            campaign.kicker?.let { kicker ->
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.xs)
                ) {
                    HomeTagBadge("ШИНЭ")
                    Text(
                        text = kicker.uppercase(),
                        fontSize = 10.sp,
                        letterSpacing = 2.sp,
                        color = Color(0xFFEDEDED)
                    )
                }
                Spacer(Modifier.height(3.dp))
            }
            Text(
                text = campaign.title,
                fontSize = 32.sp,
                fontWeight = FontWeight.Bold,
                letterSpacing = (-0.2).sp,
                color = ReflexColors.TextPrimary
            )
            if (deepLink != null) {
                Spacer(Modifier.height(8.dp))
                Text(
                    text = "ҮЗЭХ",
                    fontSize = 10.5.sp,
                    letterSpacing = 2.sp,
                    color = ReflexColors.TextPrimary,
                    textDecoration = TextDecoration.Underline
                )
            }
        }
    }
}

/**
 * Event takeover cover under the sticky home header, 72% of the local viewport tall
 * like iOS; the normal home peeks in below it. The whole cover opens its link.
 */
@Composable
private fun TakeoverCover(
    takeover: HomeTakeover,
    onOpenDeepLink: (String) -> Unit,
    coverHeight: Dp
) {
    val deepLink = takeover.deepLink

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .height(coverHeight)
            .then(
                if (deepLink != null) Modifier.reflexClickable { onOpenDeepLink(deepLink) } else Modifier
            )
    ) {
        HomeCoverMedia(
            imageUrl = takeover.imageUrl,
            videoUrl = takeover.videoUrl,
            contentDescription = takeover.title
        )
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(ReflexGradients.HeroScrim)
        )

        Column(
            modifier = Modifier
                .align(Alignment.BottomStart)
                .padding(
                    horizontal = ReflexTheme.spacing.screenPadding,
                    vertical = ReflexTheme.spacing.md
                )
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.xs)
            ) {
                HomeTagBadge("EVENT")
                takeover.endsAtMillis?.let { endsAt ->
                    Text(
                        text = formatTakeoverEndsAt(endsAt),
                        fontSize = 10.sp,
                        letterSpacing = 2.sp,
                        color = Color(0xFFEDEDED)
                    )
                }
            }
            Spacer(Modifier.height(3.dp))
            Text(
                text = takeover.title,
                fontSize = 32.sp,
                fontWeight = FontWeight.Bold,
                letterSpacing = (-0.2).sp,
                color = ReflexColors.TextPrimary
            )
            takeover.subtitle?.let { subtitle ->
                Spacer(Modifier.height(4.dp))
                Text(
                    text = subtitle,
                    fontSize = 12.sp,
                    color = Color(0xFFEDEDED)
                )
            }
            if (deepLink != null) {
                Spacer(Modifier.height(8.dp))
                Text(
                    text = "ДЭЛГЭРЭНГҮЙ",
                    fontSize = 10.5.sp,
                    letterSpacing = 2.sp,
                    color = ReflexColors.TextPrimary,
                    textDecoration = TextDecoration.Underline
                )
            }
        }
    }
}

/**
 * Cover media for the campaign / takeover blocks: a muted looping cover video
 * when videoUrl is present (image as poster and full fallback on any playback
 * failure, paused whenever home is not resumed), otherwise the plain image.
 */
@Composable
private fun HomeCoverMedia(
    imageUrl: String,
    videoUrl: String?,
    contentDescription: String?
) {
    if (videoUrl != null) {
        ReflexVideoSurface(
            videoUrl = videoUrl,
            posterUrl = imageUrl,
            contentDescription = contentDescription,
            modifier = Modifier.fillMaxSize()
        )
    } else {
        CachedImage(
            url = imageUrl,
            contentDescription = contentDescription,
            modifier = Modifier.fillMaxSize()
        )
    }
}

private fun formatTakeoverEndsAt(endsAtMillis: Long): String {
    val formatter = SimpleDateFormat("MM.dd · HH:mm", Locale.US)
    return formatter.format(Date(endsAtMillis))
}

@Composable
private fun HomeLiveRow(live: mn.reflex.core.domain.model.HomeLive, onClick: () -> Unit) {
    Column(Modifier.fillMaxWidth().reflexClickable(onClick = onClick)) {
        HorizontalDivider(color = ReflexColors.Hairline, thickness = 1.dp)
        Row(Modifier.padding(horizontal = 17.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            LiveDot()
            Text("LIVE", fontSize = 11.sp, fontWeight = FontWeight.Bold, letterSpacing = 1.2.sp, color = ReflexColors.TextPrimary)
            Text(live.title ?: "Шууд дамжуулалт", fontSize = 13.sp, color = ReflexColors.TextPrimary,
                maxLines = 1, modifier = Modifier.weight(1f).padding(start = 2.dp))
            Text("Үзэх →", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = ReflexColors.TextPrimary)
        }
        HorizontalDivider(color = ReflexColors.Hairline, thickness = 1.dp)
    }
}
