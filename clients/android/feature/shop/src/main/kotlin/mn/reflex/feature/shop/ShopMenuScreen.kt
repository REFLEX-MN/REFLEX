package mn.reflex.feature.shop

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.foundation.layout.Column
import mn.reflex.core.designsystem.component.ReflexIconAction
import mn.reflex.core.designsystem.component.ReflexWordmark
import mn.reflex.core.designsystem.component.SaleBadge
import mn.reflex.core.designsystem.component.reflexClickable
import mn.reflex.core.designsystem.theme.ReflexColors
import mn.reflex.core.designsystem.theme.ReflexTheme

/**
 * v2.1 Дэлгүүр landing: a text-only type menu. Each row is the category name
 * in Roboto Black 26sp with the product count right-aligned; tapping opens the
 * existing category grid. The sale row carries a red "-N%" badge when a sale
 * exists (fed by live catalog data).
 */
@Composable
fun ShopMenuScreen(
    viewModel: ShopViewModel,
    onCategoryClick: (String, String) -> Unit,
    onSearchClick: () -> Unit
) {
    val uiState by viewModel.uiState.collectAsState()

    LaunchedEffect(Unit) {
        viewModel.trackScreen()
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(ReflexColors.BackgroundPrimary)
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .statusBarsPadding()
                .padding(
                    start = ReflexTheme.spacing.screenPadding,
                    end = ReflexTheme.spacing.screenPadding,
                    top = 22.dp, bottom = 16.dp
                ),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            ReflexWordmark()
            ReflexIconAction(
                imageVector = Icons.Default.Search,
                contentDescription = "Хайх",
                tint = ReflexColors.TextSecondary,
                iconSize = 12.dp,
                onClick = onSearchClick
            )
        }
        HorizontalDivider(thickness = 0.5.dp, color = ReflexColors.Hairline)

        LazyColumn(modifier = Modifier.fillMaxSize()) {
            items(uiState.menuRows, key = { it.categoryId }) { row ->
                ShopMenuRowItem(
                    row = row,
                    onClick = { onCategoryClick(row.categoryId, row.title) }
                )
            }
            item {
                Spacer(
                    Modifier
                        .navigationBarsPadding()
                        .height(96.dp)
                )
            }
        }
    }
}

@Composable
private fun ShopMenuRowItem(
    row: ShopMenuRow,
    onClick: () -> Unit
) {
    Column {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .reflexClickable(onClick = onClick)
                .padding(
                    horizontal = ReflexTheme.spacing.screenPadding,
                    vertical = 27.dp
                ),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                text = row.title.uppercase(),
                fontSize = 32.sp,
                fontWeight = FontWeight.Bold, fontFamily = mn.reflex.core.designsystem.theme.ReflexDisplay,
                letterSpacing = (-0.2).sp,
                color = ReflexColors.TextPrimary
            )
            row.saleBadgePercent?.let { percent ->
                Spacer(Modifier.width(ReflexTheme.spacing.xs))
                SaleBadge(percentage = percent)
            }
            Spacer(Modifier.weight(1f))
            Text(
                text = row.count.toString(),
                fontSize = 13.5.sp,
                color = MenuCountColor
            )
        }
        HorizontalDivider(thickness = 0.5.dp, color = ReflexColors.Hairline)
    }
}

// Mock-specified muted count color (dimmer than textSecondary).
private val MenuCountColor = Color(0xFF555555)
