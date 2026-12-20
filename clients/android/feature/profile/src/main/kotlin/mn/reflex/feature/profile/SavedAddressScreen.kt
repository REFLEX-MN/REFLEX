package mn.reflex.feature.profile

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import mn.reflex.core.designsystem.component.*
import mn.reflex.core.designsystem.theme.ReflexColors

@Composable
fun SavedAddressScreen(viewModel: SavedAddressViewModel, onBack: () -> Unit) {
    val state by viewModel.uiState.collectAsState()
    var picker by remember { mutableStateOf<String?>(null) }
    Column(Modifier.fillMaxSize().background(ReflexColors.BackgroundPrimary).imePadding()) {
        ReflexScreenTopBar(title = "", onBack = onBack)
        Column(Modifier.verticalScroll(rememberScrollState()).padding(bottom = 85.dp)) {
            Column(Modifier.padding(horizontal = 17.dp)) {
                Text("Хаяг", fontSize = 20.sp, fontWeight = androidx.compose.ui.text.font.FontWeight.Bold, color = ReflexColors.TextPrimary,
                    modifier = Modifier.padding(top = 8.dp, bottom = 4.dp))
                Text("Захиалга бүрд энэ хаяг автоматаар бөглөгдөнө.", fontSize = 13.sp,
                    color = ReflexColors.TextSecondary, modifier = Modifier.padding(bottom = 16.dp))
                AddressField("Дүүрэг") {
                    AddressSelector(state.district, "Дүүрэг сонгох", !state.loading && !state.saving) { picker = "district" }
                }
                AddressField("Хороо") {
                    AddressSelector(state.khoroo, if (state.districtId == null) "Эхлээд дүүрэг сонгоно уу" else "Хороо сонгох",
                        state.districtId != null && !state.loading && !state.saving) { picker = "horoo" }
                }
                AddressField("Байр, гудамж") {
                    AddressEntry(state.building, viewModel::updateBuilding, "Жишээ: 3-р хороолол, 24-р байр", !state.loading && !state.saving)
                }
                AddressField("Орц, давхар, тоот") {
                    AddressEntry(state.apartment, viewModel::updateApartment, "Жишээ: 2-р орц, 5 давхар, 18 тоот", !state.loading && !state.saving)
                }
                state.error?.let { error ->
                    Text(error, color = ReflexColors.TextSecondary, modifier = Modifier.padding(top = 4.dp))
                    Text("Дахин оролдох", color = ReflexColors.TextPrimary, modifier = Modifier.reflexClickable { viewModel.load() }.padding(top = 4.dp))
                }
                ProfileAction(if (state.saved) "Хадгалагдлаа" else "Хадгалах", viewModel::save,
                    Modifier.padding(top = 24.dp), enabled = state.canSave)
            }
        }
    }
    if (picker != null) ReflexBottomSheet(onDismissRequest = { picker = null }) {
        ScreenHeader(if (picker == "district") "Дүүрэг сонгох" else "Хороо сонгох")
        LazyColumn {
            if (picker == "district") items(state.districts, key = { it.id }) { district ->
                ProfileRow(district.name, onClick = { viewModel.selectDistrict(district); picker = null })
            } else items(state.availableHoroos, key = { it.id }) { horoo ->
                ProfileRow(horoo.name, onClick = { viewModel.selectHoroo(horoo); picker = null })
            }
        }
    }
}

@Composable
private fun AddressField(label: String, content: @Composable () -> Unit) {
    Column(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(label.uppercase(), color = ReflexColors.TextSecondary, fontSize = 12.sp, letterSpacing = 1.2.sp)
        content()
        }
        HorizontalDivider(color = ReflexColors.Hairline)
    }
}

@Composable
private fun AddressEntry(value: String, onChange: (String) -> Unit, placeholder: String, enabled: Boolean) {
    BasicTextField(value, onChange, enabled = enabled, textStyle = TextStyle(fontSize = 16.sp, color = ReflexColors.TextPrimary),
        cursorBrush = SolidColor(ReflexColors.TextPrimary), modifier = Modifier.fillMaxWidth().padding(top = 4.dp),
        decorationBox = { field -> Box { if (value.isEmpty()) Text(placeholder, color = ReflexColors.TextSecondary, fontSize = 16.sp); field() } })
}

@Composable
private fun AddressSelector(value: String, placeholder: String, enabled: Boolean, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().heightIn(min = 44.dp).then(if (enabled) Modifier.reflexClickable(onClick = onClick) else Modifier),
        verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
        Text(value.ifBlank { placeholder }, fontSize = 16.sp,
            color = (if (value.isBlank()) ReflexColors.TextSecondary else ReflexColors.TextPrimary).copy(alpha = if (enabled) 1f else .5f),
            modifier = Modifier.weight(1f))
        Text("⌄", fontSize = 20.sp, color = ReflexColors.TextSecondary.copy(alpha = if (enabled) 1f else .5f))
    }
}
