package mn.reflex.core.designsystem.component

import androidx.compose.foundation.background
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.DirectionsRun
import androidx.compose.material.icons.automirrored.filled.DirectionsWalk
import androidx.compose.material.icons.filled.AcUnit
import androidx.compose.material.icons.filled.Air
import androidx.compose.material.icons.filled.ArrowUpward
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.Bolt
import androidx.compose.material.icons.filled.BusinessCenter
import androidx.compose.material.icons.filled.ChangeHistory
import androidx.compose.material.icons.filled.Checkroom
import androidx.compose.material.icons.filled.CropPortrait
import androidx.compose.material.icons.filled.Diamond
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.GridView
import androidx.compose.material.icons.filled.Hiking
import androidx.compose.material.icons.filled.Inventory2
import androidx.compose.material.icons.filled.LocalOffer
import androidx.compose.material.icons.filled.Luggage
import androidx.compose.material.icons.filled.MusicNote
import androidx.compose.material.icons.filled.Percent
import androidx.compose.material.icons.filled.ShoppingBag
import androidx.compose.material.icons.filled.SquareFoot
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.Woman
import androidx.compose.material.icons.filled.WorkOutline
import androidx.compose.material.icons.filled.WorkspacePremium
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import mn.reflex.core.designsystem.theme.ReflexColors
import mn.reflex.core.designsystem.theme.ReflexTheme

data class CategoryPillModel(
    val id: String,
    val name: String,
    val iconName: String? = null
)

@Composable
fun CategoryPills(
    categories: List<CategoryPillModel>,
    selectedId: String?,
    onSelect: (String) -> Unit,
    modifier: Modifier = Modifier,
    showAllCategoriesButton: Boolean = false,
    onAllCategoriesClick: (() -> Unit)? = null
) {
    val allCategoriesClick = onAllCategoriesClick
    val includesAllCategories = showAllCategoriesButton && allCategoriesClick != null
    val listState = rememberLazyListState()
    val selectedIndex = remember(categories, selectedId, includesAllCategories) {
        val categoryIndex = categories.indexOfFirst { it.id == selectedId }
        if (categoryIndex < 0) -1 else categoryIndex + if (includesAllCategories) 1 else 0
    }

    LaunchedEffect(selectedIndex) {
        if (selectedIndex >= 0) {
            listState.animateScrollToItem(selectedIndex)
        }
    }

    LazyRow(
        modifier = modifier,
        state = listState,
        contentPadding = PaddingValues(
            start = ReflexTheme.spacing.screenPadding,
            end = 40.dp
        ),
        horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.sm)
    ) {
        if (showAllCategoriesButton && allCategoriesClick != null) {
            item {
                val interactionSource = remember { MutableInteractionSource() }
                Row(
                    modifier = Modifier
                        .defaultMinSize(minHeight = 44.dp)
                        .clip(RoundedCornerShape(100.dp))
                        .background(ReflexColors.BackgroundSecondary)
                        .selectable(
                            selected = false,
                            interactionSource = interactionSource,
                            indication = null,
                            onClick = allCategoriesClick,
                            role = Role.Button
                        )
                        .padding(
                            horizontal = ReflexTheme.spacing.md,
                            vertical = ReflexTheme.spacing.sm
                        ),
                    horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.xs),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Icon(
                        imageVector = Icons.Filled.GridView,
                        contentDescription = null,
                        tint = ReflexColors.TextPrimary,
                        modifier = Modifier.size(15.dp)
                    )
                    Text(
                        text = "Бүх ангилал",
                        fontSize = 14.sp,
                        fontWeight = FontWeight.Bold,
                        color = ReflexColors.TextPrimary
                    )
                }
            }
        }

        items(categories) { category ->
            val selected = category.id == selectedId
            val interactionSource = remember(category.id) { MutableInteractionSource() }
            Row(
                modifier = Modifier
                    .defaultMinSize(minHeight = 44.dp)
                    .clip(RoundedCornerShape(100.dp))
                    .background(if (selected) ReflexColors.TextPrimary else ReflexColors.BackgroundSecondary)
                    .selectable(
                        selected = selected,
                        interactionSource = interactionSource,
                        indication = null,
                        onClick = { onSelect(category.id) },
                        role = Role.Tab
                    )
                    .padding(
                        horizontal = ReflexTheme.spacing.md,
                        vertical = ReflexTheme.spacing.sm
                    ),
                horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.xs),
                verticalAlignment = Alignment.CenterVertically
            ) {
                category.iconName?.let(::reflexCategoryIconFor)?.let { icon ->
                    Icon(
                        imageVector = icon,
                        contentDescription = null,
                        tint = if (selected) ReflexColors.BackgroundPrimary else ReflexColors.TextPrimary,
                        modifier = Modifier.size(15.dp)
                    )
                }

                Text(
                    text = category.name,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Bold,
                    color = if (selected) ReflexColors.BackgroundPrimary else ReflexColors.TextPrimary
                )
            }
        }
    }
}

fun reflexCategoryIconFor(iconName: String): ImageVector? {
    return when (iconName) {
        // Storefront pseudo-categories & legacy values
        "square.grid.2x2", "square.grid.2x2.fill" -> Icons.Filled.GridView
        "tag", "tag.fill" -> Icons.Filled.LocalOffer
        "percent" -> Icons.Filled.Percent

        // Curated category icons (kept in sync with scripts/seed-category-icons.js)
        "figure.run" -> Icons.AutoMirrored.Filled.DirectionsRun
        "figure.walk" -> Icons.AutoMirrored.Filled.DirectionsWalk
        "figure.stand.dress", "figure.dress.line.vertical.figure" -> Icons.Filled.Woman
        "figure.dance" -> Icons.Filled.MusicNote
        "briefcase.fill" -> Icons.Filled.BusinessCenter
        "sparkles", "sparkle" -> Icons.Filled.AutoAwesome
        "triangle.fill" -> Icons.Filled.ChangeHistory
        "cloud.snow.fill", "cloud.snow", "snowflake" -> Icons.Filled.AcUnit
        "coat.fill", "tshirt", "tshirt.fill" -> Icons.Filled.Checkroom
        "figure.stand" -> Icons.AutoMirrored.Filled.DirectionsWalk
        "shoe.fill", "shoe.2.fill", "shoeprints.fill", "shoe" -> Icons.Filled.Hiking
        "j.square.fill" -> Icons.Filled.SquareFoot
        "t.square.fill" -> Icons.Filled.Checkroom
        "chevron.up.square.fill" -> Icons.Filled.ArrowUpward
        "rectangle.portrait.fill" -> Icons.Filled.CropPortrait
        "heart.fill", "heart" -> Icons.Filled.Favorite
        "suitcase.fill" -> Icons.Filled.Luggage
        "bag.fill", "bag" -> Icons.Filled.ShoppingBag
        "crown.fill" -> Icons.Filled.WorkspacePremium
        "wind" -> Icons.Filled.Air
        "bolt.fill" -> Icons.Filled.Bolt
        "diamond.fill" -> Icons.Filled.Diamond
        "square.stack.fill" -> Icons.Filled.Inventory2
        "star.fill" -> Icons.Filled.Star

        // Legacy admin-set values seen in old seed data
        "handbag.fill", "handbag" -> Icons.Filled.WorkOutline

        else -> Icons.Filled.ShoppingBag
    }
}
