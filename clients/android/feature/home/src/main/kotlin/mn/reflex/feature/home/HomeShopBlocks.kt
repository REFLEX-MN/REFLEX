package mn.reflex.feature.home

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.FavoriteBorder
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import mn.reflex.core.designsystem.component.CachedImage
import mn.reflex.core.designsystem.component.CouponCard
import mn.reflex.core.designsystem.component.ReflexBottomSheet
import mn.reflex.core.designsystem.component.SaleBadge
import mn.reflex.core.designsystem.component.ThumbnailSizePx
import mn.reflex.core.designsystem.component.reflexClickable
import mn.reflex.core.designsystem.theme.ReflexColors
import mn.reflex.core.designsystem.theme.ReflexTheme
import mn.reflex.core.domain.model.Coupon
import mn.reflex.core.domain.model.CouponClaimStatus
import mn.reflex.core.domain.model.Product
import mn.reflex.core.domain.model.ProductSize
import mn.reflex.core.domain.model.formatAsMoney

// Building blocks of the A1 "Marketplace classic" home, mirroring iOS
// HomeShopBlocks: search header and tabs, promo strip, round category icons,
// coupon cards, flash-sale rail and the "Танд зориулсан" feed with quick add.

/** Sticky top: "R" mark, a search field that opens Хайх, then the category tabs over a hairline. */
@Composable
internal fun HomeSearchHeader(
    tabs: List<HomeCategoryTab>,
    selectedTabId: String,
    onSelectTab: (String) -> Unit,
    onSearchClick: () -> Unit
) {
    Column(Modifier.fillMaxWidth().background(ReflexColors.BackgroundPrimary).statusBarsPadding()) {
        Row(
            Modifier.fillMaxWidth().padding(start = ReflexTheme.spacing.screenPadding, end = ReflexTheme.spacing.screenPadding, top = 6.dp, bottom = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Text("R", fontSize = 22.sp, fontWeight = FontWeight.Black, color = ReflexColors.TextPrimary,
                modifier = Modifier.clearAndSetSemantics { })
            Row(
                Modifier.weight(1f).height(38.dp).border(1.dp, ReflexColors.TextPrimary.copy(alpha = 0.2f))
                    .testTag("home-search").semantics { contentDescription = "Хайх" }
                    .reflexClickable(onClick = onSearchClick).padding(horizontal = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Icon(Icons.Default.Search, contentDescription = null, tint = ReflexColors.TextSecondary, modifier = Modifier.size(16.dp))
                Text("Хайх", fontSize = 14.sp, color = ReflexColors.TextSecondary)
            }
        }
        if (tabs.size > 1) {
            LazyRow(
                contentPadding = PaddingValues(horizontal = ReflexTheme.spacing.screenPadding),
                horizontalArrangement = Arrangement.spacedBy(18.dp)
            ) {
                items(tabs, key = { it.id }) { tab ->
                    val selected = tab.id == selectedTabId
                    Column(Modifier.width(androidx.compose.foundation.layout.IntrinsicSize.Max)
                        .testTag("home-tab-${tab.id}").reflexClickable { onSelectTab(tab.id) }) {
                        Text(tab.title, fontSize = 14.sp, maxLines = 1,
                            fontWeight = if (selected) FontWeight.Bold else FontWeight.Normal,
                            color = if (selected) ReflexColors.TextPrimary else ReflexColors.TextSecondary,
                            modifier = Modifier.padding(vertical = 10.dp))
                        Box(Modifier.fillMaxWidth().height(2.dp).background(if (selected) ReflexColors.TextPrimary else Color.Transparent))
                    }
                }
            }
        }
        HorizontalDivider(thickness = 1.dp, color = ReflexColors.Hairline)
    }
}

/** Mock .strip: one quiet line, delivery fee left and the best coupon right (red). */
@Composable
internal fun HomePromoStrip(deliveryFee: Long, couponNote: String?) {
    Row(
        Modifier.fillMaxWidth().background(ReflexColors.Surface)
            .padding(horizontal = ReflexTheme.spacing.screenPadding, vertical = 7.dp),
        horizontalArrangement = Arrangement.SpaceBetween
    ) {
        Text("Хүргэлт ${deliveryFee.formatAsMoney()}", fontSize = 13.sp, color = ReflexColors.TextPrimary)
        couponNote?.let {
            Text(it, fontSize = 13.sp, color = ReflexColors.BrandRed, maxLines = 1, overflow = TextOverflow.Ellipsis,
                modifier = Modifier.padding(start = 8.dp))
        }
    }
}

/** Mock .circ: round photos with the category name under them. */
@Composable
internal fun HomeCategoryCircles(circles: List<HomeCategoryCircle>, onCategoryClick: (HomeCategoryCircle) -> Unit) {
    BoxWithConstraints(Modifier.fillMaxWidth().padding(horizontal = 12.dp)) {
        val columns = (maxWidth / 76.dp).toInt().coerceIn(4, 10)
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            circles.chunked(columns).forEach { row ->
                Row(Modifier.fillMaxWidth()) {
                    row.forEach { circle ->
                        Column(
                            Modifier.weight(1f).semantics { contentDescription = circle.name }
                                .reflexClickable { onCategoryClick(circle) },
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.spacedBy(4.dp)
                        ) {
                            CachedImage(circle.photoUrl, contentDescription = null, targetSizePx = 200,
                                modifier = Modifier.size(54.dp).clip(CircleShape).border(1.dp, ReflexColors.Hairline, CircleShape))
                            Text(circle.name, fontSize = 11.5.sp, color = ReflexColors.TextPrimary, maxLines = 1,
                                overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(horizontal = 2.dp))
                        }
                    }
                    repeat(columns - row.size) { Spacer(Modifier.weight(1f)) }
                }
            }
        }
    }
}

/** Mock A2 .cpns: up to three red-bordered cards share the width; more scroll sideways. */
@Composable
internal fun HomeCouponCards(coupons: List<Coupon>, onClaim: (Coupon) -> Unit) {
    @Composable
    fun Card(coupon: Coupon, modifier: Modifier) = CouponCard(
        headline = coupon.headline,
        condition = coupon.condition,
        buttonLabel = coupon.claimLabel,
        claimed = coupon.claimStatus == CouponClaimStatus.CLAIMED,
        onClaim = if (coupon.canClaim) ({ onClaim(coupon) }) else null,
        modifier = modifier.testTag("home-coupon-${coupon.id}")
    )
    if (coupons.size <= 3) {
        Row(Modifier.fillMaxWidth().padding(horizontal = ReflexTheme.spacing.screenPadding), horizontalArrangement = Arrangement.spacedBy(7.dp)) {
            coupons.forEach { Card(it, Modifier.weight(1f)) }
        }
    } else {
        LazyRow(contentPadding = PaddingValues(horizontal = ReflexTheme.spacing.screenPadding), horizontalArrangement = Arrangement.spacedBy(7.dp)) {
            items(coupons, key = { it.id }) { Card(it, Modifier.width(112.dp)) }
        }
    }
}

/** Mock .sec: bold caps label left, optional trailing content (the timer). */
@Composable
internal fun HomeBlockTitle(title: String, color: Color = ReflexColors.TextPrimary, trailing: @Composable () -> Unit = {}) {
    Row(Modifier.fillMaxWidth().padding(horizontal = ReflexTheme.spacing.screenPadding),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween) {
        Text(title, fontSize = 14.5.sp, fontWeight = FontWeight.ExtraBold, letterSpacing = 0.3.sp, color = color)
        trailing()
    }
}

/** "ФЛАШ ХЯМДРАЛ" rail. The timer counts to the soonest sale end. */
@Composable
internal fun FlashSaleRail(products: List<Product>, endsAtMillis: Long, onProductClick: (String) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(9.dp)) {
        HomeBlockTitle("ФЛАШ ХЯМДРАЛ", ReflexColors.BrandRed) { FlashCountdown(endsAtMillis) }
        LazyRow(contentPadding = PaddingValues(horizontal = ReflexTheme.spacing.screenPadding), horizontalArrangement = Arrangement.spacedBy(7.dp)) {
            items(products, key = { it.id }) { product -> FlashSaleTile(product) { onProductClick(product.id) } }
        }
    }
}

/** "02:14:38" in white boxes. Only this text redraws, once a second; no animation. */
@Composable
private fun FlashCountdown(endsAtMillis: Long) {
    var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(endsAtMillis) {
        while (now < endsAtMillis) {
            delay(1_000 - System.currentTimeMillis() % 1_000)
            now = System.currentTimeMillis()
        }
    }
    val left = ((endsAtMillis - now) / 1_000).coerceAtLeast(0)
    val parts = listOf(left / 3600, left % 3600 / 60, left % 60)
    Row(
        Modifier.semantics(mergeDescendants = true) {
            contentDescription = "Дуусахад ${parts[0]} цаг ${parts[1]} минут үлдсэн"
        },
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(2.dp)
    ) {
        parts.forEachIndexed { index, value ->
            if (index > 0) Text(":", fontSize = 13.sp, fontWeight = FontWeight.Bold, color = ReflexColors.TextPrimary)
            Text(value.toString().padStart(2, '0'), fontSize = 13.sp, fontWeight = FontWeight.Bold,
                color = ReflexColors.BackgroundPrimary, modifier = Modifier.background(ReflexColors.TextPrimary).padding(horizontal = 3.dp))
        }
    }
}

/** Mock .mini: photo with -N%, red price, then a sold bar when sales are known. */
@Composable
private fun FlashSaleTile(product: Product, onClick: () -> Unit) {
    // Share of units sold, from soldCount and current stock. null when unknown.
    val soldShare = product.soldCount.takeIf { it > 0 }?.let { sold -> sold.toFloat() / (sold + product.totalStock) }
    val price = product.displaySalePrice ?: product.displayPrice
    Column(
        Modifier.width(93.dp).semantics(mergeDescendants = true) { contentDescription = "${product.name}, $price" }
            .reflexClickable(onClick = onClick),
        verticalArrangement = Arrangement.spacedBy(4.dp)
    ) {
        Box(Modifier.size(93.dp, 118.dp).clipToBounds()) {
            CachedImage(product.primaryImage?.let { it.thumbnailUrl ?: it.url }, contentDescription = null,
                targetSizePx = ThumbnailSizePx, modifier = Modifier.fillMaxSize())
            product.discountPercentage?.let { SaleBadge(it, Modifier.align(Alignment.TopStart)) }
        }
        Text(price, fontSize = 14.sp, fontWeight = FontWeight.ExtraBold, color = ReflexColors.BrandRed, maxLines = 1)
        soldShare?.let { share ->
            Box(Modifier.fillMaxWidth().height(3.dp).background(ReflexColors.TextPrimary.copy(alpha = 0.16f))) {
                Box(Modifier.fillMaxWidth(share).height(3.dp).background(ReflexColors.BrandRed))
            }
            Text("${(share * 100).toInt()}% зарагдсан", fontSize = 11.sp, color = ReflexColors.TextSecondary)
        }
    }
}

/** Feed columns: two on phones, more on wide windows (iOS allows 2 to 6). */
internal fun feedColumns(width: Dp): Int = (width / 170.dp).toInt().coerceIn(2, 6)

/**
 * Mock A1 .cd: portrait photo with -N%, a heart and a round "+", then name,
 * red sale price with the old one struck, then rating and sold count when known.
 */
@Composable
internal fun FeedProductCard(
    product: Product,
    isFavorite: Boolean,
    onClick: () -> Unit,
    onToggleFavorite: () -> Unit,
    onQuickAdd: () -> Unit,
    modifier: Modifier = Modifier
) {
    val soldOut = product.totalStock <= 0
    Column(
        modifier.semantics(mergeDescendants = true) {
            contentDescription = "${product.name}, ${product.displaySalePrice ?: product.displayPrice}"
        }.reflexClickable(onClick = onClick).padding(bottom = 10.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp)
    ) {
        Box(Modifier.fillMaxWidth().aspectRatio(4f / 5f).clipToBounds()) {
            CachedImage(product.primaryImage?.let { it.thumbnailUrl ?: it.url }, contentDescription = null,
                targetSizePx = ThumbnailSizePx, modifier = Modifier.fillMaxSize())
            product.discountPercentage?.let { SaleBadge(it, Modifier.align(Alignment.TopStart).padding(top = 7.dp)) }
            Box(Modifier.align(Alignment.TopEnd).size(36.dp)
                .semantics { contentDescription = if (isFavorite) "Хадгалснаас хасах" else "Хадгалах" }
                .reflexClickable(onClick = onToggleFavorite), contentAlignment = Alignment.Center) {
                Icon(if (isFavorite) Icons.Default.Favorite else Icons.Default.FavoriteBorder, contentDescription = null,
                    tint = Color.White, modifier = Modifier.size(20.dp))
            }
            if (!soldOut && product.preorder == null) {
                Box(Modifier.align(Alignment.BottomEnd).padding(7.dp).size(30.dp).clip(CircleShape)
                    .background(Color.Black.copy(alpha = 0.6f)).border(1.dp, Color.White.copy(alpha = 0.5f), CircleShape)
                    .testTag("home-quick-add-${product.id}")
                    .semantics { contentDescription = "Сагсанд хурдан нэмэх" }
                    .reflexClickable(onClick = onQuickAdd), contentAlignment = Alignment.Center) {
                    Icon(Icons.Default.Add, contentDescription = null, tint = Color.White, modifier = Modifier.size(16.dp))
                }
            }
        }
        Text(product.name, fontSize = 13.5.sp, color = ReflexColors.TextPrimary, maxLines = 1,
            overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 2.dp))
        ProductPriceLine(product, soldOut)
        product.statsLine?.let { Text(it, fontSize = 11.5.sp, color = ReflexColors.TextSecondary, maxLines = 1) }
    }
}

@Composable
private fun ProductPriceLine(product: Product, soldOut: Boolean = false, large: Boolean = false) {
    Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
        when {
            soldOut -> Text("Дууссан", fontSize = 13.sp, color = ReflexColors.TextSecondary)
            product.hasDiscount -> {
                Text(product.displaySalePrice.orEmpty(), fontSize = if (large) 17.sp else 15.sp,
                    fontWeight = FontWeight.ExtraBold, color = ReflexColors.BrandRed, maxLines = 1)
                Text(product.displayPrice, fontSize = if (large) 13.sp else 12.sp, color = ReflexColors.TextSecondary,
                    textDecoration = TextDecoration.LineThrough, maxLines = 1)
            }
            else -> Text(product.displayPrice, fontSize = if (large) 17.sp else 15.sp, fontWeight = FontWeight.ExtraBold,
                color = ReflexColors.TextPrimary, maxLines = 1)
        }
    }
}

/** Small sheet from the feed "+": photo, price, color and size, then Сагслах. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun QuickAddSheet(product: Product, onDismiss: () -> Unit, onAdd: (ProductSize, String?) -> Unit) {
    val sizes = ProductSize.entries.filter { it in product.sizes }
    fun inStock(size: ProductSize) = (product.stock?.get(size) ?: 0) > 0
    var selectedSize by remember(product.id) { mutableStateOf(sizes.firstOrNull(::inStock)) }
    var selectedColor by remember(product.id) { mutableStateOf(product.colors.singleOrNull()) }
    val canAdd = selectedSize?.let(::inStock) == true && (product.colors.size <= 1 || selectedColor != null)
    val image = product.mediaItemsFor(selectedColor).firstOrNull { !it.isVideo }

    ReflexBottomSheet(onDismissRequest = onDismiss, skipPartiallyExpanded = true) {
        Column(Modifier.padding(horizontal = ReflexTheme.spacing.screenPadding).padding(bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.md)) {
            Row(horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.sm)) {
                CachedImage(image?.let { it.thumbnailUrl ?: it.url }, contentDescription = null,
                    targetSizePx = 300, modifier = Modifier.size(64.dp, 80.dp))
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(product.name, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = ReflexColors.TextPrimary, maxLines = 2)
                    ProductPriceLine(product, large = true)
                }
            }
            if (product.colors.size > 1) {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    product.colors.forEach { color ->
                        QuickChoice(color, selected = color == selectedColor, enabled = true) { selectedColor = color }
                    }
                }
            }
            FlowRow(horizontalArrangement = Arrangement.spacedBy(9.dp), verticalArrangement = Arrangement.spacedBy(9.dp)) {
                sizes.forEach { size ->
                    QuickChoice(size.displayName, selected = size == selectedSize, enabled = inStock(size)) { selectedSize = size }
                }
            }
            // White CTA with a black label, the Android buy-button style.
            Text("Сагслах", fontSize = 17.sp, fontWeight = FontWeight.SemiBold,
                color = if (canAdd) ReflexColors.BackgroundPrimary else ReflexColors.TextSecondary,
                textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                modifier = Modifier.fillMaxWidth().background(if (canAdd) ReflexColors.TextPrimary else ReflexColors.Surface)
                    .testTag("home-quick-add-confirm")
                    .reflexClickable(enabled = canAdd) { selectedSize?.let { onAdd(it, selectedColor ?: product.colors.firstOrNull()) } }
                    .padding(vertical = 15.dp))
        }
    }
}

@Composable
private fun QuickChoice(label: String, selected: Boolean, enabled: Boolean, onClick: () -> Unit) {
    Text(label, fontSize = 14.sp,
        color = when {
            selected -> ReflexColors.BackgroundPrimary
            enabled -> ReflexColors.TextPrimary
            else -> ReflexColors.TextSecondary
        },
        textDecoration = if (enabled) null else TextDecoration.LineThrough,
        modifier = Modifier.border(1.dp, if (selected) ReflexColors.TextPrimary else ReflexColors.Hairline)
            .background(if (selected) ReflexColors.TextPrimary else Color.Transparent)
            .reflexClickable(enabled = enabled, onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 9.dp))
}
