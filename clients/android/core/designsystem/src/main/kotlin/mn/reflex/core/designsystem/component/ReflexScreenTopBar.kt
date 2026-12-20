package mn.reflex.core.designsystem.component

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import mn.reflex.core.designsystem.theme.ReflexColors
import mn.reflex.core.designsystem.theme.ReflexTheme

@Composable
fun ReflexScreenTopBar(
    title: String,
    modifier: Modifier = Modifier,
    onBack: (() -> Unit)? = null,
    onClose: (() -> Unit)? = null,
    titleFontSize: TextUnit = 14.sp,
    titleLetterSpacing: TextUnit = 3.sp,
    startContent: (@Composable BoxScope.() -> Unit)? = null,
    endContent: (@Composable BoxScope.() -> Unit)? = null
) {
    Box(
        modifier = modifier
            .fillMaxWidth()
            .background(ReflexColors.BackgroundPrimary)
            .statusBarsPadding()
            .height(56.dp)
            .padding(horizontal = ReflexTheme.spacing.sm),
        contentAlignment = Alignment.Center
    ) {
        if (startContent != null) {
            Box(
                modifier = Modifier.align(Alignment.CenterStart),
                contentAlignment = Alignment.CenterStart
            ) {
                startContent()
            }
        } else if (onBack != null) {
            ReflexIconAction(
                imageVector = Icons.AutoMirrored.Filled.KeyboardArrowLeft,
                contentDescription = "Буцах",
                tint = ReflexColors.TextPrimary,
                iconSize = 28.dp,
                onClick = onBack,
                modifier = Modifier.align(Alignment.CenterStart)
            )
        }

        Text(
            text = title,
            fontSize = titleFontSize,
            fontWeight = FontWeight.SemiBold,
            letterSpacing = titleLetterSpacing,
            color = ReflexColors.TextPrimary,
            modifier = Modifier.align(Alignment.Center)
        )

        if (endContent != null) {
            Box(
                modifier = Modifier.align(Alignment.CenterEnd),
                contentAlignment = Alignment.CenterEnd
            ) {
                endContent()
            }
        } else if (onClose != null) {
            ReflexIconAction(
                imageVector = Icons.Default.Close,
                contentDescription = "Хаах",
                tint = ReflexColors.TextSecondary,
                iconSize = 22.dp,
                onClick = onClose,
                modifier = Modifier.align(Alignment.CenterEnd)
            )
        }
    }
}

@Composable
fun ReflexIconAction(
    imageVector: ImageVector,
    contentDescription: String,
    tint: Color,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    iconSize: Dp = 24.dp
) {
    ReflexIconButton(onClick = onClick, modifier = modifier) {
        Icon(
            imageVector = imageVector,
            contentDescription = contentDescription,
            tint = tint,
            modifier = Modifier.size(iconSize)
        )
    }
}

@Composable
fun ReflexIconButton(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    content: @Composable BoxScope.() -> Unit
) {
    val interactionSource = remember { MutableInteractionSource() }

    Box(
        modifier = modifier
            .size(44.dp)
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                onClick = onClick
            ),
        contentAlignment = Alignment.Center,
        content = content
    )
}
