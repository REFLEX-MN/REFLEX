package mn.reflex.core.domain.model

data class BoxfoxDistrict(
    val id: Int,
    val code: String,
    val name: String
)

data class BoxfoxHoroo(
    val id: Int,
    val code: String,
    val name: String,
    val duuregId: Int
)

data class BoxfoxGeoMetadata(
    val districts: List<BoxfoxDistrict> = emptyList(),
    val horoos: List<BoxfoxHoroo> = emptyList()
) {
    fun horoosForDistrict(districtId: Int?): List<BoxfoxHoroo> {
        if (districtId == null) return emptyList()
        return horoos.filter { it.duuregId == districtId }
    }

    fun findDistrictByName(name: String): BoxfoxDistrict? {
        val normalized = name.trim()
        if (normalized.isBlank()) return null
        return districts.firstOrNull { it.name.equals(normalized, ignoreCase = true) }
    }

    fun findHoroo(districtId: Int?, horooId: Int?, horooName: String): BoxfoxHoroo? {
        val candidates = horoosForDistrict(districtId)
        if (horooId != null) {
            candidates.firstOrNull { it.id == horooId }?.let { return it }
        }

        val normalizedName = normalizeHorooName(horooName)
        if (normalizedName.isBlank()) return null
        return candidates.firstOrNull { normalizeHorooName(it.name) == normalizedName }
    }
}

data class StructuredDeliveryAddress(
    val district: String,
    val districtId: Int,
    val khoroo: String,
    val horooId: Int,
    val building: String,
    val apartment: String
) {
    val deliveryAddress: String
        get() = listOf("Улаанбаатар", district, khoroo, building, apartment)
            .filter { it.isNotBlank() }
            .joinToString(", ")

    val boxfoxAddress: String
        get() = listOf(building, apartment)
            .filter { it.isNotBlank() }
            .joinToString(", ")
}

fun buildBoxfoxCode(productId: String, size: String): String =
    "${productId.trim()}-${size.trim().uppercase()}"

fun normalizeHorooName(value: String): String {
    val trimmed = value.trim()
    if (trimmed.isBlank()) return ""
    val digits = trimmed.filter { it.isDigit() }
    return if (digits.isNotBlank()) {
        "${digits.toInt()}-р хороо"
    } else {
        trimmed.lowercase()
    }
}
