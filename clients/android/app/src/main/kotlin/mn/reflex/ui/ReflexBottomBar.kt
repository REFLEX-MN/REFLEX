package mn.reflex.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.navigation.NavHostController
import mn.reflex.core.designsystem.component.CustomerNavigationRow
import mn.reflex.core.designsystem.theme.ReflexColors
import mn.reflex.navigation.*

/** Five equal text tabs, with the same order and unread-order signal as iOS. */
@Composable
fun ReflexBottomBar(
    navController: NavHostController,
    currentRoute: String?,
    profileBadgeCount: Int = 0,
    modifier: Modifier = Modifier,
    onContentHeightChanged: (Int) -> Unit = {}
) {
    val haptic = LocalHapticFeedback.current
    val tabs = listOf(
        BottomNavItem(HomeRoute::class.qualifiedName, "Нүүр") { navController.navigateToTab(HomeRoute) },
        BottomNavItem(ShopRoute::class.qualifiedName, "Дэлгүүр") { navController.navigateToTab(ShopRoute) },
        BottomNavItem(SearchRoute::class.qualifiedName, "Хайх") { navController.navigateToTab(SearchRoute) },
        BottomNavItem(CartRoute::class.qualifiedName, "Сагс") { navController.navigateToTab(CartRoute) },
        BottomNavItem(ProfileRoute::class.qualifiedName, "Профайл") { navController.navigateToTab(ProfileRoute) }
    )
    Column(modifier.background(ReflexColors.BackgroundPrimary).navigationBarsPadding()) {
        HorizontalDivider(thickness = 1.dp, color = ReflexColors.Hairline)
        CustomerNavigationRow(Modifier.fillMaxWidth().heightIn(min = 44.dp).onSizeChanged { onContentHeightChanged(it.height) }.selectableGroup()) {
            tabs.forEach { tab ->
                val selected = currentRoute == tab.route
                val attention = tab.route == ProfileRoute::class.qualifiedName && profileBadgeCount > 0
                Box(
                    Modifier.heightIn(min = 44.dp)
                        .testTag("bottom-nav-${tab.label}")
                        .selectable(selected = selected, role = Role.Tab) {
                            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            tab.onClick()
                        }
                        .semantics {
                            contentDescription = if (attention) "${tab.label}, шинэ захиалгын явц байна" else tab.label
                        },
                    contentAlignment = Alignment.Center
                ) {
                    Box {
                        Text(tab.label, fontSize = 12.sp, fontWeight = FontWeight.Normal,
                            color = if (selected) ReflexColors.TextPrimary else ReflexColors.TabInactive)
                        if (attention) Box(Modifier.align(Alignment.TopEnd).offset(x = 12.dp, y = (-6).dp)
                            .size(10.dp).background(ReflexColors.BrandRed, CircleShape))
                    }
                }
            }
        }
    }
}

private data class BottomNavItem(val route: String?, val label: String, val onClick: () -> Unit)

private fun <T : Any> NavHostController.navigateToTab(route: T) {
    navigate(route) {
        popUpTo(graph.startDestinationId) { saveState = true }
        launchSingleTop = true
        restoreState = true
    }
}
