package mn.reflex.core.domain.model

import java.util.UUID

data class User(
    val id: String = UUID.randomUUID().toString(),
    val phone: String,
    val email: String? = null,
    val fullName: String? = null,
    val avatarUrl: String? = null,
    val role: UserRole = UserRole.CUSTOMER,
    val addresses: List<Address> = emptyList(),
    val createdAt: Long = System.currentTimeMillis()
) {
    /**
     * Get user's display name (name or phone)
     */
    val displayName: String
        get() = fullName ?: phone

    /**
     * Get user's initials for avatar
     */
    val initials: String
        get() = fullName?.split(" ")
            ?.take(2)
            ?.mapNotNull { it.firstOrNull()?.uppercaseChar() }
            ?.joinToString("")
            ?: phone.takeLast(2)

    /**
     * Check if user is admin
     */
    val isAdmin: Boolean
        get() = role == UserRole.ADMIN

    /**
     * Get default address
     */
    val defaultAddress: Address?
        get() = addresses.find { it.isDefault } ?: addresses.firstOrNull()
}

enum class UserRole {
    CUSTOMER,       // Regular customer
    STAFF,          // Store staff
    ADMIN           // Administrator
}

data class Address(
    val id: String = UUID.randomUUID().toString(),
    val fullName: String = "",
    val city: String = "Улаанбаатар",
    val district: String = "",
    val districtId: Int? = null,
    val khoroo: String = "",
    val horooId: Int? = null,
    val building: String = "",
    val apartment: String = "",
    val phone: String? = null,
    val notes: String? = null,
    val isDefault: Boolean = false
) {
    val fullAddress: String
        get() = listOfNotNull(
            city,
            district,
            khoroo.takeIf { it.isNotBlank() },
            building.takeIf { it.isNotBlank() },
            apartment.takeIf { it.isNotBlank() }
        ).joinToString(", ")
}
