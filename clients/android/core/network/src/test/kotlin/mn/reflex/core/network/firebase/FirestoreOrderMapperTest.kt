package mn.reflex.core.network.firebase

import mn.reflex.core.common.StorefrontInfo
import mn.reflex.core.domain.model.DeliveryOption
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class FirestoreOrderMapperTest {

    @Test
    fun `maps canonical order fields`() {
        val order = FirestoreOrderMapper.toOrder(
            id = "o-canonical",
            data = mapOf(
                "userId" to "user-1",
                "phone" to "+97699112233",
                "address" to "UB, SBD, 1-r khoroo",
                "items" to listOf(
                    mapOf(
                        "productId" to "p1",
                        "productName" to "Dress",
                        "productImageUrl" to "https://cdn.example.invalid/dress.jpg",
                        "size" to "M",
                        "color" to "Хар",
                        "price" to 120000L,
                        "quantity" to 2
                    )
                ),
                "subtotal" to 240000L,
                "deliveryFee" to 6000L,
                "total" to 246000L,
                "status" to "confirmed",
                "paymentStatus" to "paid"
            )
        )

        assertNotNull(order)
        assertEquals("user-1", order?.userId)
        assertEquals("UB, SBD, 1-r khoroo", order?.deliveryAddress)
        assertEquals(120000L, order?.items?.firstOrNull()?.unitPrice)
        assertEquals("Хар", order?.items?.firstOrNull()?.color)
        assertEquals("https://cdn.example.invalid/dress.jpg", order?.items?.firstOrNull()?.productImageUrl)
        assertEquals(246000L, order?.total)
        assertEquals("99112233", order?.phone)
    }

    @Test
    fun `maps legacy alias fields`() {
        val order = FirestoreOrderMapper.toOrder(
            id = "o-legacy",
            data = mapOf(
                "phone" to "99112233",
                "deliveryAddress" to "UB legacy addr",
                "items" to listOf(
                    mapOf(
                        "productId" to "p2",
                        "productName" to "Jacket",
                        "size" to "L",
                        "unitPrice" to 98000L,
                        "quantity" to 1
                    )
                ),
                "status" to "pending",
                "paymentStatus" to "pending"
            )
        )

        assertNotNull(order)
        assertEquals("UB legacy addr", order?.deliveryAddress)
        assertEquals(98000L, order?.items?.firstOrNull()?.unitPrice)
        assertEquals(98000L, order?.subtotal)
        assertTrue((order?.total ?: 0L) >= 98000L)
    }

    @Test
    fun `keeps legacy orders that are missing a phone`() {
        val order = FirestoreOrderMapper.toOrder(
            id = "o-missing-phone",
            data = mapOf(
                "userId" to "user-1",
                "items" to listOf(
                    mapOf(
                        "productId" to "p2",
                        "productName" to "Jacket",
                        "size" to "L",
                        "unitPrice" to 98000L,
                        "quantity" to 1
                    )
                )
            )
        )

        assertNotNull(order)
        assertEquals("", order?.phone)
    }

    @Test
    fun `maps structured delivery address fields`() {
        val order = FirestoreOrderMapper.toOrder(
            id = "o-structured",
            data = mapOf(
                "phone" to "99112233",
                "deliveryAddress" to mapOf(
                    "city" to "Улаанбаатар",
                    "district" to "СБД",
                    "khoroo" to "1-р хороо",
                    "building" to "10-р байр",
                    "apartment" to "23 тоот",
                    "formatted" to "Улаанбаатар, СБД, 1-р хороо, 10-р байр, 23 тоот"
                ),
                "items" to listOf(
                    mapOf(
                        "productId" to "p3",
                        "productName" to "Coat",
                        "size" to "S",
                        "price" to 100000L,
                        "quantity" to 1
                    )
                ),
                "paymentStatus" to "paid"
            )
        )

        assertEquals("Улаанбаатар, СБД, 1-р хороо, 10-р байр, 23 тоот", order?.deliveryAddress)
    }

    @Test
    fun `infers pickup from legacy pickup address when delivery option is missing`() {
        val order = FirestoreOrderMapper.toOrder(
            id = "o-pickup-legacy",
            data = mapOf(
                "phone" to "99112233",
                "address" to StorefrontInfo.PICKUP_LABEL,
                "items" to listOf(
                    mapOf(
                        "productId" to "p3",
                        "productName" to "Coat",
                        "size" to "S",
                        "price" to 100000L,
                        "quantity" to 1
                    )
                )
            )
        )

        assertEquals(DeliveryOption.PICKUP, order?.deliveryOption)
    }

    @Test
    fun `maps archived customer orders`() {
        val order = FirestoreOrderMapper.toOrder(
            id = "o-archived",
            data = mapOf(
                "phone" to "99112233",
                "items" to listOf(
                    mapOf(
                        "productId" to "p4",
                        "productName" to "Bag",
                        "size" to "M",
                        "price" to 45000L,
                        "quantity" to 1
                    )
                ),
                "customerArchivedAt" to 1_725_000_000_000L
            )
        )

        assertTrue(order?.isArchived == true)
        assertEquals(1_725_000_000_000L, order?.customerArchivedAt)
    }
}
