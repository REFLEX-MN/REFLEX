package mn.reflex.core.designsystem.component

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import mn.reflex.core.designsystem.theme.ReflexColors

@Composable
fun ReflexScreenScaffold(
    modifier: Modifier = Modifier,
    backgroundColor: Color = ReflexColors.BackgroundPrimary,
    topBar: (@Composable () -> Unit)? = null,
    bottomBar: (@Composable () -> Unit)? = null,
    content: @Composable (PaddingValues) -> Unit
) {
    Column(
        modifier = modifier
            .fillMaxSize()
            .background(backgroundColor)
    ) {
        topBar?.invoke()
        Box(
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth()
        ) {
            content(PaddingValues(0.dp))
        }
        bottomBar?.invoke()
    }
}
