package mn.reflex.feature.profile

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import mn.reflex.core.data.local.UserPreferencesDataStore
import mn.reflex.core.domain.model.BoxfoxDistrict
import mn.reflex.core.domain.model.BoxfoxHoroo
import mn.reflex.core.network.firebase.FirestoreDeliveryMetadataDataSource

data class SavedAddressState(
    val district: String = "", val districtId: Int? = null,
    val khoroo: String = "", val horooId: Int? = null,
    val building: String = "", val apartment: String = "",
    val districts: List<BoxfoxDistrict> = emptyList(), val horoos: List<BoxfoxHoroo> = emptyList(),
    val loading: Boolean = true, val saving: Boolean = false, val saved: Boolean = false,
    val error: String? = null
) {
    val availableHoroos get() = horoos.filter { it.duuregId == districtId }
    val canSave get() = !loading && !saving && districtId != null && horooId != null && building.isNotBlank()
}

/** Edits the locally remembered checkout address, the same destination as iOS Profile > Хаяг. */
@HiltViewModel
class SavedAddressViewModel @Inject constructor(
    private val preferences: UserPreferencesDataStore,
    private val metadata: FirestoreDeliveryMetadataDataSource
) : ViewModel() {
    private val state = MutableStateFlow(SavedAddressState())
    val uiState = state.asStateFlow()
    init { load() }

    fun load() {
        viewModelScope.launch {
            state.update { it.copy(loading = true, error = null) }
            runCatching {
                val saved = SavedAddressState(
                    district = preferences.lastCheckoutDistrict.first(), districtId = preferences.lastCheckoutDistrictId.first(),
                    khoroo = preferences.lastCheckoutKhoroo.first(), horooId = preferences.lastCheckoutHorooId.first(),
                    building = preferences.lastCheckoutBuilding.first(), apartment = preferences.lastCheckoutApartment.first())
                val geo = metadata.getBoxfoxGeoMetadata()
                saved.copy(districts = geo.districts, horoos = geo.horoos, loading = false)
            }.onSuccess { state.value = it }
                .onFailure { error -> state.update { it.copy(loading = false, error = error.message ?: "Хаяг ачаалж чадсангүй") } }
        }
    }

    fun selectDistrict(value: BoxfoxDistrict) = state.update {
        val keepHoroo = it.horoos.any { horoo -> horoo.id == it.horooId && horoo.duuregId == value.id }
        it.copy(district = value.name, districtId = value.id,
            khoroo = if (keepHoroo) it.khoroo else "", horooId = if (keepHoroo) it.horooId else null, saved = false)
    }
    fun selectHoroo(value: BoxfoxHoroo) = state.update {
        if (value.duuregId == it.districtId) it.copy(khoroo = value.name, horooId = value.id, saved = false) else it
    }
    fun updateBuilding(value: String) = state.update { it.copy(building = value, saved = false) }
    fun updateApartment(value: String) = state.update { it.copy(apartment = value, saved = false) }
    fun save() {
        val address = state.value
        if (!address.canSave) return
        state.update { it.copy(saving = true, error = null) }
        viewModelScope.launch {
            runCatching {
                preferences.saveCheckoutAddress(address.district, address.districtId, address.khoroo,
                    address.horooId, address.building.trim(), address.apartment.trim())
            }.onSuccess { state.update { it.copy(saving = false, saved = true) } }
                .onFailure { error -> state.update { it.copy(saving = false, error = error.message ?: "Хадгалж чадсангүй") } }
        }
    }
}
