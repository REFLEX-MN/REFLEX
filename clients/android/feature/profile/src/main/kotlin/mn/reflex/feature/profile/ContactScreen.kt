package mn.reflex.feature.profile

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.PhoneForwarded
import androidx.compose.material.icons.filled.AccessTime
import androidx.compose.material.icons.filled.ArrowOutward
import androidx.compose.material.icons.filled.LocationOn
import androidx.compose.material.icons.filled.Map
import androidx.compose.material.icons.filled.Phone
import androidx.compose.material.icons.filled.Public
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import mn.reflex.core.designsystem.component.ReflexScreenScaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import mn.reflex.core.common.StorefrontInfo
import mn.reflex.core.designsystem.component.ReflexScreenTopBar
import mn.reflex.core.designsystem.theme.ReflexColors
import mn.reflex.core.designsystem.theme.ReflexTheme

@Composable
fun ContactScreen(onBack: () -> Unit) {
    val context = LocalContext.current

    ReflexScreenScaffold(
        topBar = {
            ReflexScreenTopBar(
                title = "Холбоо барих",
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
            ContactSection {
                ContactItem(
                    icon = Icons.Default.Phone,
                    label = "Утас",
                    value = StorefrontInfo.PHONE,
                    trailingIcon = Icons.AutoMirrored.Filled.PhoneForwarded
                ) {
                    context.startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:${StorefrontInfo.PHONE}")))
                }
                ContactDivider()
                ContactItem(Icons.Default.Public, "Facebook", StorefrontInfo.FACEBOOK_PAGE) {
                    context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(StorefrontInfo.FACEBOOK_PAGE)))
                }
                ContactDivider()
                ContactItem(
                    icon = Icons.Default.LocationOn,
                    label = "Хаяг",
                    value = StorefrontInfo.ADDRESS,
                    valueEmphasized = false
                ) {
                    context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(StorefrontInfo.GOOGLE_MAPS_URL)))
                }
                ContactDivider()
                ContactItem(Icons.Default.Map, "Google Maps", StorefrontInfo.GOOGLE_MAPS_SHARE_URL) {
                    context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(StorefrontInfo.GOOGLE_MAPS_URL)))
                }
            }

            Spacer(Modifier.height(ReflexTheme.spacing.lg))

            ContactSection {
                ContactItem(
                    icon = Icons.Default.AccessTime,
                    label = "Ажлын цаг",
                    value = StorefrontInfo.BUSINESS_HOURS,
                    valueEmphasized = false
                )
            }
        }
    }
}

@Composable
private fun ContactSection(content: @Composable () -> Unit) {
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(ReflexTheme.cornerRadius.medium))
            .background(ReflexColors.BackgroundSecondary)
    ) {
        Column(content = { content() })
    }
}

@Composable
private fun ContactDivider() {
    HorizontalDivider(
        modifier = Modifier.padding(start = 52.dp),
        thickness = 0.5.dp,
        color = ReflexColors.ReflexLightGray
    )
}

@Composable
private fun ContactItem(
    icon: ImageVector,
    label: String,
    value: String,
    valueEmphasized: Boolean = true,
    trailingIcon: ImageVector = Icons.Default.ArrowOutward,
    onClick: (() -> Unit)? = null
) {
    val interactionSource = remember { MutableInteractionSource() }
    val haptic = LocalHapticFeedback.current

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .then(
                if (onClick != null) {
                    Modifier.clickable(
                        interactionSource = interactionSource,
                        indication = null,
                        onClick = {
                            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            onClick()
                        }
                    )
                } else {
                    Modifier
                }
            )
            .padding(horizontal = ReflexTheme.spacing.md, vertical = ReflexTheme.spacing.xxs),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(
            modifier = Modifier.width(24.dp),
            contentAlignment = Alignment.Center
        ) {
            Icon(
                icon,
                null,
                tint = ReflexColors.TextPrimary,
                modifier = Modifier.size(18.dp)
            )
        }
        Spacer(Modifier.width(16.dp))
        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(2.dp)
        ) {
            Text(label, fontSize = 12.sp, color = ReflexColors.TextSecondary)
            Text(
                value,
                fontSize = 15.sp,
                fontWeight = if (valueEmphasized) FontWeight.Medium else FontWeight.Normal,
                color = ReflexColors.TextPrimary,
                lineHeight = 20.sp
            )
        }
        if (onClick != null) {
            Spacer(Modifier.width(10.dp))
            Icon(trailingIcon, null, tint = ReflexColors.TextPrimary, modifier = Modifier.size(14.dp))
        }
    }
}
