package mn.reflex.feature.favorites

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import mn.reflex.core.designsystem.component.*
import mn.reflex.core.designsystem.theme.ReflexColors

@Composable
fun FavoritesScreen(viewModel: FavoritesViewModel, onBack: () -> Unit,
    onProductClick: (String) -> Unit, onBrowseShop: () -> Unit) {
    val state by viewModel.uiState.collectAsState()
    LaunchedEffect(Unit) { viewModel.trackScreen() }
    Column(Modifier.fillMaxSize().background(ReflexColors.BackgroundPrimary)) {
        ReflexScreenTopBar(title = "", onBack = onBack)
        when {
            state.isLoading -> LoadingIndicator()
            state.error != null && state.products.isEmpty() -> ErrorState(message = state.error.orEmpty(), onRetry = viewModel::reload)
            state.products.isEmpty() -> Column(Modifier.fillMaxSize().padding(horizontal = 17.dp),
                horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                Text("Одоогоор хоосон байна", fontSize = 24.sp, fontWeight = FontWeight.Bold, color = ReflexColors.TextPrimary)
                Text("Барааны дэлгэрэнгүйгээс Хадгалах дарж хадгалаарай", fontSize = 14.sp,
                    color = ReflexColors.TextSecondary, textAlign = TextAlign.Center, modifier = Modifier.padding(top = 8.dp))
                Text("ДЭЛГҮҮР ҮЗЭХ", fontSize = 15.sp, fontWeight = FontWeight.SemiBold, letterSpacing = 2.sp,
                    color = ReflexColors.BackgroundPrimary,
                    modifier = Modifier.padding(top = 24.dp).background(ReflexColors.TextPrimary)
                        .reflexClickable(onClick = onBrowseShop).padding(horizontal = 32.dp, vertical = 16.dp))
            }
            else -> LazyVerticalGrid(columns = AdaptiveProductGridCells, contentPadding = PaddingValues(bottom = 85.dp),
                horizontalArrangement = Arrangement.spacedBy(1.dp), verticalArrangement = Arrangement.spacedBy(1.dp)) {
                item(span = { GridItemSpan(maxLineSpan) }) { ScreenHeader("Хадгалсан", "${state.products.size} бараа") }
                items(state.products, key = { it.id }) { product ->
                    ProductCard(name = product.name, imageUrl = product.primaryImage?.thumbnailUrl ?: product.primaryImage?.url,
                        price = product.displayPrice, salePrice = product.displaySalePrice, discountPercentage = product.discountPercentage,
                        isSoldOut = product.stock.orEmpty().values.sum() == 0, isFavorite = product.id in state.favoriteIds,
                        onRemoveFavorite = { viewModel.toggleFavorite(product.id) }, onClick = { onProductClick(product.id) })
                }
            }
        }
    }
}
