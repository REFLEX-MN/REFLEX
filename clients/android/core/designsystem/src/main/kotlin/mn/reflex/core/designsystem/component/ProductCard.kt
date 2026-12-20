package mn.reflex.core.designsystem.component

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import mn.reflex.core.designsystem.theme.ReflexColors

/** Square image, saved marker, name and price: shared with the iOS mosaic grid. */
@Composable
fun ProductCard(
    name: String,
    imageUrl: String?,
    price: String,
    salePrice: String? = null,
    discountPercentage: Int? = null,
    isSoldOut: Boolean = false,
    isFavorite: Boolean = false,
    onRemoveFavorite: () -> Unit = {},
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    Column(modifier.fillMaxWidth().background(ReflexColors.BackgroundPrimary)
        .semantics { contentDescription = "$name, ${salePrice ?: price}" }
        .reflexClickable(onClick = onClick)) {
        Box(Modifier.fillMaxWidth().aspectRatio(1f).clipToBounds()) {
            CachedImage(url = imageUrl, contentDescription = null, targetSizePx = ThumbnailSizePx,
                modifier = Modifier.fillMaxSize())
            discountPercentage?.takeIf { it > 0 }?.let {
                SaleBadge(percentage = it, modifier = Modifier.align(Alignment.TopStart).padding(8.dp))
            }
            if (isFavorite) {
                Box(Modifier.align(Alignment.TopEnd).padding(2.dp).size(34.dp)
                    .reflexClickable(onClick = onRemoveFavorite)
                    .semantics { contentDescription = "Хадгалснаас хасах" }, contentAlignment = Alignment.Center) {
                    Icon(Icons.Default.Favorite, contentDescription = null,
                        tint = androidx.compose.ui.graphics.Color.White,
                        modifier = Modifier.size(22.dp).background(ReflexColors.BrandRed).padding(5.dp))
                }
            }
        }
        Column(Modifier.padding(start = 11.dp, end = 11.dp, top = 12.dp, bottom = 11.dp),
            verticalArrangement = Arrangement.spacedBy(7.dp)) {
            Text(name, fontSize = 14.sp, fontWeight = FontWeight.SemiBold,
                color = ReflexColors.TextPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (isSoldOut) {
                Text("Дууссан", fontSize = 13.sp, color = ReflexColors.TextSecondary)
                Text(price, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = ReflexColors.TextSecondary)
            } else PriceText(price = price, salePrice = salePrice)
        }
    }
}
