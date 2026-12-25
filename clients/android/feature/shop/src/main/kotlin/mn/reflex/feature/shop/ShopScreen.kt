package mn.reflex.feature.shop

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Cancel
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.LocalOffer
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlin.math.roundToInt
import kotlinx.coroutines.delay
import mn.reflex.core.designsystem.component.CategoryPills
import mn.reflex.core.designsystem.component.CategoryPillModel
import mn.reflex.core.designsystem.component.AdaptiveProductGridCells
import mn.reflex.core.designsystem.component.ProductCardMinWidth
import mn.reflex.core.designsystem.component.ProductCard
import mn.reflex.core.designsystem.component.ReflexAlertDialog
import mn.reflex.core.designsystem.component.ReflexBottomSheet
import mn.reflex.core.designsystem.component.ReflexIconAction
import mn.reflex.core.designsystem.component.ReflexSearchBar
import mn.reflex.core.designsystem.component.ReflexSwitch
import mn.reflex.core.designsystem.component.reflexCategoryIconFor
import mn.reflex.core.designsystem.component.reflexClickable
import mn.reflex.core.designsystem.theme.ReflexColors
import mn.reflex.core.designsystem.theme.ReflexTheme
import mn.reflex.core.domain.model.Category

private const val SHOP_MAX_FILTER_PRICE = 500000f
private const val SHOP_SKELETON_ROWS = 4

@Composable
fun ShopScreen(
    viewModel: ShopViewModel,
    onProductClick: (String) -> Unit,
    onFavoritesClick: () -> Unit,
    onBack: () -> Unit,
    initialCategoryId: String? = null
) {
    val uiState by viewModel.uiState.collectAsState()
    var showFilterSheet by rememberSaveable { mutableStateOf(false) }
    var showCategoryBrowser by rememberSaveable { mutableStateOf(false) }
    var searchAppeared by remember { mutableStateOf(false) }
    var categoryAppeared by remember { mutableStateOf(false) }
    val haptic = LocalHapticFeedback.current
    val filtersActive = uiState.sortOption != SortOption.NEWEST ||
        uiState.priceFilterActive ||
        uiState.selectedSizes.isNotEmpty()
    val searchAppearanceProgress by animateFloatAsState(
        targetValue = if (searchAppeared) 1f else 0f,
        animationSpec = spring(stiffness = 520f, dampingRatio = 0.78f),
        label = "shopSearchAppear"
    )
    val categoryAppearanceProgress by animateFloatAsState(
        targetValue = if (categoryAppeared) 1f else 0f,
        animationSpec = spring(stiffness = 520f, dampingRatio = 0.78f),
        label = "shopCategoryRailAppear"
    )

    LaunchedEffect(Unit) {
        viewModel.trackScreen()
    }

    LaunchedEffect(Unit) {
        delay(100)
        searchAppeared = true
        delay(50)
        categoryAppeared = true
    }

    LaunchedEffect(initialCategoryId) {
        initialCategoryId?.let { viewModel.selectCategoryFromNavigation(it) }
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(ReflexColors.BackgroundPrimary)
    ) {
        ShopTopBar(
            onBack = onBack,
            favoriteCount = uiState.favoriteIds.size,
            onFilterClick = {
                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                showFilterSheet = true
            },
            onFavoritesClick = onFavoritesClick
        )

        ReflexSearchBar(
            query = uiState.searchQuery,
            onQueryChange = viewModel::setSearchQuery,
            searchHistory = uiState.searchHistory,
            onSearchSubmit = viewModel::submitSearch,
            onHistorySelect = { query ->
                viewModel.setSearchQuery(query)
                viewModel.submitSearch(query)
            },
            onHistoryRemove = viewModel::removeSearchHistoryItem,
            onHistoryClear = viewModel::clearSearchHistory,
            modifier = Modifier
                .padding(horizontal = ReflexTheme.spacing.screenPadding)
                .padding(top = ReflexTheme.spacing.sm)
                .graphicsLayer {
                    alpha = searchAppearanceProgress
                    translationY = (1f - searchAppearanceProgress) * -20.dp.toPx()
                }
        )

        AnimatedVisibility(
            visible = filtersActive,
            enter = fadeIn(tween(durationMillis = 180)) + expandVertically(tween(durationMillis = 180)),
            exit = fadeOut(tween(durationMillis = 180)) + shrinkVertically(tween(durationMillis = 180))
        ) {
            ActiveFilterChips(
                sortOption = uiState.sortOption,
                priceRange = uiState.priceRange,
                priceFilterActive = uiState.priceFilterActive,
                selectedSizes = uiState.selectedSizes,
                onClearSort = {
                    haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                    viewModel.setSortOption(SortOption.NEWEST)
                },
                onClearPrice = {
                    haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                    viewModel.setPriceFilterActive(false)
                    viewModel.setPriceRange(0f..SHOP_MAX_FILTER_PRICE)
                },
                onClearSize = { size ->
                    haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                    viewModel.toggleSize(size)
                }
            )
        }

        Spacer(Modifier.height(ReflexTheme.spacing.sm))

        CategoryPills(
            categories = uiState.categories.map { category ->
                CategoryPillModel(
                    id = category.id,
                    name = category.shopPillName(),
                    iconName = category.icon
                )
            },
            selectedId = uiState.selectedCategoryId ?: Category.ALL_ID,
            onSelect = { categoryId ->
                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                uiState.categories.firstOrNull { it.id == categoryId }?.let(viewModel::trackSelectCategory)
                viewModel.selectCategory(categoryId)
            },
            modifier = Modifier.graphicsLayer {
                alpha = categoryAppearanceProgress
                translationY = (1f - categoryAppearanceProgress) * -10.dp.toPx()
            },
            showAllCategoriesButton = true,
            onAllCategoriesClick = { showCategoryBrowser = true }
        )

        Spacer(Modifier.height(ReflexTheme.spacing.xs))

        Box(
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth()
        ) {
            when {
                uiState.loadFailed -> {
                    ReflexAlertDialog(
                        title = "Дэлгүүр",
                        message = "Барааг ачаалж чадсангүй.",
                        confirmText = "Дахин оролдох",
                        onConfirm = viewModel::retryCatalog,
                        dismissText = "Буцах",
                        onDismissAction = onBack,
                        onDismissRequest = onBack
                    )
                }

                uiState.isLoading -> {
                    ProductGridSkeleton(
                        rows = SHOP_SKELETON_ROWS,
                        modifier = Modifier.fillMaxSize()
                    )
                }

                uiState.filteredProducts.isEmpty() -> {
                    ShopNoResultsView(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(top = ReflexTheme.spacing.xxxl)
                    )
                }

                else -> {
                    LazyVerticalGrid(
                        columns = AdaptiveProductGridCells,
                        modifier = Modifier.fillMaxSize(),
                        contentPadding = PaddingValues(
                            start = 0.dp,
                            end = 0.dp,
                            top = ReflexTheme.spacing.sm,
                            bottom = ReflexTheme.spacing.sm + 96.dp
                        ),
                        horizontalArrangement = Arrangement.spacedBy(1.dp),
                        verticalArrangement = Arrangement.spacedBy(1.dp)
                    ) {
                        items(
                            items = uiState.filteredProducts,
                            key = { it.id }
                        ) { product ->
                            ProductCard(
                                name = product.name,
                                imageUrl = product.primaryImage?.thumbnailUrl ?: product.primaryImage?.url,
                                price = product.displayPrice,
                                salePrice = product.displaySalePrice,
                                discountPercentage = product.discountPercentage,
                        isSoldOut = product.stock.orEmpty().values.sum() == 0,
                                isFavorite = product.id in uiState.favoriteIds,
                                onRemoveFavorite = { viewModel.toggleFavorite(product.id) },
                                onClick = { onProductClick(product.id) }
                            )
                        }
                    }
                }
            }
        }
    }

    if (showFilterSheet) {
        FilterSheet(
            searching = uiState.searchQuery.isNotBlank(),
            sortOption = uiState.sortOption,
            selectedSizes = uiState.selectedSizes,
            availableSizes = uiState.visibleFilterSizes,
            priceRange = uiState.priceRange,
            priceFilterActive = uiState.priceFilterActive,
            onSortChange = viewModel::setSortOption,
            onSizeToggle = viewModel::toggleSize,
            onPriceRangeChange = viewModel::setPriceRange,
            onPriceFilterActiveChange = viewModel::setPriceFilterActive,
            onClearFilters = viewModel::clearFilters,
            onApplyFilters = viewModel::trackFilterApplied,
            onDismiss = { showFilterSheet = false }
        )
    }

    if (showCategoryBrowser) {
        CategoryBrowserSheet(
            categories = uiState.categories,
            selectedCategoryId = uiState.selectedCategoryId,
            onSelect = { category ->
                viewModel.setSearchQuery("")
                viewModel.selectCategory(category.id)
                viewModel.trackSelectCategory(category)
                showCategoryBrowser = false
            },
            onDismiss = { showCategoryBrowser = false }
        )
    }
}

@Composable
private fun ProductGridSkeleton(
    rows: Int,
    modifier: Modifier = Modifier
) {
    BoxWithConstraints(modifier.fillMaxSize()) {
        val columns = ((maxWidth + 1.dp) / (ProductCardMinWidth + 1.dp)).toInt().coerceAtLeast(1)
        LazyVerticalGrid(
            columns = AdaptiveProductGridCells,
            contentPadding = PaddingValues(top = ReflexTheme.spacing.sm, bottom = ReflexTheme.spacing.sm + 96.dp),
            horizontalArrangement = Arrangement.spacedBy(1.dp),
            verticalArrangement = Arrangement.spacedBy(1.dp),
            modifier = Modifier.fillMaxSize()
        ) {
            items(columns * rows) { index ->
                ProductCardSkeleton(
                    modifier = Modifier.graphicsLayer {
                        alpha = 0.7f + (index % 3) * 0.1f
                    }
                )
            }
        }
    }
}

@Composable
private fun ProductCardSkeleton(modifier: Modifier = Modifier) {
    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.sm)
    ) {
        SkeletonBlock(
            modifier = Modifier
                .fillMaxWidth()
                .aspectRatio(0.75f),
            cornerRadius = ReflexTheme.cornerRadius.medium
        )
        SkeletonBlock(
            modifier = Modifier
                .fillMaxWidth()
                .height(16.dp),
            cornerRadius = ReflexTheme.cornerRadius.small
        )
        SkeletonBlock(
            modifier = Modifier
                .width(80.dp)
                .height(14.dp),
            cornerRadius = ReflexTheme.cornerRadius.small
        )
    }
}

// Static placeholder: no shimmer, nothing continuously repainting (v2 rule).
@Composable
private fun SkeletonBlock(
    modifier: Modifier,
    cornerRadius: Dp
) {
    Box(
        modifier = modifier
            .clip(RoundedCornerShape(cornerRadius))
            .background(ReflexColors.Surface)
            .border(0.75.dp, ReflexColors.Hairline, RoundedCornerShape(cornerRadius))
    )
}

@Composable
private fun ShopNoResultsView(modifier: Modifier = Modifier) {
    Column(
        modifier = modifier,
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.md)
    ) {
        Icon(
            imageVector = Icons.Default.Search,
            contentDescription = null,
            tint = ReflexColors.ReflexGray,
            modifier = Modifier.size(48.dp)
        )
        Text(
            text = "Үр дүн олдсонгүй",
            fontSize = 16.sp,
            fontWeight = FontWeight.Medium,
            color = ReflexColors.TextPrimary,
            textAlign = TextAlign.Center
        )
        Text(
            text = "Өөр түлхүүр үгээр хайж үзнэ үү",
            fontSize = 14.sp,
            color = ReflexColors.TextSecondary,
            textAlign = TextAlign.Center
        )
    }
}

@Composable
private fun ActiveFilterChips(
    sortOption: SortOption,
    priceRange: ClosedFloatingPointRange<Float>,
    priceFilterActive: Boolean,
    selectedSizes: Set<mn.reflex.core.domain.model.ProductSize>,
    onClearSort: () -> Unit,
    onClearPrice: () -> Unit,
    onClearSize: (mn.reflex.core.domain.model.ProductSize) -> Unit
) {
    val selectedSizeList = selectedSizes.sortedBy { it.ordinal }
    androidx.compose.foundation.lazy.LazyRow(
        contentPadding = PaddingValues(horizontal = ReflexTheme.spacing.screenPadding),
        horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.xs),
        modifier = Modifier.padding(top = ReflexTheme.spacing.xs)
    ) {
        if (sortOption != SortOption.NEWEST) {
            item {
                ActiveFilterChip(text = sortOption.label, onClear = onClearSort)
            }
        }
        if (priceFilterActive) {
            item {
                ActiveFilterChip(
                    text = priceRange.toActiveFilterPriceText(),
                    onClear = onClearPrice
                )
            }
        }
        items(selectedSizeList.size) { index ->
            val size = selectedSizeList[index]
            ActiveFilterChip(text = size.rawValue, onClear = { onClearSize(size) })
        }
    }
}

@Composable
private fun ActiveFilterChip(
    text: String,
    onClear: () -> Unit
) {
    Row(
        modifier = Modifier
            .clip(RoundedCornerShape(100.dp))
            .background(ReflexColors.TextPrimary)
            .reflexClickable(onClick = onClear)
            .padding(horizontal = ReflexTheme.spacing.md, vertical = ReflexTheme.spacing.xs),
        horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.xs),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            text = text,
            fontSize = 13.sp,
            fontWeight = FontWeight.Medium,
            color = ReflexColors.BackgroundPrimary
        )
        Icon(
            imageVector = Icons.Default.Close,
            contentDescription = null,
            tint = ReflexColors.BackgroundPrimary,
            modifier = Modifier.size(10.dp)
        )
    }
}

@Composable
private fun ShopTopBar(
    onBack: () -> Unit,
    favoriteCount: Int,
    onFilterClick: () -> Unit,
    onFavoritesClick: () -> Unit
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .statusBarsPadding()
            .padding(
                horizontal = ReflexTheme.spacing.sm,
                vertical = ReflexTheme.spacing.xs
            ),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
    ) {
        Row {
            ReflexIconAction(imageVector = Icons.AutoMirrored.Filled.KeyboardArrowLeft, contentDescription = "Буцах",
                tint = ReflexColors.TextPrimary, onClick = onBack)
        ReflexIconAction(
            imageVector = Icons.Default.Tune,
            contentDescription = "Шүүлтүүр",
            tint = ReflexColors.TextPrimary,
            onClick = onFilterClick
        )
        }

        Text(
            text = "ДЭЛГҮҮР",
            fontSize = 14.sp,
            fontWeight = FontWeight.SemiBold,
            letterSpacing = 3.sp,
            color = ReflexColors.TextPrimary
        )

        // Text entry point to saved items; hearts are gone in v2.1 (iOS parity).
        Text(
            text = if (favoriteCount == 0) "Хадгалсан" else "Хадгалсан $favoriteCount",
            fontSize = 13.sp,
            fontWeight = FontWeight.SemiBold,
            color = ReflexColors.TextPrimary,
            modifier = Modifier
                .reflexClickable(onClick = onFavoritesClick)
                .padding(
                    horizontal = ReflexTheme.spacing.xs,
                    vertical = ReflexTheme.spacing.xs
                )
        )
    }
}

@Composable
private fun CategoryBrowserSheet(
    categories: List<Category>,
    selectedCategoryId: String?,
    onSelect: (Category) -> Unit,
    onDismiss: () -> Unit
) {
    var query by rememberSaveable { mutableStateOf("") }
    val haptic = LocalHapticFeedback.current
    val visibleCategories = remember(categories, query) {
        val trimmed = query.trim()
        if (trimmed.isEmpty()) {
            categories
        } else {
            categories.filter { category ->
                category.name.contains(trimmed, ignoreCase = true) ||
                    category.id.contains(trimmed, ignoreCase = true)
            }
        }
    }

    ReflexBottomSheet(onDismissRequest = onDismiss) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = ReflexTheme.spacing.screenPadding)
                .padding(bottom = ReflexTheme.spacing.xl),
            verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.md)
        ) {
            Text(
                text = "Ангилал",
                fontSize = 18.sp,
                fontWeight = FontWeight.SemiBold,
                color = ReflexColors.TextPrimary,
                modifier = Modifier.align(Alignment.CenterHorizontally)
            )

            CategorySearchField(
                query = query,
                onQueryChange = { query = it }
            )

            LazyVerticalGrid(
                columns = GridCells.Adaptive(minSize = 145.dp),
                horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.sm),
                verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.sm),
                modifier = Modifier.heightIn(max = 520.dp)
            ) {
                items(visibleCategories) { category ->
                    CategoryTile(
                        category = category,
                        isSelected = selectedCategoryId == category.id ||
                            (selectedCategoryId == null && category.id == Category.ALL_ID),
                        onClick = {
                            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            onSelect(category)
                        }
                    )
                }
            }
        }
    }
}

@Composable
private fun CategorySearchField(
    query: String,
    onQueryChange: (String) -> Unit
) {
    val haptic = LocalHapticFeedback.current

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(ReflexTheme.cornerRadius.large))
            .background(ReflexColors.BackgroundSecondary)
            .padding(horizontal = ReflexTheme.spacing.md, vertical = ReflexTheme.spacing.sm),
        horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.sm),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(
            imageVector = Icons.Default.Search,
            contentDescription = null,
            tint = ReflexColors.TextSecondary,
            modifier = Modifier.width(16.dp)
        )
        Box(
            modifier = Modifier.weight(1f),
            contentAlignment = Alignment.CenterStart
        ) {
            if (query.isEmpty()) {
                Text("Ангилал хайх...", fontSize = 15.sp, color = ReflexColors.TextSecondary)
            }
            BasicTextField(
                value = query,
                onValueChange = onQueryChange,
                singleLine = true,
                textStyle = androidx.compose.ui.text.TextStyle(
                    color = ReflexColors.TextPrimary,
                    fontSize = 15.sp
                ),
                cursorBrush = SolidColor(ReflexColors.TextPrimary),
                modifier = Modifier.fillMaxWidth()
            )
        }
        if (query.isNotEmpty()) {
            Box(
                modifier = Modifier
                    .size(28.dp)
                    .clip(CircleShape)
                    .reflexClickable {
                        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                        onQueryChange("")
                    },
                contentAlignment = Alignment.Center
            ) {
                Icon(
                    imageVector = Icons.Default.Cancel,
                    contentDescription = "Ангиллын хайлт арилгах",
                    tint = ReflexColors.TextSecondary,
                    modifier = Modifier.size(16.dp)
                )
            }
        }
    }
}

@Composable
private fun CategoryTile(
    category: Category,
    isSelected: Boolean,
    onClick: () -> Unit
) {
    Row(
        modifier = Modifier
            .clip(RoundedCornerShape(ReflexTheme.cornerRadius.medium))
            .background(if (isSelected) ReflexColors.TextPrimary else ReflexColors.BackgroundSecondary)
            .reflexClickable(onClick = onClick)
            .defaultMinSize(minHeight = 64.dp)
            .padding(ReflexTheme.spacing.sm),
        horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.sm),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(
            modifier = Modifier
                .size(34.dp)
                .clip(CircleShape)
                .background(if (isSelected) ReflexColors.BackgroundPrimary.copy(alpha = 0.1f) else ReflexColors.Hairline),
            contentAlignment = Alignment.Center
        ) {
            Icon(
                imageVector = category.icon?.let(::reflexCategoryIconFor) ?: Icons.Filled.LocalOffer,
                contentDescription = null,
                tint = if (isSelected) ReflexColors.BackgroundPrimary else ReflexColors.TextPrimary,
                modifier = Modifier.width(18.dp)
            )
        }
        Text(
            text = category.name,
            fontSize = 14.sp,
            fontWeight = FontWeight.SemiBold,
            color = if (isSelected) ReflexColors.BackgroundPrimary else ReflexColors.TextPrimary,
            maxLines = 2,
            modifier = Modifier.weight(1f)
        )
    }
}

@Composable
private fun FilterSheet(
    searching: Boolean,
    sortOption: SortOption,
    selectedSizes: Set<mn.reflex.core.domain.model.ProductSize>,
    availableSizes: List<mn.reflex.core.domain.model.ProductSize>,
    priceRange: ClosedFloatingPointRange<Float>,
    priceFilterActive: Boolean,
    onSortChange: (SortOption) -> Unit,
    onSizeToggle: (mn.reflex.core.domain.model.ProductSize) -> Unit,
    onPriceRangeChange: (ClosedFloatingPointRange<Float>) -> Unit,
    onPriceFilterActiveChange: (Boolean) -> Unit,
    onClearFilters: () -> Unit,
    onApplyFilters: () -> Unit,
    onDismiss: () -> Unit
) {
    val hasActiveFilters = sortOption != SortOption.NEWEST || selectedSizes.isNotEmpty() || priceFilterActive
    val haptic = LocalHapticFeedback.current

    ReflexBottomSheet(onDismissRequest = onDismiss) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = ReflexTheme.spacing.md)
                .padding(bottom = ReflexTheme.spacing.lg),
            verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.md)
        ) {
            Box(modifier = Modifier.fillMaxWidth()) {
                Text(
                    text = "Шүүлтүүр",
                    fontSize = 18.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = ReflexColors.TextPrimary,
                    modifier = Modifier.align(Alignment.Center)
                )
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    ShopSheetTextAction(onClick = {
                        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                        onDismiss()
                    }) {
                        Text("Хаах", color = ReflexColors.TextSecondary)
                    }
                    ShopSheetTextAction(onClick = {
                        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                        onApplyFilters()
                        onDismiss()
                    }) {
                        Text("Хэрэглэх", color = ReflexColors.TextPrimary, fontWeight = FontWeight.SemiBold)
                    }
                }
            }

            val sortOptions = listOf(
                SortOption.NEWEST,
                SortOption.PRICE_ASC,
                SortOption.PRICE_DESC,
                SortOption.DISCOUNT
            )

            FilterGroup {
                SectionTitle("ЭРЭМБЭЛЭХ")
                Row(
                    modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.xs)
                ) {
                    sortOptions.forEach { option ->
                        FilterToggleButton(
                            text = if (searching && option == SortOption.NEWEST) "Хамаарлаар" else option.label,
                            selected = sortOption == option,
                            verticalPadding = ReflexTheme.spacing.xs,
                            onClick = {
                                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                onSortChange(option)
                            }
                        )
                    }
                }
            }

            FilterGroup {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    SectionTitle("ҮНИЙН ХҮРЭЭ")
                    Spacer(Modifier.weight(1f))
                    ReflexSwitch(
                        checked = priceFilterActive,
                        onCheckedChange = { active ->
                            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            onPriceFilterActiveChange(active)
                        }
                    )
                }

                AnimatedVisibility(
                    visible = priceFilterActive,
                    enter = fadeIn(tween(durationMillis = 180)) + expandVertically(tween(durationMillis = 180)),
                    exit = fadeOut(tween(durationMillis = 180)) + shrinkVertically(tween(durationMillis = 180))
                ) {
                    Column(verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.sm)) {
                        Row {
                            Text(
                                text = priceRange.start.toLong().formatFilterMoney(),
                                fontSize = 13.sp,
                                fontWeight = FontWeight.Medium,
                                color = ReflexColors.TextPrimary
                            )
                            Spacer(Modifier.weight(1f))
                            Text(
                                text = priceRange.endInclusive.toLong().formatFilterMoney(),
                                fontSize = 13.sp,
                                fontWeight = FontWeight.Medium,
                                color = ReflexColors.TextPrimary
                            )
                        }
                        ShopPriceRangeSlider(
                            value = priceRange.start.coerceIn(0f, SHOP_MAX_FILTER_PRICE)..
                                priceRange.endInclusive.coerceIn(0f, SHOP_MAX_FILTER_PRICE),
                            onValueChange = {
                                onPriceRangeChange(
                                    it.start.coerceIn(0f, SHOP_MAX_FILTER_PRICE)..
                                        it.endInclusive.coerceIn(0f, SHOP_MAX_FILTER_PRICE)
                                )
                            },
                            valueRange = 0f..SHOP_MAX_FILTER_PRICE
                        )
                    }
                }
            }

            FilterGroup {
                SectionTitle("ХЭМЖЭЭ")

                if (availableSizes.isEmpty()) {
                    Text(
                        text = "Энэ ангилалд сонгох хэмжээ алга байна",
                        fontSize = 13.sp,
                        color = ReflexColors.TextSecondary
                    )
                } else {
                    Column(verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.sm)) {
                        availableSizes.chunked(3).forEach { rowSizes ->
                            Row(horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.sm)) {
                                rowSizes.forEach { size ->
                                    FilterToggleButton(
                                        text = size.rawValue,
                                        selected = selectedSizes.contains(size),
                                        onClick = {
                                            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                            onSizeToggle(size)
                                        },
                                        fontSize = 13.sp,
                                        modifier = Modifier.weight(1f)
                                    )
                                }
                                repeat(3 - rowSizes.size) {
                                    Spacer(modifier = Modifier.weight(1f))
                                }
                            }
                        }
                    }
                }
            }

            if (hasActiveFilters) {
                FilterGroup {
                    ShopClearFiltersAction(
                        onClick = {
                            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            onClearFilters()
                        },
                        modifier = Modifier.fillMaxWidth()
                    )
                }
            }
        }
    }
}

@Composable
private fun ShopSheetTextAction(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    content: @Composable () -> Unit
) {
    val interactionSource = remember { MutableInteractionSource() }

    Box(
        modifier = modifier
            .clip(RoundedCornerShape(ReflexTheme.cornerRadius.small))
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                onClick = onClick
            )
            .padding(horizontal = ReflexTheme.spacing.xs, vertical = ReflexTheme.spacing.xs),
        contentAlignment = Alignment.Center
    ) {
        content()
    }
}

@Composable
private fun ShopClearFiltersAction(
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    val interactionSource = remember { MutableInteractionSource() }

    Row(
        modifier = modifier
            .clip(RoundedCornerShape(ReflexTheme.cornerRadius.small))
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                onClick = onClick
            )
            .padding(vertical = ReflexTheme.spacing.sm),
        horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.xs, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(
            Icons.Default.Cancel,
            contentDescription = null,
            tint = ReflexColors.TextSecondary,
            modifier = Modifier.size(16.dp)
        )
        Text("Бүгдийг цэвэрлэх", color = ReflexColors.TextSecondary)
    }
}

@Composable
private fun ShopPriceRangeSlider(
    value: ClosedFloatingPointRange<Float>,
    onValueChange: (ClosedFloatingPointRange<Float>) -> Unit,
    valueRange: ClosedFloatingPointRange<Float>,
    modifier: Modifier = Modifier
) {
    val density = LocalDensity.current
    var trackWidthPx by remember { mutableStateOf(0) }
    val thumbSize = 24.dp
    val thumbRadiusPx = with(density) { thumbSize.toPx() / 2f }
    val minGap = 10_000f
    val rangeSpan = (valueRange.endInclusive - valueRange.start).coerceAtLeast(1f)
    val startValue = value.start.coerceIn(valueRange.start, valueRange.endInclusive - minGap)
    val endValue = value.endInclusive.coerceIn(startValue + minGap, valueRange.endInclusive)
    val startFraction = ((startValue - valueRange.start) / rangeSpan).coerceIn(0f, 1f)
    val endFraction = ((endValue - valueRange.start) / rangeSpan).coerceIn(0f, 1f)
    val activeStartPx = startFraction * trackWidthPx
    val activeEndPx = endFraction * trackWidthPx
    val activeWidth = with(density) { (activeEndPx - activeStartPx).coerceAtLeast(0f).toDp() }

    fun deltaValue(dragX: Float): Float {
        if (trackWidthPx <= 0) return 0f
        return dragX / trackWidthPx * rangeSpan
    }

    Box(
        modifier = modifier
            .fillMaxWidth()
            .height(32.dp)
            .padding(horizontal = thumbSize / 2)
            .onSizeChanged { trackWidthPx = it.width }
    ) {
        Box(
            modifier = Modifier
                .align(Alignment.CenterStart)
                .fillMaxWidth()
                .height(4.dp)
                .clip(RoundedCornerShape(2.dp))
                .background(ReflexColors.Hairline)
        )
        Box(
            modifier = Modifier
                .align(Alignment.CenterStart)
                .offset { IntOffset(activeStartPx.roundToInt(), 0) }
                .width(activeWidth)
                .height(4.dp)
                .clip(RoundedCornerShape(2.dp))
                .background(ReflexColors.TextPrimary)
        )
        ShopPriceThumb(
            modifier = Modifier
                .align(Alignment.CenterStart)
                .offset { IntOffset((activeStartPx - thumbRadiusPx).roundToInt(), 0) }
                .pointerInput(trackWidthPx, startValue, endValue) {
                    detectDragGestures { _, dragAmount ->
                        val nextStart = (startValue + deltaValue(dragAmount.x))
                            .coerceIn(valueRange.start, endValue - minGap)
                        onValueChange(nextStart..endValue)
                    }
                }
        )
        ShopPriceThumb(
            modifier = Modifier
                .align(Alignment.CenterStart)
                .offset { IntOffset((activeEndPx - thumbRadiusPx).roundToInt(), 0) }
                .pointerInput(trackWidthPx, startValue, endValue) {
                    detectDragGestures { _, dragAmount ->
                        val nextEnd = (endValue + deltaValue(dragAmount.x))
                            .coerceIn(startValue + minGap, valueRange.endInclusive)
                        onValueChange(startValue..nextEnd)
                    }
                }
        )
    }
}

@Composable
private fun ShopPriceThumb(modifier: Modifier = Modifier) {
    Box(
        modifier = modifier
            .size(24.dp)
            .clip(CircleShape)
            .background(Color.White)
    )
}

@Composable
private fun FilterGroup(content: @Composable ColumnScope.() -> Unit) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(ReflexTheme.cornerRadius.medium))
            .background(ReflexColors.BackgroundSecondary)
            .padding(ReflexTheme.spacing.md),
        verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.sm),
        content = content
    )
}

@Composable
private fun SectionTitle(text: String) {
    Text(
        text = text,
        fontSize = 12.sp,
        fontWeight = FontWeight.Medium,
        letterSpacing = 1.sp,
        color = ReflexColors.TextSecondary
    )
}

@Composable
private fun FilterToggleButton(
    text: String,
    selected: Boolean,
    onClick: () -> Unit,
    fontSize: TextUnit = 12.sp,
    verticalPadding: Dp = ReflexTheme.spacing.sm,
    modifier: Modifier = Modifier
) {
    val interactionSource = remember { MutableInteractionSource() }
    val backgroundColor by animateColorAsState(
        targetValue = if (selected) ReflexColors.TextPrimary else ReflexColors.BackgroundPrimary,
        animationSpec = tween(durationMillis = 180),
        label = "shopFilterChipBackground"
    )
    val contentColor by animateColorAsState(
        targetValue = if (selected) ReflexColors.BackgroundPrimary else ReflexColors.TextPrimary,
        animationSpec = tween(durationMillis = 180),
        label = "shopFilterChipContent"
    )

    Text(
        text = text,
        fontSize = fontSize,
        fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
        color = contentColor,
        textAlign = TextAlign.Center,
        maxLines = 1,
        modifier = modifier
            .clip(RoundedCornerShape(ReflexTheme.cornerRadius.small))
            .background(backgroundColor)
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                onClick = onClick
            )
            .padding(horizontal = ReflexTheme.spacing.sm, vertical = verticalPadding)
    )
}

private fun Long.formatFilterMoney(): String {
    return "₮" + java.text.NumberFormat.getNumberInstance(java.util.Locale.US).format(this)
}

private fun ClosedFloatingPointRange<Float>.toActiveFilterPriceText(): String {
    val formatter = java.text.NumberFormat.getNumberInstance(java.util.Locale.US)
    return "₮${formatter.format(start.toLong())}-${formatter.format(endInclusive.toLong())}"
}

private fun Category.shopPillName(): String {
    return when (id) {
        Category.ALL_ID -> "БҮГД"
        Category.NEW_ARRIVALS_ID -> "ШИНЭ ИРСЭН"
        Category.SALE_ID -> "ХЯМДРАЛ"
        else -> name
    }
}
