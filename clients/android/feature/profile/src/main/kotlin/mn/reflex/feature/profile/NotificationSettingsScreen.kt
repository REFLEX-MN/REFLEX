package mn.reflex.feature.profile

import android.Manifest
import mn.reflex.core.common.findActivity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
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
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.Cancel
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.LocalOffer
import androidx.compose.material.icons.filled.ShoppingBag
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import mn.reflex.core.designsystem.component.ReflexScreenScaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.Alignment
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import androidx.core.app.NotificationManagerCompat
import mn.reflex.core.designsystem.component.ReflexLoadingSpinner
import mn.reflex.core.designsystem.component.ReflexScreenTopBar
import mn.reflex.core.designsystem.component.ReflexSwitch
import mn.reflex.core.designsystem.theme.ReflexColors
import mn.reflex.core.designsystem.theme.ReflexTheme

@Composable
fun NotificationSettingsScreen(
    viewModel: NotificationSettingsViewModel,
    onNotificationPermissionChanged: (Boolean) -> Unit = {},
    onBack: () -> Unit
) {
    val uiState by viewModel.uiState.collectAsState()
    val context = LocalContext.current
    val activity = context.findActivity()
    var notificationsGranted by remember { mutableStateOf(context.areNotificationsGranted()) }
    var showOpenSettings by remember { mutableStateOf(false) }
    val permissionLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { granted ->
        notificationsGranted = granted
        onNotificationPermissionChanged(granted)
        showOpenSettings = !granted && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            activity?.shouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS) == false
    }

    LaunchedEffect(context) {
        notificationsGranted = context.areNotificationsGranted()
    }
    LaunchedEffect(Unit) {
        viewModel.loadPreferences()
    }
    LaunchedEffect(notificationsGranted) {
        onNotificationPermissionChanged(notificationsGranted)
    }

    ReflexScreenScaffold(
        topBar = {
            ReflexScreenTopBar(
                title = "Мэдэгдэл",
                onBack = onBack,
                titleFontSize = 16.sp,
                titleLetterSpacing = 0.sp
            )
        }
    ) { padding ->
        Box(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .background(ReflexColors.BackgroundPrimary)
        ) {
                Column(
                    modifier = Modifier
                        .fillMaxSize()
                        .verticalScroll(rememberScrollState())
                        .padding(ReflexTheme.spacing.screenPadding)
                        .padding(bottom = 110.dp)
                ) {
                PermissionStatusCard(
                    granted = notificationsGranted,
                    showOpenSettings = showOpenSettings,
                    onRequestPermission = { permissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS) },
                    onOpenSettings = {
                        context.startActivity(
                            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                data = android.net.Uri.fromParts("package", context.packageName, null)
                            }
                        )
                    }
                )

                Spacer(Modifier.height(ReflexTheme.spacing.lg))
                NotificationSectionLabel("Мэдэгдлийн төрөл")
                Spacer(Modifier.height(ReflexTheme.spacing.sm))

                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(ReflexTheme.cornerRadius.medium))
                        .background(ReflexColors.BackgroundSecondary)
                ) {
                    NotificationToggleRow(
                        icon = Icons.Default.ShoppingBag,
                        iconTint = ReflexColors.TextPrimary,
                        title = "Захиалгын мэдээлэл",
                        checked = uiState.orders,
                        enabled = notificationsGranted,
                        onCheckedChange = {
                            if (notificationsGranted) {
                                viewModel.setOrders(it)
                            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                permissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
                            }
                        }
                    )
                    NotificationDivider()
                    NotificationToggleRow(
                        icon = Icons.Default.LocalOffer,
                        iconTint = ReflexColors.Warning,
                        title = "Урамшуулал",
                        checked = uiState.promos,
                        enabled = notificationsGranted,
                        onCheckedChange = {
                            if (notificationsGranted) {
                                viewModel.setPromos(it)
                            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                permissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
                            }
                        }
                    )
                    NotificationDivider()
                    NotificationToggleRow(
                        icon = Icons.Default.AutoAwesome,
                        iconTint = Color(0xFF8E44AD),
                        title = "Шинэ бүтээгдэхүүн",
                        checked = uiState.newArrivals,
                        enabled = notificationsGranted,
                        onCheckedChange = {
                            if (notificationsGranted) {
                                viewModel.setNewArrivals(it)
                            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                permissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
                            }
                        }
                    )
                }

                Spacer(Modifier.height(ReflexTheme.spacing.md))
                InfoCard()
            }

            if (uiState.isLoading) {
                ReflexLoadingSpinner(
                    color = ReflexColors.TextPrimary,
                    spinnerSize = 32.dp,
                    modifier = Modifier.align(Alignment.Center)
                )
            }
        }
    }
}

@Composable
private fun PermissionStatusCard(
    granted: Boolean,
    showOpenSettings: Boolean,
    onRequestPermission: () -> Unit,
    onOpenSettings: () -> Unit
) {
    val canRequestRuntimePermission = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU
    val actionInteractionSource = remember { MutableInteractionSource() }
    val action = if (canRequestRuntimePermission && !showOpenSettings) {
        onRequestPermission
    } else {
        onOpenSettings
    }

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(ReflexTheme.cornerRadius.medium))
            .background(ReflexColors.BackgroundSecondary)
            .padding(ReflexTheme.spacing.md),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(
            imageVector = if (granted) Icons.Default.CheckCircle else Icons.Default.Cancel,
            contentDescription = null,
            tint = if (granted) ReflexColors.Success else ReflexColors.TextSecondary,
            modifier = Modifier.size(20.dp)
        )
        Spacer(Modifier.width(ReflexTheme.spacing.sm))
        Column(modifier = Modifier.weight(1f)) {
            Text(
                if (granted) "Мэдэгдэл идэвхтэй" else "Мэдэгдэл идэвхгүй",
                fontSize = 15.sp,
                fontWeight = FontWeight.Medium,
                color = ReflexColors.TextPrimary
            )
            if (!granted) {
                Spacer(Modifier.height(2.dp))
                Text(
                    "Тохиргоо хэсгээс идэвхжүүлнэ үү",
                    fontSize = 12.sp,
                    color = ReflexColors.TextSecondary
                )
            }
        }
        if (!granted) {
            Text(
                text = "Идэвхжүүлэх",
                fontSize = 14.sp,
                fontWeight = FontWeight.Medium,
                color = ReflexColors.TextPrimary,
                modifier = Modifier.clickable(
                    interactionSource = actionInteractionSource,
                    indication = null,
                    onClick = action
                )
            )
        }
    }
}

@Composable
private fun NotificationSectionLabel(text: String) {
    Text(
        text,
        fontSize = 12.sp,
        fontWeight = FontWeight.Medium,
        letterSpacing = 2.sp,
        color = ReflexColors.TextSecondary
    )
}

@Composable
private fun NotificationDivider() {
    HorizontalDivider(
        modifier = Modifier.padding(start = 52.dp),
        thickness = 0.5.dp,
        color = ReflexColors.ReflexLightGray
    )
}

@Composable
private fun NotificationToggleRow(
    icon: ImageVector,
    iconTint: Color,
    title: String,
    checked: Boolean,
    enabled: Boolean,
    onCheckedChange: (Boolean) -> Unit
) {
    val haptic = LocalHapticFeedback.current

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .alpha(if (enabled) 1f else 0.45f)
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                enabled = enabled,
                onClick = {
                    haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                    onCheckedChange(!checked)
                }
            )
            .padding(horizontal = ReflexTheme.spacing.md, vertical = ReflexTheme.spacing.sm),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.weight(1f)) {
            Box(modifier = Modifier.size(24.dp), contentAlignment = Alignment.Center) {
                Icon(icon, contentDescription = null, tint = iconTint, modifier = Modifier.size(20.dp))
            }
            Spacer(Modifier.width(ReflexTheme.spacing.sm))
            Text(title, fontSize = 15.sp, color = ReflexColors.TextPrimary)
        }
        ReflexSwitch(
            checked = checked,
            enabled = enabled,
            onCheckedChange = { nextChecked ->
                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                onCheckedChange(nextChecked)
            }
        )
    }
}

@Composable
private fun InfoCard() {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(ReflexTheme.cornerRadius.medium))
            .background(ReflexColors.BackgroundSecondary)
            .padding(ReflexTheme.spacing.md),
        verticalAlignment = Alignment.Top
    ) {
        Icon(Icons.Default.Info, contentDescription = null, tint = ReflexColors.TextSecondary, modifier = Modifier.size(18.dp))
        Spacer(Modifier.width(ReflexTheme.spacing.sm))
        Text(
            "Мэдэгдэл хүлээн авахын тулд апп-ын тохиргооноос мэдэгдлийг зөвшөөрсөн байх шаардлагатай.",
            fontSize = 13.sp,
            lineHeight = 18.sp,
            color = ReflexColors.TextSecondary
        )
    }
}

private fun Context.areNotificationsGranted(): Boolean {
    return if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
        NotificationManagerCompat.from(this).areNotificationsEnabled()
    } else {
        ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.POST_NOTIFICATIONS
        ) == PackageManager.PERMISSION_GRANTED
    }
}
