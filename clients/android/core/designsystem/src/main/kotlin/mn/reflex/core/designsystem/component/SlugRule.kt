package mn.reflex.core.designsystem.component

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.unit.dp
import mn.reflex.core.designsystem.theme.ReflexColors

/**
 * Slug rule: the 28x2 section mark of the REFLEX brand, placed under
 * section titles. White in the v2 dark theme (accent is reserved for CTAs).
 */
@Composable
fun SlugRule(modifier: Modifier = Modifier) {
    Box(
        modifier = modifier
            .width(28.dp)
            .height(2.dp)
            .clip(RoundedCornerShape(100.dp))
            .background(ReflexColors.TextPrimary)
    )
}
