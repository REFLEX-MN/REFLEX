package mn.reflex.core.network.firebase

import com.google.firebase.firestore.FieldValue
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.SetOptions
import kotlinx.coroutines.tasks.await
import mn.reflex.core.common.normalizePhone
import mn.reflex.core.domain.model.Address
import mn.reflex.core.domain.model.User
import mn.reflex.core.domain.model.UserRole
import javax.inject.Inject
import javax.inject.Singleton

@Singleton
class FirestoreUserDataSource @Inject constructor(
    private val firestore: FirebaseFirestore
) {
    suspend fun getUser(userId: String): User? {
        val doc = firestore.collection("users").document(userId).get().await()
        if (!doc.exists()) return null

        val data = doc.data ?: return null
        return User(
            id = userId,
            phone = (SchemaCompat.string(data, "phone") ?: "").normalizePhone(),
            email = SchemaCompat.string(data, "email"),
            fullName = SchemaCompat.string(data, "fullName", "name"),
            avatarUrl = SchemaCompat.string(data, "avatarUrl"),
            role = parseRole(SchemaCompat.string(data, "role")),
            addresses = parseAddresses(data["addresses"])
        )
    }

    suspend fun updateUser(user: User) {
        firestore.collection("users")
            .document(user.id)
            .set(userUpdatePayload(user), SetOptions.merge())
            .await()
    }

    suspend fun getAddresses(userId: String): List<Address> {
        val doc = firestore.collection("users").document(userId).get().await()
        return parseAddresses(doc.get("addresses"))
    }

    suspend fun updateAddresses(userId: String, addresses: List<Address>) {
        firestore.collection("users")
            .document(userId)
            .set(addressesUpdatePayload(addresses), SetOptions.merge())
            .await()
    }

    private val Address.addressLine: String
        get() = listOf(building, apartment)
            .filter { it.isNotBlank() }
            .joinToString(", ")

    private fun parseAddresses(raw: Any?): List<Address> {
        val list = raw as? List<*> ?: return emptyList()
        return list.mapNotNull { item ->
            @Suppress("UNCHECKED_CAST")
            val map = item as? Map<String, Any?> ?: return@mapNotNull null

            val district = SchemaCompat.string(map, "district") ?: ""
            val building = SchemaCompat.string(map, "building", "addressLine") ?: ""

            Address(
                id = SchemaCompat.string(map, "id") ?: return@mapNotNull null,
                fullName = SchemaCompat.string(map, "fullName", "name") ?: "",
                city = SchemaCompat.string(map, "city") ?: "Улаанбаатар",
                district = district,
                districtId = SchemaCompat.long(map, "districtId")?.toInt(),
                khoroo = SchemaCompat.string(map, "khoroo") ?: "",
                horooId = SchemaCompat.long(map, "horooId")?.toInt(),
                building = building,
                apartment = SchemaCompat.string(map, "apartment") ?: "",
                phone = SchemaCompat.string(map, "phone")?.normalizePhone(),
                notes = SchemaCompat.string(map, "notes"),
                isDefault = SchemaCompat.boolean(map, default = false, "isDefault")
            )
        }
    }

    private fun parseRole(value: String?): UserRole {
        return runCatching {
            UserRole.valueOf((value ?: UserRole.CUSTOMER.name).uppercase())
        }.getOrDefault(UserRole.CUSTOMER)
    }
}

internal fun userUpdatePayload(user: User): Map<String, Any?> =
    mutableMapOf<String, Any?>(
        "fullName" to user.fullName,
        "email" to user.email,
        "avatarUrl" to user.avatarUrl,
        "updatedAt" to FieldValue.serverTimestamp()
    ).filterValues { it != null }

internal fun addressesUpdatePayload(addresses: List<Address>): Map<String, Any?> =
    mapOf(
        "addresses" to addresses.map { addr ->
            mapOf(
                "id" to addr.id,
                "fullName" to addr.fullName,
                "city" to addr.city,
                "district" to addr.district,
                "districtId" to addr.districtId,
                "khoroo" to addr.khoroo,
                "horooId" to addr.horooId,
                "building" to addr.building,
                "apartment" to addr.apartment,
                "addressLine" to addr.addressLineValue(),
                "phone" to addr.phone,
                "notes" to addr.notes,
                "isDefault" to addr.isDefault
            )
        },
        "updatedAt" to FieldValue.serverTimestamp()
    )

private fun Address.addressLineValue(): String =
    listOf(building, apartment)
        .filter { it.isNotBlank() }
        .joinToString(", ")
