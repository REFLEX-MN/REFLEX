package mn.reflex.core.designsystem.component

import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.PlatformTextStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import mn.reflex.core.designsystem.theme.ReflexColors

/**
 * The v2.1 "REFLEX" wordmark: Helvetica-compatible Arimo Bold Italic with tight
 * (-0.02em) letter spacing. No condensed scale-transform hacks. Used in the
 * app header, the shop menu header and the launch splash.
 */
@Composable
fun ReflexWordmark(
    modifier: Modifier = Modifier,
    fontSize: TextUnit = 33.sp,
    color: Color = ReflexColors.TextPrimary
) {
    Text(
        text = "REFLEX",
        style = TextStyle(
            fontFamily = mn.reflex.core.designsystem.theme.ReflexWordmarkFont,
            fontWeight = FontWeight.Bold,
            fontStyle = FontStyle.Italic,
            fontSize = fontSize,
            letterSpacing = (-0.02).em,
            color = color,
            platformStyle = PlatformTextStyle(includeFontPadding = false)
        ),
        maxLines = 1,
        modifier = modifier
    )
}
