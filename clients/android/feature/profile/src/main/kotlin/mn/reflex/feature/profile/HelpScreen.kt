package mn.reflex.feature.profile

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import mn.reflex.core.designsystem.component.ReflexScreenScaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.Alignment
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import mn.reflex.core.designsystem.component.ReflexScreenTopBar
import mn.reflex.core.designsystem.theme.ReflexColors
import mn.reflex.core.designsystem.theme.ReflexTheme

@Composable
fun HelpScreen(onBack: () -> Unit) {
    ReflexScreenScaffold(
        topBar = {
            ReflexScreenTopBar(
                title = "Тусламж",
                onBack = onBack,
                titleFontSize = 16.sp,
                titleLetterSpacing = 0.sp
            )
        }
    ) { padding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .background(ReflexColors.BackgroundPrimary)
                .verticalScroll(rememberScrollState())
                .padding(ReflexTheme.spacing.screenPadding)
                .padding(bottom = 110.dp)
        ) {
            Text(
                "Түгээмэл асуултууд",
                fontSize = 12.sp,
                fontWeight = FontWeight.Medium,
                color = ReflexColors.TextSecondary,
                modifier = Modifier.padding(start = 4.dp)
            )
            Spacer(Modifier.height(ReflexTheme.spacing.sm))
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(ReflexTheme.cornerRadius.medium))
                    .background(ReflexColors.BackgroundSecondary)
            ) {
                Column {
                    HelpItem(
                        "Хэрхэн захиалга өгөх вэ?",
                        "Бүтээгдэхүүнээ сонгоод размер сонгон сагсанд нэмнэ үү. Дараа нь төлбөрөө төлж захиалгаа баталгаажуулна уу."
                    )
                    HorizontalDivider(
                        modifier = Modifier.padding(start = 16.dp),
                        thickness = 0.5.dp,
                        color = ReflexColors.ReflexLightGray
                    )
                    HelpItem(
                        "Буцаалт хэрхэн хийх вэ?",
                        "Худалдан авалт хийснээс хойш 7 хоногийн дотор бүтээгдэхүүнийг буцаах боломжтой. Манай дэлгүүрт биечлэн хандана уу."
                    )
                    HorizontalDivider(
                        modifier = Modifier.padding(start = 16.dp),
                        thickness = 0.5.dp,
                        color = ReflexColors.ReflexLightGray
                    )
                    HelpItem("Хүргэлтийн хугацаа хэд вэ?", "Улаанбаатар хотод 1-3 өдрийн хугацаанд хүргэнэ.")
                }
            }
        }
    }
}

@Composable
private fun HelpItem(question: String, answer: String) {
    val expanded = remember { mutableStateOf(false) }
    val interactionSource = remember { MutableInteractionSource() }
    val chevronRotation by animateFloatAsState(
        targetValue = if (expanded.value) 180f else 0f,
        animationSpec = tween(durationMillis = 180),
        label = "helpChevronRotation"
    )

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(
                interactionSource = interactionSource,
                indication = null
            ) {
                expanded.value = !expanded.value
            }
            .padding(horizontal = ReflexTheme.spacing.md, vertical = ReflexTheme.spacing.xxs)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                question,
                modifier = Modifier.weight(1f),
                fontSize = 15.sp,
                fontWeight = FontWeight.Medium,
                color = ReflexColors.TextPrimary
            )
            Icon(
                Icons.Default.KeyboardArrowDown,
                contentDescription = null,
                tint = ReflexColors.TextSecondary,
                modifier = Modifier
                    .size(14.dp)
                    .rotate(chevronRotation)
            )
        }
        AnimatedVisibility(
            visible = expanded.value,
            enter = expandVertically(animationSpec = tween(180)) + fadeIn(animationSpec = tween(120)),
            exit = shrinkVertically(animationSpec = tween(160)) + fadeOut(animationSpec = tween(120))
        ) {
            Text(
                answer,
                color = ReflexColors.TextSecondary,
                fontSize = 14.sp,
                lineHeight = 18.sp,
                modifier = Modifier.padding(top = ReflexTheme.spacing.xxs)
            )
        }
    }
}
