package mn.reflex.core.designsystem.theme

import androidx.compose.ui.graphics.Color
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.runtime.mutableStateOf

/**
 * REFLEX semantic colors: true black by default, with the iOS appearance choices.
 * Flat surfaces use hairline separators.
 *
 * CTAs (buy, checkout, pay, save) are WHITE fills with BLACK labels.
 * Brand red is a signal color only: sale and coupon accents (sale prices, the
 * coupon cards and their "Авах" bar), never a buy button fill and never body text.
 *
 * Legacy v1 names (ReflexBlack, ReflexWhite, ...) are kept as aliases so existing
 * call sites compile; their values are retuned to the v2 palette.
 */
object ReflexColors {
    internal var lightPalette by mutableStateOf(false)
    // v2 tokens
    val BackgroundPrimary get() = if (lightPalette) Color(0xFFFFFFFF) else Color(0xFF000000)   // Screens, true black
    val Surface get() = if (lightPalette) Color(0xFFF5F5F5) else Color(0xFF0A0A0A)             // Sheets, elevated rows
    val Hairline get() = if (lightPalette) Color(0xFFE9E9E9) else Color(0xFF1F1F1F)            // Separators, strokes
    val TextPrimary get() = if (lightPalette) Color(0xFF000000) else Color(0xFFFFFFFF)
    val TabInactive get() = if (lightPalette) Color(0xFF9A9A9A) else Color(0xFF666666)
    val TextSecondary get() = if (lightPalette) Color(0xFF6E6E6E) else Color(0xFF9A9A9A)

    // Brand red. Allowed ONLY as: discount/sale badge chips, sale prices and the
    // flash-sale title, coupon cards/lines/totals and their Авах bar, the live
    // order-timeline dot, armed stock-alert border/dot, restock "Ирлээ" badge.
    val BrandRed = Color(0xFFE10600)
    val Sale = BrandRed                         // Sale badge fill (white label)

    // Status colors. There is no red error token: errors and destructive
    // actions render gray (TextSecondary text on hairline surfaces), matching
    // iOS. Red stays reserved for sale/live/armed/Ирлээ/Event signals.
    val Success get() = if (lightPalette) Color(0xFF1E8E3E) else Color(0xFF34C759)             // In-stock dots, success states
    val Warning = Color(0xFFFF9500)

    // Legacy aliases (v1 names, v2 values)
    val ReflexBlack get() = TextPrimary               // Was "primary text"; white in v2 dark
    val ReflexWhite get() = BackgroundPrimary         // Was "background"; black in v2 dark
    val ReflexCream get() = Surface
    val ReflexGray get() = TextSecondary
    val ReflexLightGray get() = Hairline
    val ReflexHairline get() = Hairline
    val BackgroundSecondary get() = Surface
}

/**
 * Material color scheme derived from the active REFLEX palette.
 * primary is white so Material buttons render as white fills with black labels.
 */
val ReflexColorScheme get() = androidx.compose.material3.darkColorScheme(
    primary = ReflexColors.TextPrimary,
    onPrimary = ReflexColors.BackgroundPrimary,
    primaryContainer = ReflexColors.Surface,
    onPrimaryContainer = ReflexColors.TextPrimary,

    secondary = ReflexColors.TextPrimary,
    onSecondary = ReflexColors.BackgroundPrimary,
    secondaryContainer = ReflexColors.Surface,
    onSecondaryContainer = ReflexColors.TextPrimary,

    tertiary = ReflexColors.TextSecondary,
    onTertiary = ReflexColors.BackgroundPrimary,

    background = ReflexColors.BackgroundPrimary,
    onBackground = ReflexColors.TextPrimary,

    surface = ReflexColors.BackgroundPrimary,
    onSurface = ReflexColors.TextPrimary,
    surfaceVariant = ReflexColors.Surface,
    onSurfaceVariant = ReflexColors.TextSecondary,

    // Errors are gray in v2.1; red is reserved for signal states.
    error = ReflexColors.TextSecondary,
    onError = ReflexColors.BackgroundPrimary,
    errorContainer = ReflexColors.Surface,
    onErrorContainer = ReflexColors.TextSecondary,

    outline = ReflexColors.Hairline,
    outlineVariant = ReflexColors.Hairline.copy(alpha = 0.6f),

    scrim = Color.Black.copy(alpha = 0.5f),

    inverseSurface = ReflexColors.TextPrimary,
    inverseOnSurface = ReflexColors.BackgroundPrimary,
    inversePrimary = ReflexColors.BackgroundPrimary
)
