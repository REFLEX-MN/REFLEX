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
import mn.reflex.core.domain.model.Address
import mn.reflex.core.domain.model.BoxfoxDistrict
import mn.reflex.core.domain.model.BoxfoxHoroo
import mn.reflex.core.domain.repository.AuthRepository
import mn.reflex.core.domain.repository.UserRepository
import mn.reflex.core.network.firebase.FirestoreDeliveryMetadataDataSource

data class AddressesUiState(
    val addresses: List<Address> = emptyList(),
    val isAddressFormVisible: Boolean = false,
    val editingAddressId: String? = null,
    val fullName: String = "",
    val district: String = "",
    val districtId: Int? = null,
    val districts: List<BoxfoxDistrict> = emptyList(),
    val khoroo: String = "",
    val horooId: Int? = null,
    val allHoroos: List<BoxfoxHoroo> = emptyList(),
    val availableHoroos: List<BoxfoxHoroo> = emptyList(),
    val phone: String = "",
    val building: String = "",
    val apartment: String = "",
    val isDefault: Boolean = false,
    val isLoading: Boolean = false,
    val isSaving: Boolean = false,
    val isMetadataLoading: Boolean = true,
    val error: String? = null
)

@HiltViewModel
class AddressesViewModel @Inject constructor(
    private val authRepository: AuthRepository,
    private val userRepository: UserRepository,
    private val deliveryMetadataDataSource: FirestoreDeliveryMetadataDataSource
) : ViewModel() {

    private val _uiState = MutableStateFlow(AddressesUiState(isLoading = true))
    val uiState = _uiState.asStateFlow()

    init {
        refresh()
        loadMetadata()
    }

    fun refresh() {
        viewModelScope.launch {
            val user = authRepository.currentUser.first()
            if (user == null) {
                _uiState.update { it.copy(isLoading = false, error = "Нэвтэрч орно уу") }
                return@launch
            }

            try {
                val addresses = userRepository.getAddresses(user.id)
                _uiState.update { it.copy(addresses = addresses, isLoading = false, error = null) }
            } catch (e: Exception) {
                _uiState.update { it.copy(isLoading = false, error = e.message ?: "Хаяг ачаалахад алдаа гарлаа") }
            }
        }
    }

    fun updateDistrict(value: BoxfoxDistrict) = _uiState.update {
        it.copy(
            district = value.name,
            districtId = value.id,
            khoroo = "",
            horooId = null,
            availableHoroos = it.allHoroos.filter { horoo -> horoo.duuregId == value.id },
            error = null
        )
    }

    fun updateKhoroo(value: BoxfoxHoroo) = _uiState.update {
        it.copy(khoroo = value.name, horooId = value.id, error = null)
    }

    fun updatePhone(value: String) = _uiState.update {
        it.copy(phone = value.filter(Char::isDigit).take(8), error = null)
    }
    fun updateFullName(value: String) = _uiState.update { it.copy(fullName = value, error = null) }
    fun updateBuilding(value: String) = _uiState.update { it.copy(building = value, error = null) }
    fun updateApartment(value: String) = _uiState.update { it.copy(apartment = value, error = null) }
    fun updateIsDefault(value: Boolean) = _uiState.update { it.copy(isDefault = value, error = null) }

    fun startAddingAddress() = _uiState.update {
        it.copy(
            isAddressFormVisible = true,
            editingAddressId = null,
            fullName = "",
            district = "",
            districtId = null,
            khoroo = "",
            horooId = null,
            availableHoroos = emptyList(),
            phone = "",
            building = "",
            apartment = "",
            isDefault = it.addresses.isEmpty(),
            error = null
        )
    }

    fun editAddress(address: Address) = _uiState.update {
        it.copy(
            isAddressFormVisible = true,
            editingAddressId = address.id,
            fullName = address.fullName,
            district = address.district,
            districtId = address.districtId,
            khoroo = address.khoroo,
            horooId = address.horooId,
            availableHoroos = address.districtId?.let { districtId ->
                it.allHoroos.filter { horoo -> horoo.duuregId == districtId }
            }.orEmpty(),
            phone = address.phone.orEmpty().filter(Char::isDigit).takeLast(8),
            building = address.building,
            apartment = address.apartment,
            isDefault = address.isDefault,
            error = null
        )
    }

    fun cancelAddressForm() = _uiState.update { it.clearAddressForm() }

    fun saveAddress() {
        viewModelScope.launch {
            val user = authRepository.currentUser.first()
            if (user == null) {
                _uiState.update { it.copy(error = "Нэвтэрч орно уу") }
                return@launch
            }

            val state = _uiState.value
            if (state.fullName.isBlank() || !state.phone.isValidAddressPhone() || state.districtId == null || state.horooId == null || state.building.isBlank() || !state.apartment.hasCompleteAddressApartmentParts()) {
                _uiState.update { it.copy(error = "Нэр, утас, дүүрэг, хороо, байр, тоотоо оруулна уу") }
                return@launch
            }

            _uiState.update { it.copy(isSaving = true, error = null) }

            try {
                val existing = state.editingAddressId?.let { id -> state.addresses.firstOrNull { it.id == id } }
                val address = (existing ?: Address()).copy(
                    fullName = state.fullName.trim(),
                    district = state.district,
                    districtId = state.districtId,
                    khoroo = state.khoroo,
                    horooId = state.horooId,
                    phone = state.phone,
                    building = state.building,
                    apartment = state.apartment,
                    isDefault = state.isDefault || (existing == null && state.addresses.isEmpty())
                )
                if (existing == null) {
                    userRepository.addAddress(user.id, address)
                } else {
                    userRepository.updateAddress(user.id, address)
                }
                _uiState.update { it.clearAddressForm() }
                refresh()
            } catch (e: Exception) {
                _uiState.update { it.copy(isSaving = false, error = "Алдаа гарлаа. Дахин оролдоно уу.") }
            }
        }
    }

    fun addAddress() = saveAddress()

    private fun AddressesUiState.clearAddressForm(): AddressesUiState {
        return copy(
            isAddressFormVisible = false,
            editingAddressId = null,
            fullName = "",
            district = "",
            districtId = null,
            khoroo = "",
            horooId = null,
            availableHoroos = emptyList(),
            phone = "",
            building = "",
            apartment = "",
            isDefault = false,
            isSaving = false,
            error = null
        )
    }

    fun deleteAddress(addressId: String) {
        viewModelScope.launch {
            val user = authRepository.currentUser.first() ?: return@launch
            _uiState.update { it.copy(isLoading = true, error = null) }
            try {
                userRepository.deleteAddress(user.id, addressId)
                refresh()
            } catch (e: Exception) {
                _uiState.update { it.copy(isLoading = false, error = e.message ?: "Хаяг устгахад алдаа гарлаа") }
            }
        }
    }

    fun setDefault(addressId: String) {
        viewModelScope.launch {
            val user = authRepository.currentUser.first() ?: return@launch
            _uiState.update { it.copy(isLoading = true, error = null) }
            try {
                userRepository.setDefaultAddress(user.id, addressId)
                refresh()
            } catch (e: Exception) {
                _uiState.update { it.copy(isLoading = false, error = e.message ?: "Анхдагч хаяг тохируулахад алдаа гарлаа") }
            }
        }
    }

    private fun loadMetadata() {
        viewModelScope.launch {
            runCatching { deliveryMetadataDataSource.getBoxfoxGeoMetadata() }
                .onSuccess { metadata ->
                    _uiState.update {
                        it.copy(
                            districts = metadata.districts,
                            allHoroos = metadata.horoos,
                            availableHoroos = it.districtId?.let { districtId ->
                                metadata.horoos.filter { horoo -> horoo.duuregId == districtId }
                            }.orEmpty(),
                            isMetadataLoading = false
                        )
                    }
                }
                .onFailure { error ->
                    _uiState.update {
                        it.copy(
                            isMetadataLoading = false,
                            error = error.message ?: "Байршлын мэдээлэл ачаалж чадсангүй."
                        )
                    }
                }
        }
    }
}

private fun String.hasCompleteAddressApartmentParts(): Boolean {
    return split(",")
        .map { it.trim() }
        .filter { it.isNotBlank() }
        .size >= 3
}

private fun String.isValidAddressPhone(): Boolean = length == 8 && all(Char::isDigit)
