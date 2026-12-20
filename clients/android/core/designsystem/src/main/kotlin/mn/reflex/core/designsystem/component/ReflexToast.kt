package mn.reflex.core.designsystem.component

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Error
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import mn.reflex.core.designsystem.theme.ReflexColors
import mn.reflex.core.designsystem.theme.ReflexTheme

data class ReflexToastMessage(
    val message: String,
    val type: ReflexToastType,
    val durationMillis: Long = 3000L,
    val id: Long = System.nanoTime()
)

enum class ReflexToastType(
    val icon: ImageVector,
    val color: Color,
    val backgroundColor: Color
) {
    Success(
        icon = Icons.Default.CheckCircle,
        color = ReflexColors.Success,
        backgroundColor = ReflexColors.Success.copy(alpha = 0.1f)
    ),
    // Error toasts are gray: red is reserved for sale/live/armed/Ирлээ/Event.
    Error(
        icon = Icons.Default.Error,
        color = ReflexColors.TextSecondary,
        backgroundColor = ReflexColors.TextSecondary.copy(alpha = 0.1f)
    ),
    Warning(
        icon = Icons.Default.Warning,
        color = ReflexColors.Warning,
        backgroundColor = ReflexColors.Warning.copy(alpha = 0.1f)
    ),
    Info(
        icon = Icons.Default.Info,
        color = Color(0xFF007AFF),
        backgroundColor = Color(0x1A007AFF)
    )
}

@Composable
fun ReflexToastHost(
    toast: ReflexToastMessage?,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier
) {
    LaunchedEffect(toast?.id) {
        val currentToast = toast ?: return@LaunchedEffect
        delay(currentToast.durationMillis)
        onDismiss()
    }

    AnimatedVisibility(
        visible = toast != null,
        enter = slideInVertically(
            animationSpec = spring(
                dampingRatio = 0.8f,
                stiffness = Spring.StiffnessMediumLow
            ),
            initialOffsetY = { -it }
        ) + fadeIn(),
        exit = slideOutVertically(targetOffsetY = { -it }) + fadeOut(),
        modifier = modifier
    ) {
        toast?.let { currentToast ->
            ReflexToastView(
                toast = currentToast,
                onDismiss = onDismiss
            )
        }
    }
}

@Composable
private fun ReflexToastView(
    toast: ReflexToastMessage,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier
) {
    Row(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = ReflexTheme.spacing.screenPadding)
            .clip(RoundedCornerShape(ReflexTheme.cornerRadius.medium))
            .background(ReflexColors.Surface)
            .background(toast.type.backgroundColor)
            .border(
                width = 1.dp,
                color = toast.type.color.copy(alpha = 0.3f),
                shape = RoundedCornerShape(ReflexTheme.cornerRadius.medium)
            )
            .padding(horizontal = ReflexTheme.spacing.md, vertical = ReflexTheme.spacing.sm),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(
            imageVector = toast.type.icon,
            contentDescription = null,
            tint = toast.type.color,
            modifier = Modifier.size(20.dp)
        )

        Text(
            text = toast.message,
            fontSize = 14.sp,
            lineHeight = 18.sp,
            fontWeight = FontWeight.Medium,
            color = ReflexColors.TextPrimary,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier
                .weight(1f)
                .padding(horizontal = ReflexTheme.spacing.sm)
        )

        ReflexToastDismissButton(onDismiss = onDismiss)
    }
}

@Composable
private fun ReflexToastDismissButton(onDismiss: () -> Unit) {
    val interactionSource = remember { MutableInteractionSource() }

    Box(
        modifier = Modifier
            .size(28.dp)
            .clip(RoundedCornerShape(14.dp))
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                onClick = onDismiss
            ),
        contentAlignment = Alignment.Center
    ) {
        Icon(
            imageVector = Icons.Default.Close,
            contentDescription = "Хаах",
            tint = ReflexColors.TextSecondary,
            modifier = Modifier.size(14.dp)
        )
    }
}
