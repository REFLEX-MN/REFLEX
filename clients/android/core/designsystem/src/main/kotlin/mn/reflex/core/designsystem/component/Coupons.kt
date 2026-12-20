package mn.reflex.core.designsystem.component

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import mn.reflex.core.designsystem.theme.ReflexColors

// Coupon pieces from the A2 mock: red-bordered cards, the "Авах" bar, the
// dashed product coupon line and the red "Купон" total line. Brand red is the
// coupon accent, like the sale badge.

/** Non-breaking hyphen so "150,000₮-с" never wraps before "с". */
private fun String.keepHyphens() = replace("-", "‑")

/**
 * Red "Авах" bar when [onClaim] is set; otherwise [label] as plain text, red
 * when [claimed] ("Авсан ✓") and gray for used or sold out.
 */
@Composable
fun CouponClaimButton(
    label: String,
    claimed: Boolean,
    onClaim: (() -> Unit)?,
    modifier: Modifier = Modifier,
    compact: Boolean = false
) {
    val ink = when {
        onClaim != null -> Color.White
        claimed -> ReflexColors.BrandRed
        else -> ReflexColors.TextSecondary
    }
    Text(
        text = label,
        color = ink,
        fontSize = if (compact) 13.sp else 12.sp,
        fontWeight = FontWeight.Bold,
        textAlign = TextAlign.Center,
        maxLines = 1,
        modifier = modifier
            .then(if (onClaim != null) Modifier.background(ReflexColors.BrandRed) else Modifier)
            .then(
                if (onClaim != null) {
                    Modifier
                        .semantics { role = Role.Button; contentDescription = "Купон авах" }
                        .reflexClickable(onClick = onClaim)
                } else Modifier
            )
            .padding(horizontal = if (compact) 10.dp else 0.dp, vertical = 3.dp)
    )
}

/** Mock A2 .cpn card: "-5,000₮ / 50,000₮-с дээш / [Авах]" inside a red hairline. */
@Composable
fun CouponCard(
    headline: String,
    condition: String,
    buttonLabel: String,
    claimed: Boolean,
    onClaim: (() -> Unit)?,
    modifier: Modifier = Modifier
) {
    Column(
        modifier = modifier
            .border(1.dp, ReflexColors.BrandRed)
            .padding(7.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(3.dp)
    ) {
        Text(headline, color = ReflexColors.BrandRed, fontSize = 17.sp, fontWeight = FontWeight.ExtraBold, maxLines = 1)
        Text(
            condition.keepHyphens(), color = ReflexColors.TextPrimary, fontSize = 12.sp, maxLines = 2,
            textAlign = TextAlign.Center, minLines = 2
        )
        CouponClaimButton(buttonLabel, claimed, onClaim, Modifier.fillMaxWidth().padding(top = 3.dp))
    }
}

/** Mock A1 .cpn: dashed red line under the product price with Авах (or Авсан ✓) at the end. */
@Composable
fun ProductCouponLine(
    headline: String,
    text: String,
    buttonLabel: String,
    claimed: Boolean,
    onClaim: (() -> Unit)?,
    modifier: Modifier = Modifier
) {
    val red = ReflexColors.BrandRed
    Row(
        modifier = modifier
            .fillMaxWidth()
            .drawBehind {
                val stroke = 1.dp.toPx()
                drawRect(
                    color = red,
                    topLeft = androidx.compose.ui.geometry.Offset(stroke / 2, stroke / 2),
                    size = androidx.compose.ui.geometry.Size(size.width - stroke, size.height - stroke),
                    style = Stroke(width = stroke, pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 3.dp.toPx())))
                )
            }
            .padding(horizontal = 11.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(headline, color = red, fontSize = 14.sp, fontWeight = FontWeight.Bold, maxLines = 1)
        Spacer(Modifier.width(6.dp))
        Text(
            text.keepHyphens(), color = ReflexColors.TextPrimary, fontSize = 13.sp, maxLines = 2,
            overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f)
        )
        Spacer(Modifier.width(6.dp))
        CouponClaimButton(buttonLabel, claimed, onClaim, compact = true)
    }
}

/** Red "Купон -21,000₮" line in the cart and checkout totals; hidden when [savingsText] is null. */
@Composable
fun CouponSavingsRow(savingsText: String?, modifier: Modifier = Modifier) {
    savingsText ?: return
    Row(modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
        Text("Купон", color = ReflexColors.BrandRed, fontSize = 15.sp)
        Text(savingsText, color = ReflexColors.BrandRed, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
    }
}
