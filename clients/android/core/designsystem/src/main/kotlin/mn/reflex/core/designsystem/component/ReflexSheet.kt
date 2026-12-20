package mn.reflex.core.designsystem.component

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import mn.reflex.core.designsystem.theme.ReflexColors

val ReflexSheetShape = RoundedCornerShape(topStart = 16.dp, topEnd = 16.dp)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ReflexBottomSheet(
    onDismissRequest: () -> Unit,
    modifier: Modifier = Modifier,
    skipPartiallyExpanded: Boolean = false,
    shape: androidx.compose.ui.graphics.Shape = ReflexSheetShape,
    showDragHandle: Boolean = true,
    content: @Composable ColumnScope.() -> Unit
) {
    val fold = LocalCustomerFold.current
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = skipPartiallyExpanded || fold != null)
    val windowSize = LocalCustomerWindowSize.current
    val density = LocalDensity.current
    val pane = if (fold != null && windowSize.width > 0 && windowSize.height > 0) {
        safePane(foldPanes(windowSize, IntOffset.Zero, fold, with(density) { 8.dp.roundToPx() }), fold.horizontal)
    } else null
    val paneModifier = if (pane != null) {
        Modifier
            .layout { measurable, constraints ->
                // M3 appends its anchor modifier after this host. Give it pane-local
                // constraints, then place the whole host in window coordinates.
                val availableSize = IntSize(constraints.maxWidth, constraints.maxHeight)
                val availablePane = safePane(
                    foldPanes(availableSize, IntOffset.Zero, fold, 8.dp.roundToPx()), fold?.horizontal == true
                )
                val host = measurable.measure(Constraints.fixed(availablePane.width, availablePane.height))
                layout(availableSize.width, availableSize.height) {
                    host.place(availablePane.left, availablePane.top)
                }
            }
            .clipToBounds()
            .layout { measurable, constraints ->
                // Keep the clip at the pane's full height even for a short sheet.
                // M3 positions the sheet inside it for expanded/hidden anchors.
                val sheet = measurable.measure(constraints.copy(minWidth = 0, minHeight = 0))
                layout(constraints.maxWidth, constraints.maxHeight) {
                    sheet.place((constraints.maxWidth - sheet.width) / 2, 0)
                }
            }
    } else Modifier

    ModalBottomSheet(
        onDismissRequest = onDismissRequest,
        modifier = paneModifier.then(modifier),
        sheetMaxWidth = pane?.let { with(density) { it.width.toDp() } } ?: 640.dp,
        sheetState = sheetState,
        shape = shape,
        containerColor = ReflexColors.BackgroundPrimary,
        scrimColor = Color.Black.copy(alpha = 0.22f),
        tonalElevation = 0.dp,
        dragHandle = if (showDragHandle) { { ReflexSheetDragHandle() } } else null,
        content = content
    )
}

@Composable
fun ReflexSheetDragHandle(modifier: Modifier = Modifier) {
    Box(
        modifier = modifier
            .fillMaxWidth()
            .padding(top = 6.dp, bottom = 12.dp),
        contentAlignment = Alignment.Center
    ) {
        Box(
            modifier = Modifier
                .width(36.dp)
                .height(4.dp)
                .clip(RoundedCornerShape(50))
                .background(ReflexColors.TextSecondary.copy(alpha = 0.32f))
        )
    }
}
