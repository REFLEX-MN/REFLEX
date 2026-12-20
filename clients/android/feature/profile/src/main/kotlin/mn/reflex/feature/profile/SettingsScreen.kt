package mn.reflex.feature.profile

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.ui.semantics.Role
import mn.reflex.core.designsystem.theme.LocalReflexAppearance
import mn.reflex.core.designsystem.theme.ReflexAppearance
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import mn.reflex.core.designsystem.component.ReflexAlertDialog
import mn.reflex.core.designsystem.component.ReflexScreenTopBar
import mn.reflex.core.designsystem.component.ScreenHeader
import mn.reflex.core.designsystem.theme.ReflexColors

@Composable
fun SettingsScreen(viewModel: ProfileViewModel, appVersionName: String, onBack: () -> Unit,
    onNotifications: () -> Unit, onHelp: () -> Unit, onContact: () -> Unit,
    onTerms: () -> Unit, onPrivacy: () -> Unit) {
    val state by viewModel.uiState.collectAsState()
    val appearance = LocalReflexAppearance.current
    var confirmDelete by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxSize().background(ReflexColors.BackgroundPrimary)) {
        ReflexScreenTopBar(title = "", onBack = onBack)
        Column(Modifier.verticalScroll(rememberScrollState()).padding(bottom = 85.dp)) {
            Text("Тохиргоо", fontSize = 20.sp, fontWeight = androidx.compose.ui.text.font.FontWeight.Bold, color = ReflexColors.TextPrimary,
                modifier = Modifier.padding(start = 17.dp, end = 17.dp, top = 8.dp, bottom = 12.dp))
            Box(Modifier.fillMaxWidth().height(1.dp).background(ReflexColors.Hairline))
            ProfileRow("Мэдэгдэл", onClick = onNotifications)
            ProfileRow("Тусламж", onClick = onHelp)
            ProfileRow("Холбоо барих", onClick = onContact)
            ProfileRow("Үйлчилгээний нөхцөл", onClick = onTerms)
            Column(Modifier.padding(horizontal = 17.dp, vertical = 16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("ГАДААД ТӨРХ", fontSize = 12.sp, letterSpacing = 1.2.sp, color = ReflexColors.TextSecondary)
                Row(Modifier.fillMaxWidth().selectableGroup(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    ReflexAppearance.entries.forEach { option ->
                        val selected = appearance.value == option
                        Box(Modifier.weight(1f).heightIn(min = 44.dp)
                            .border(1.dp, if (selected) ReflexColors.TextPrimary else ReflexColors.Hairline)
                            .selectable(selected, role = Role.RadioButton) { appearance.value = option }, contentAlignment = Alignment.Center) {
                            Text(option.label, fontSize = 14.sp,
                                fontWeight = if (selected) androidx.compose.ui.text.font.FontWeight.Bold else androidx.compose.ui.text.font.FontWeight.Medium,
                                color = if (selected) ReflexColors.TextPrimary else ReflexColors.TextSecondary)
                        }
                    }
                }
            }
            if (state.isAuthenticated) ProfileRow(
                if (state.isDeletingAccount) "Устгаж байна..." else "Бүртгэл устгах",
                onClick = { if (!state.isDeletingAccount) confirmDelete = true }, showChevron = false)
            Text("v$appVersionName", color = ReflexColors.TextSecondary, fontSize = 12.sp,
                modifier = Modifier.align(Alignment.CenterHorizontally).padding(top = 24.dp))
        }
    }
    if (confirmDelete) ReflexAlertDialog(
        title = "Бүртгэл устгах уу?",
        message = "Таны профайл, хадгалсан хаяг, мэдэгдэл, сэтгэгдэл устна. Захиалгын бүртгэл үйлчилгээний зорилгоор нэргүй хадгалагдана.",
        confirmText = "Бүртгэл устгах", dismissText = "Болих",
        onConfirm = { confirmDelete = false; viewModel.deleteAccount() },
        onDismissAction = { confirmDelete = false }, onDismissRequest = { confirmDelete = false },
        confirmColor = ReflexColors.TextSecondary)
    state.deleteAccountError?.let { error ->
        ReflexAlertDialog(title = "Устгаж чадсангүй", message = error, confirmText = "OK",
            onConfirm = viewModel::clearDeleteAccountError, onDismissRequest = viewModel::clearDeleteAccountError)
    }
    if (state.accountDeleted) ReflexAlertDialog(title = "Бүртгэл устлаа", message = "Та апп-аас гарсан байна.",
        confirmText = "OK", onConfirm = { viewModel.clearAccountDeleted(); onBack() },
        onDismissRequest = { viewModel.clearAccountDeleted(); onBack() })
}
