package mn.reflex.feature.checkout

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import mn.reflex.core.designsystem.theme.ReflexColors
import mn.reflex.core.designsystem.theme.PlayfairDisplay
import mn.reflex.core.designsystem.theme.ReflexTheme
import mn.reflex.core.domain.model.formatAsMoney

@Composable
fun OrderConfirmationScreen(
    orderId: String,
    amount: Long,
    deliveryOption: String,
    onDone: () -> Unit
) {
    var appeared by remember { mutableStateOf(false) }
    val iconScale by animateFloatAsState(
        targetValue = if (appeared) 1f else 0.5f,
        animationSpec = spring(),
        label = "orderConfirmationIconScale"
    )
    val contentAlpha by animateFloatAsState(
        targetValue = if (appeared) 1f else 0f,
        animationSpec = spring(),
        label = "orderConfirmationContentAlpha"
    )
    val contentOffset by animateFloatAsState(
        targetValue = if (appeared) 0f else 20f,
        animationSpec = spring(),
        label = "orderConfirmationContentOffset"
    )

    LaunchedEffect(Unit) {
        delay(200)
        appeared = true
    }

    Column(
        modifier = Modifier
            .testTag("order-confirmation-screen")
            .fillMaxSize()
            .background(ReflexColors.BackgroundPrimary)
            .navigationBarsPadding()
            .padding(horizontal = ReflexTheme.spacing.screenPadding, vertical = 32.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center
    ) {
        Spacer(Modifier.weight(1f))

        Box(
            modifier = Modifier
                .size(120.dp)
                .scale(iconScale)
                .alpha(contentAlpha)
                .background(ReflexColors.Success.copy(alpha = 0.10f), CircleShape),
            contentAlignment = Alignment.Center
        ) {
            Icon(
                Icons.Default.CheckCircle,
                null,
                tint = ReflexColors.Success,
                modifier = Modifier.size(60.dp)
            )
        }

        Spacer(Modifier.height(28.dp))
        Column(
            modifier = Modifier
                .alpha(contentAlpha)
                .offset(y = contentOffset.dp),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Text(
                "Захиалга амжилттай!",
                fontFamily = PlayfairDisplay,
                fontSize = 28.sp,
                fontWeight = FontWeight.Normal,
                textAlign = TextAlign.Center
            )
        }
        Spacer(Modifier.height(8.dp))
        Text(
            "Захиалгын дугаар: #${orderId.take(8).uppercase()}",
            color = ReflexColors.TextSecondary,
            fontSize = 14.sp
        )

        Spacer(Modifier.height(ReflexTheme.spacing.lg))

        Column(
            modifier = Modifier.alpha(contentAlpha),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Text(
                "Нийт: ${amount.formatAsMoney()}",
                fontSize = 18.sp,
                fontWeight = FontWeight.Bold,
                color = ReflexColors.TextPrimary
            )
            Spacer(Modifier.height(ReflexTheme.spacing.xs))

            Text(
                if (deliveryOption.equals("pickup", ignoreCase = true)) {
                    "Дэлгүүрээс авах боломжтой"
                } else {
                    "Хүргэлтэнд гарах хугацаа: 1-3 хоног"
                },
                color = ReflexColors.TextSecondary,
                fontSize = 13.sp
            )
        }

        Spacer(Modifier.weight(1f))

        OrderConfirmationDoneButton(
            onClick = onDone,
            modifier = Modifier
                .fillMaxWidth()
                .height(52.dp)
                .alpha(contentAlpha)
        )
    }
}

@Composable
private fun OrderConfirmationDoneButton(
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    val interactionSource = remember { MutableInteractionSource() }
    val isPressed by interactionSource.collectIsPressedAsState()
    val pressScale by animateFloatAsState(
        targetValue = if (isPressed) 0.98f else 1f,
        animationSpec = spring(stiffness = 800f, dampingRatio = 0.85f),
        label = "orderConfirmationDonePressScale"
    )

    Box(
        modifier = modifier
            .scale(pressScale)
            .clip(RoundedCornerShape(ReflexTheme.cornerRadius.medium))
            .background(ReflexColors.TextPrimary)
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                onClick = onClick
            ),
        contentAlignment = Alignment.Center
    ) {
        Text(
            "ДУУСГАХ",
            color = ReflexColors.BackgroundPrimary,
            fontSize = 15.sp,
            fontWeight = FontWeight.SemiBold,
            letterSpacing = 2.sp,
            textAlign = TextAlign.Center
        )
    }
}
