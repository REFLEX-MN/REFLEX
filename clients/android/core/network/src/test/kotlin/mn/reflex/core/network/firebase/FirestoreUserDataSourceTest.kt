package mn.reflex.core.network.firebase

import mn.reflex.core.domain.model.Address
import mn.reflex.core.domain.model.User
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class FirestoreUserDataSourceTest {

    @Test
    fun `profile updates include server updatedAt like iOS`() {
        val payload = userUpdatePayload(
            User(
                id = "user-1",
                phone = "99112233",
                fullName = "Нэр",
                email = null,
                avatarUrl = "https://example.com/avatar.jpg"
            )
        )

        assertEquals("Нэр", payload["fullName"])
        assertEquals("https://example.com/avatar.jpg", payload["avatarUrl"])
        assertFalse(payload.containsKey("email"))
        assertNotNull(payload["updatedAt"])
    }

    @Test
    fun `address updates include server updatedAt like iOS`() {
        val payload = addressesUpdatePayload(
            listOf(
                Address(
                    id = "address-1",
                    fullName = "Нэр",
                    district = "Сүхбаатар",
                    building = "1-р байр",
                    phone = "99112233",
                    isDefault = true
                )
            )
        )

        val addresses = payload["addresses"] as List<*>
        val first = addresses.single() as Map<*, *>
        assertEquals("address-1", first["id"])
        assertEquals("Нэр", first["fullName"])
        assertEquals("Сүхбаатар", first["district"])
        assertTrue(first["isDefault"] as Boolean)
        assertNotNull(payload["updatedAt"])
    }
}
