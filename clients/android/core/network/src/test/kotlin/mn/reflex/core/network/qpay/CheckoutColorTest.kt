package mn.reflex.core.network.qpay

import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import mn.reflex.core.domain.model.QPayCheckoutItemRequest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test

class CheckoutColorTest {
    private val json = Json { explicitNulls = false }

    @Test
    fun `checkout wire preserves selected color`() {
        val item = BackendQPayCheckoutItemDto("dress", "M", 2, "Хар")
        val encoded = json.parseToJsonElement(json.encodeToString(item)).jsonObject
        assertEquals("Хар", encoded.getValue("color").jsonPrimitive.content)
        assertEquals(item, json.decodeFromString<BackendQPayCheckoutItemDto>(json.encodeToString(item)))
    }

    @Test
    fun `legacy checkout payloads omit or accept null color`() {
        val oldPayload = """{"productId":"dress","size":"M","quantity":2}"""
        assertNull(json.decodeFromString<BackendQPayCheckoutItemDto>(oldPayload).color)
        assertNull(json.decodeFromString<QPayCheckoutItemRequest>(oldPayload).color)
        assertNull(json.decodeFromString<BackendQPayCheckoutItemDto>(oldPayload.dropLast(1) + ",\"color\":null}").color)
        assertFalse(json.parseToJsonElement(json.encodeToString(BackendQPayCheckoutItemDto("dress", "M", 2))).jsonObject.containsKey("color"))
    }
}
