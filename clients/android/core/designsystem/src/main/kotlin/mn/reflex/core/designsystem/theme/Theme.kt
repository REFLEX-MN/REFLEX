package mn.reflex.core.designsystem.theme

import android.app.Activity
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.LocalOverscrollConfiguration
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.SideEffect
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalView
import androidx.core.view.WindowCompat

/**
 * REFLEX Theme
 * Dark by default, with persisted light and system choices matching iOS.
 *
 * Usage:
 * ```kotlin
 * ReflexTheme {
 *     // Your composable content
 * }
 * ```
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun ReflexTheme(
    content: @Composable () -> Unit
) {
    val context = androidx.compose.ui.platform.LocalContext.current
    val preferences = androidx.compose.runtime.remember(context) {
        context.applicationContext.getSharedPreferences("reflex_appearance", android.content.Context.MODE_PRIVATE)
    }
    val appearance = androidx.compose.runtime.remember(preferences) {
        androidx.compose.runtime.mutableStateOf(
            ReflexAppearance.entries.firstOrNull { it.name == preferences.getString("appearance", null) }
                ?: ReflexAppearance.DARK
        )
    }
    val light = when (appearance.value) {
        ReflexAppearance.DARK -> false
        ReflexAppearance.LIGHT -> true
        ReflexAppearance.SYSTEM -> !androidx.compose.foundation.isSystemInDarkTheme()
    }
    SideEffect {
        ReflexColors.lightPalette = light
    }
    androidx.compose.runtime.LaunchedEffect(appearance.value) {
        preferences.edit().putString("appearance", appearance.value.name).apply()
    }
    val colorScheme = ReflexColorScheme

    // Update status bar and navigation bar colors
    val view = LocalView.current
    if (!view.isInEditMode) {
        SideEffect {
            (view.context as? Activity)?.window?.let { window ->
                // Status bar (light icons over the black background)
                window.statusBarColor = colorScheme.background.toArgb()
                WindowCompat.getInsetsController(window, view).isAppearanceLightStatusBars = light

                // Navigation bar
                window.navigationBarColor = colorScheme.background.toArgb()
                WindowCompat.getInsetsController(window, view).isAppearanceLightNavigationBars = light
            }
        }
    }

    CompositionLocalProvider(
        LocalReflexAppearance provides appearance,
        LocalSpacing provides DefaultSpacing,
        LocalCornerRadius provides DefaultCornerRadius,
        LocalElevation provides DefaultElevation,
        LocalIconSize provides DefaultIconSize,
        LocalOverscrollConfiguration provides null
    ) {
        MaterialTheme(
            colorScheme = colorScheme,
            typography = ReflexTypography,
            content = {
                CompositionLocalProvider(
                    androidx.compose.material3.LocalTextStyle provides ReflexTypography.bodyLarge.copy(lineHeight = androidx.compose.ui.unit.TextUnit.Unspecified)
                ) { content() }
            }
        )
    }
}

/**
 * Extension properties for easy access to design tokens
 */
object ReflexTheme {
    /**
     * Retrieves the current [Spacing] at the call site's position in the hierarchy.
     */
    val spacing: Spacing
        @Composable
        get() = LocalSpacing.current

    /**
     * Retrieves the current [CornerRadius] at the call site's position in the hierarchy.
     */
    val cornerRadius: CornerRadius
        @Composable
        get() = LocalCornerRadius.current

    /**
     * Retrieves the current [Elevation] at the call site's position in the hierarchy.
     */
    val elevation: Elevation
        @Composable
        get() = LocalElevation.current

    /**
     * Retrieves the current [IconSize] at the call site's position in the hierarchy.
     */
    val iconSize: IconSize
        @Composable
        get() = LocalIconSize.current
}
