package mn.reflex.core.designsystem.theme

import androidx.compose.runtime.MutableState
import androidx.compose.runtime.staticCompositionLocalOf

enum class ReflexAppearance(val label: String) {
    DARK("Хар"), LIGHT("Цагаан"), SYSTEM("Системийн")
}

val LocalReflexAppearance = staticCompositionLocalOf<MutableState<ReflexAppearance>> {
    error("Appearance must be read inside ReflexTheme")
}
