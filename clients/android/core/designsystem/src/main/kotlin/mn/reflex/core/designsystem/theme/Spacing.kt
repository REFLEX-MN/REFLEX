package mn.reflex.core.designsystem.theme

import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/**
 * REFLEX Spacing System
 * 8pt grid system matching iOS Spacing.swift
 */
@Immutable
data class Spacing(
    // Base spacing values (8pt grid)
    val xxs: Dp = 4.dp,
    val xs: Dp = 8.dp,
    val sm: Dp = 12.dp,
    val md: Dp = 16.dp,
    val lg: Dp = 24.dp,
    val xl: Dp = 32.dp,
    val xxl: Dp = 48.dp,
    val xxxl: Dp = 64.dp,

    // Specific use cases
    val screenPadding: Dp = 17.dp,
    val cardPadding: Dp = 16.dp,
    val sectionSpacing: Dp = 32.dp,
    val gridSpacing: Dp = 12.dp,
    val tabBarHeight: Dp = 44.dp
)

/**
 * Corner radius values
 */
@Immutable
data class CornerRadius(
    val small: Dp = 4.dp,
    val medium: Dp = 8.dp,
    val large: Dp = 12.dp,
    val xl: Dp = 16.dp,
    val pill: Dp = 100.dp
)

/**
 * Elevation values for cards and surfaces
 */
@Immutable
data class Elevation(
    val none: Dp = 0.dp,
    val card: Dp = 2.dp,
    val soft: Dp = 4.dp,
    val elevated: Dp = 8.dp,
    val modal: Dp = 16.dp
)

/**
 * Icon sizes
 */
@Immutable
data class IconSize(
    val small: Dp = 16.dp,
    val medium: Dp = 24.dp,
    val large: Dp = 32.dp,
    val xl: Dp = 48.dp
)

/**
 * Default spacing instance
 */
val DefaultSpacing = Spacing()

/**
 * Default corner radius instance
 */
val DefaultCornerRadius = CornerRadius()

/**
 * Default elevation instance
 */
val DefaultElevation = Elevation()

/**
 * Default icon size instance
 */
val DefaultIconSize = IconSize()

/**
 * CompositionLocal for Spacing
 */
val LocalSpacing = staticCompositionLocalOf { DefaultSpacing }

/**
 * CompositionLocal for CornerRadius
 */
val LocalCornerRadius = staticCompositionLocalOf { DefaultCornerRadius }

/**
 * CompositionLocal for Elevation
 */
val LocalElevation = staticCompositionLocalOf { DefaultElevation }

/**
 * CompositionLocal for IconSize
 */
val LocalIconSize = staticCompositionLocalOf { DefaultIconSize }
