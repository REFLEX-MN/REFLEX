package mn.reflex.feature.home

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import mn.reflex.core.designsystem.component.AdaptiveProductGridCells
import mn.reflex.core.designsystem.component.ProductCard
import mn.reflex.core.designsystem.component.ReflexScreenTopBar
import mn.reflex.core.designsystem.component.ScreenHeader
import mn.reflex.core.designsystem.theme.ReflexColors

/**
 * Hand-picked product group ("Намрын цуглуулга") opened by a
 * reflex://collection/<sectionId> link on the home cover or a push:
 * plain back, section title with a "N бараа" note, adaptive product grid.
 */
@Composable
fun CollectionScreen(
    viewModel: CollectionViewModel,
    onBack: () -> Unit,
    onProductClick: (String) -> Unit
) {
    val state by viewModel.uiState.collectAsState()
    LaunchedEffect(Unit) { viewModel.trackScreen() }
    Column(Modifier.fillMaxSize().background(ReflexColors.BackgroundPrimary)) {
        ReflexScreenTopBar(title = "", onBack = onBack)
        val title = state.title
        when {
            // Flat black while the home payload loads; no spinner.
            state.isLoading -> Unit
            title == null || state.products.isEmpty() -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Text("Одоогоор хоосон байна", fontSize = 15.sp, color = ReflexColors.TextSecondary)
            }
            else -> LazyVerticalGrid(
                columns = AdaptiveProductGridCells,
                contentPadding = PaddingValues(bottom = 85.dp),
                horizontalArrangement = Arrangement.spacedBy(1.dp),
                verticalArrangement = Arrangement.spacedBy(1.dp)
            ) {
                item(span = { GridItemSpan(maxLineSpan) }) { ScreenHeader(title, "${state.products.size} бараа") }
                items(state.products, key = { it.id }) { product ->
                    ProductCard(
                        name = product.name,
                        imageUrl = product.primaryImage?.thumbnailUrl ?: product.primaryImage?.url,
                        price = product.displayPrice,
                        salePrice = product.displaySalePrice,
                        discountPercentage = product.discountPercentage,
                        isSoldOut = product.stock.orEmpty().values.sum() == 0,
                        isFavorite = product.id in state.favoriteIds,
                        onRemoveFavorite = { viewModel.toggleFavorite(product.id) },
                        onClick = { onProductClick(product.id) }
                    )
                }
            }
        }
    }
}
