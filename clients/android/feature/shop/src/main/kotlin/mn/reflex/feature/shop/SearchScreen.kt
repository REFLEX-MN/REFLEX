package mn.reflex.feature.shop

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import mn.reflex.core.designsystem.component.AdaptiveProductGridCells
import mn.reflex.core.designsystem.component.ProductCard
import mn.reflex.core.designsystem.component.ReflexSearchBar
import mn.reflex.core.designsystem.component.reflexClickable
import mn.reflex.core.designsystem.theme.ReflexColors

/** Independent search tab: history and popular products until the user enters a query. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun SearchScreen(viewModel: ShopViewModel, onProductClick: (String) -> Unit) {
    val state by viewModel.uiState.collectAsState()
    val idle = state.searchQuery.isBlank()
    val products = if (idle) state.products.filter { it.isFeatured }.ifEmpty { state.products.take(10) }
        else state.filteredProducts
    LazyVerticalGrid(
        columns = AdaptiveProductGridCells,
        modifier = Modifier.fillMaxSize().background(ReflexColors.BackgroundPrimary).statusBarsPadding(),
        horizontalArrangement = Arrangement.spacedBy(1.dp),
        verticalArrangement = Arrangement.spacedBy(1.dp),
        contentPadding = PaddingValues(bottom = 90.dp)
    ) {
        item(span = { GridItemSpan(maxLineSpan) }) {
            ReflexSearchBar(query = state.searchQuery, onQueryChange = viewModel::setSearchQuery,
                onSearchSubmit = viewModel::submitSearch,
                modifier = Modifier.padding(start = 17.dp, end = 17.dp, top = 15.dp))
        }
        if (idle && state.searchHistory.isNotEmpty()) {
            item(span = { GridItemSpan(maxLineSpan) }) {
                Column {
                    SearchSectionLabel("Сүүлд хайсан")
                    FlowRow(Modifier.padding(horizontal = 17.dp),
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        state.searchHistory.forEach { query ->
                            Text(query, fontSize = 15.sp, color = ReflexColors.TextPrimary,
                                modifier = Modifier.border(1.dp, ReflexColors.Hairline)
                                    .reflexClickable {
                                        viewModel.setSearchQuery(query)
                                        viewModel.submitSearch(query)
                                    }.padding(horizontal = 15.dp, vertical = 10.dp))
                        }
                    }
                }
            }
        }
        item(span = { GridItemSpan(maxLineSpan) }) {
            SearchSectionLabel(if (idle) "Эрэлттэй" else "Илэрц (${products.size})")
        }
        if (!state.isLoading && products.isEmpty()) {
            item(span = { GridItemSpan(maxLineSpan) }) {
                Column(Modifier.fillMaxWidth().padding(horizontal = 17.dp, vertical = 64.dp)) {
                    Text("Илэрц олдсонгүй", color = ReflexColors.TextPrimary, fontSize = 15.sp)
                    Text("Өөр үгээр хайж үзнэ үү", color = ReflexColors.TextSecondary, fontSize = 13.sp)
                }
            }
        }
        items(products, key = { it.id }) { product ->
            ProductCard(name = product.name,
                imageUrl = product.primaryImage?.thumbnailUrl ?: product.primaryImage?.url,
                price = product.displayPrice, salePrice = product.displaySalePrice,
                discountPercentage = product.discountPercentage,
                isSoldOut = product.stock.orEmpty().values.sum() == 0,
                isFavorite = product.id in state.favoriteIds,
                onRemoveFavorite = { viewModel.toggleFavorite(product.id) },
                onClick = { viewModel.submitSearch(state.searchQuery); onProductClick(product.id) })
        }
    }
}

@Composable
private fun SearchSectionLabel(title: String) {
    Text(title.uppercase(), fontSize = 12.sp, letterSpacing = 1.2.sp,
        color = ReflexColors.TextSecondary,
        modifier = Modifier.fillMaxWidth().padding(start = 17.dp, end = 17.dp, top = 20.dp, bottom = 12.dp)
            .semantics { heading() })
}
