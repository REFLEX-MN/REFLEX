package mn.reflex.core.designsystem.component

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import mn.reflex.core.designsystem.theme.ReflexColors

/**
 * The REFLEX "-N%" sale badge: a sharp brand-red rectangle with a white label
 * (0.5 letter spacing). One of the few allowed uses of brand red.
 */
@Composable
fun SaleBadge(
    percentage: Int,
    modifier: Modifier = Modifier,
    fontSize: TextUnit = 11.sp
) {
    Text(
        text = "-$percentage%",
        color = androidx.compose.ui.graphics.Color.White,
        fontSize = fontSize,
        fontWeight = FontWeight.Bold,
        letterSpacing = 0.5.sp,
        modifier = modifier
            .background(ReflexColors.Sale)
            .padding(horizontal = 6.dp, vertical = 3.dp)
            .semantics { contentDescription = "$percentage хувийн хямдрал" }
    )
}
