package mn.reflex.feature.profile

import androidx.compose.foundation.background
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import mn.reflex.core.designsystem.component.*
import mn.reflex.core.designsystem.theme.ReflexColors
import mn.reflex.core.domain.model.StockAlertStatus

@Composable
fun ProfileScreen(
    viewModel: ProfileViewModel,
    onLogin: () -> Unit,
    onOrders: () -> Unit,
    onFavorites: () -> Unit,
    onAddress: () -> Unit,
    onSettings: () -> Unit,
    onProduct: (String) -> Unit,
    showOrdersHint: Boolean = false
) {
    val state by viewModel.uiState.collectAsState()
    val alerts by viewModel.stockAlertLines.collectAsState()
    LaunchedEffect(Unit) { viewModel.trackScreen() }
    Column(Modifier.fillMaxSize().background(ReflexColors.BackgroundPrimary).statusBarsPadding()
        .verticalScroll(rememberScrollState()).padding(bottom = 85.dp)) {
        val phone = state.user?.phone?.removePrefix("+976").orEmpty()
        val title = state.user?.fullName?.takeIf { it.isNotBlank() }
            ?: if (phone.length == 8) "${phone.take(4)} ${phone.takeLast(4)}" else phone.ifBlank { "Профайл" }
        ScreenHeader(title)
        if (!state.isAuthenticated) {
            Column(Modifier.padding(horizontal = 17.dp, vertical = 24.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(16.dp)) {
                Text("Тавтай морил", fontSize = 24.sp, fontWeight = FontWeight.Bold, color = ReflexColors.TextPrimary)
                Text("Захиалгаа хянах, хаягаа хадгалахын тулд нэвтэрнэ үү", fontSize = 14.sp,
                    color = ReflexColors.TextSecondary, textAlign = TextAlign.Center)
                ProfileAction("Нэвтрэх", onLogin)
            }
        }
        HorizontalDivider(color = ReflexColors.Hairline)
        ProfileRow("Захиалгууд", if (showOrdersHint) "Шинэ явц байна" else null, onOrders)
        ProfileRow("Хадгалсан", onClick = onFavorites)
        if (alerts.isNotEmpty()) {
            Text("МЭДЭГДЭЛ ХҮЛЭЭЖ БУЙ", fontSize = 12.sp, letterSpacing = 1.2.sp,
                color = ReflexColors.TextSecondary, modifier = Modifier.padding(20.dp))
            alerts.forEach { line ->
                val arrived = line.alert.status == StockAlertStatus.TRIGGERED
                val status = if (!arrived) "Идэвхтэй" else line.alert.triggeredAtMillis?.let {
                    "Ирсэн · ${java.text.SimpleDateFormat("MM.dd", java.util.Locale.ROOT).format(java.util.Date(it))}"
                } ?: "Ирсэн"
                Column {
                    Row(Modifier.fillMaxWidth().then(if (arrived) Modifier.reflexClickable { onProduct(line.alert.productId) } else Modifier)
                        .padding(horizontal = 17.dp, vertical = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                            Text("${line.name} · ${line.alert.size.displayName}", fontSize = 15.5.sp, color = ReflexColors.TextPrimary, maxLines = 1)
                            Text(status, fontSize = 13.sp, color = ReflexColors.TextSecondary)
                        }
                        if (arrived) Text("›", fontSize = 20.sp, color = ReflexColors.TabInactive)
                        else Box(Modifier.size(6.dp).background(ReflexColors.BrandRed, CircleShape))
                    }
                    HorizontalDivider(color = ReflexColors.Hairline)
                }
            }
        }
        Spacer(Modifier.height(12.dp))
        ProfileRow("Хаяг", onClick = onAddress)
        ProfileRow("Тохиргоо", onClick = onSettings)
        if (state.isAuthenticated) ProfileRow("Гарах", onClick = viewModel::signOut, showChevron = false)
    }
}

@Composable
internal fun ProfileRow(title: String, note: String? = null, onClick: () -> Unit, showChevron: Boolean = true) {
    Column {
        Row(Modifier.fillMaxWidth().reflexClickable(onClick = onClick).padding(horizontal = 17.dp, vertical = 19.dp),
            verticalAlignment = Alignment.CenterVertically) {
            Text(title, fontSize = 16.5.sp, color = ReflexColors.TextPrimary)
            if (note != null) Text(" · $note", fontSize = 13.sp, color = ReflexColors.TextSecondary,
                modifier = Modifier.weight(1f), maxLines = 1)
            else Spacer(Modifier.weight(1f))
            if (showChevron) Text("›", fontSize = 20.sp, color = ReflexColors.TabInactive)
        }
        HorizontalDivider(thickness = 1.dp, color = ReflexColors.Hairline)
    }
}

@Composable
internal fun ProfileAction(title: String, onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true) {
    Text(title, fontSize = 17.sp, color = if (enabled) ReflexColors.BackgroundPrimary else ReflexColors.TextSecondary,
        textAlign = TextAlign.Center,
        modifier = modifier.fillMaxWidth().background(if (enabled) ReflexColors.TextPrimary else ReflexColors.Surface)
            .then(if (enabled) Modifier.reflexClickable(onClick = onClick) else Modifier)
            .padding(vertical = 19.dp))
}
