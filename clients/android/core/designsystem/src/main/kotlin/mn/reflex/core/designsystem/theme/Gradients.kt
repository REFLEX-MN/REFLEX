package mn.reflex.core.designsystem.theme

import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color

/**
 * REFLEX Brand Gradients
 * Matching iOS BrandColors.swift LinearGradient extensions exactly
 */
object ReflexGradients {
    // Editorial hero scrim: clear over the upper quarter of the photo, then
    // deepens smoothly so bottom-anchored titles (subtitle + two-line title
    // + CTA) always sit on readable scrim without a hard band.
    val HeroScrim = Brush.verticalGradient(
        0f to Color.Transparent,
        0.25f to Color.Transparent,
        0.45f to Color.Black.copy(alpha = 0.30f),
        1f to Color.Black.copy(alpha = 0.78f)
    )
}
