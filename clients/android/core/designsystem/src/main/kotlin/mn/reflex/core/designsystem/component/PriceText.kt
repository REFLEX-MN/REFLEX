package mn.reflex.core.designsystem.component

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import mn.reflex.core.designsystem.theme.ReflexColors
import mn.reflex.core.designsystem.theme.ReflexTheme

@Composable
fun PriceText(
    price: String,
    salePrice: String? = null,
    modifier: Modifier = Modifier,
    large: Boolean = false
) {
    val fontSize = if (large) 18.sp else 15.sp

    if (salePrice != null) {
        Row(
            modifier = modifier,
            horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.xs),
            verticalAlignment = Alignment.CenterVertically
        ) {
            // Sale price stays white; the red sale badge carries the signal.
            Text(
                text = salePrice,
                style = TextStyle(
                    fontSize = fontSize,
                    fontWeight = FontWeight.Bold,
                    color = ReflexColors.TextPrimary
                )
            )
            Text(
                text = price,
                style = TextStyle(
                    fontSize = if (large) 14.sp else 13.sp,
                    color = ReflexColors.TextSecondary,
                    textDecoration = TextDecoration.LineThrough
                )
            )
        }
    } else {
        Text(
            text = price,
            modifier = modifier,
            style = TextStyle(
                fontSize = fontSize,
                fontWeight = FontWeight.Bold,
                color = ReflexColors.TextPrimary
            )
        )
    }
}
