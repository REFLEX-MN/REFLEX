package mn.reflex.core.designsystem.component

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import mn.reflex.core.designsystem.theme.ReflexColors

@Composable
fun LoadingIndicator(modifier: Modifier = Modifier) {
    Box(
        modifier = modifier.fillMaxSize(),
        contentAlignment = Alignment.Center
    ) {
        ReflexLoadingSpinner()
    }
}

/**
 * Static loading mark: a white arc on a hairline track. Intentionally not
 * animated; the v2.1 rules ban looping/continuously repainting animations.
 */
@Composable
fun ReflexLoadingSpinner(
    modifier: Modifier = Modifier,
    spinnerSize: Dp = 28.dp,
    color: Color = ReflexColors.TextPrimary,
    trackColor: Color = ReflexColors.ReflexLightGray,
    strokeWidth: Dp = 2.dp
) {
    Canvas(modifier = modifier.size(spinnerSize)) {
        val strokePx = strokeWidth.toPx()
        val arcSize = Size(size.width - strokePx, size.height - strokePx)
        val topLeft = androidx.compose.ui.geometry.Offset(strokePx / 2f, strokePx / 2f)

        drawArc(
            color = trackColor,
            startAngle = 0f,
            sweepAngle = 360f,
            useCenter = false,
            topLeft = topLeft,
            size = arcSize,
            style = Stroke(width = strokePx, cap = StrokeCap.Round)
        )
        drawArc(
            color = color,
            startAngle = -90f,
            sweepAngle = 92f,
            useCenter = false,
            topLeft = topLeft,
            size = arcSize,
            style = Stroke(width = strokePx, cap = StrokeCap.Round)
        )
    }
}
