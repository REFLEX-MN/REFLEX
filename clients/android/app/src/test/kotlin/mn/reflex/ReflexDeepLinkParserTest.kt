package mn.reflex

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.assertFalse
import org.junit.Test

class ReflexDeepLinkParserTest {

    @Test
    fun `live announcement opens home instead of sale`() {
        assertTrue(ReflexDeepLinkParser.isHome("reflex://home"))
        assertTrue(ReflexDeepLinkParser.isHome("https://shop.example.invalid/home"))
        assertFalse(ReflexDeepLinkParser.isHome("https://evil.example/home"))
        assertFalse(ReflexDeepLinkParser.isHome("reflex://home/extra"))
        assertNull(ReflexDeepLinkParser.categoryId("reflex://home", notificationType = "promotion"))
        assertNull(ReflexDeepLinkParser.productId("reflex://home", notificationType = "new_arrival", productId = "dress-1"))
        assertNull(ReflexDeepLinkParser.orderTarget("reflex://home", notificationType = "order_update", orderId = "order-1"))
    }

    @Test
    fun `explicit notification destinations override category defaults`() {
        assertEquals("dresses", ReflexDeepLinkParser.categoryId("reflex://category/dresses", notificationType = "promotion"))
        assertEquals("dress-1", ReflexDeepLinkParser.productId("reflex://product/dress-1", notificationType = "stock_alert"))
    }

    @Test
    fun `parses product links`() {
        assertEquals(
            "product-1",
            ReflexDeepLinkParser.productId("https://shop.example.invalid/product/product-1")
        )
        assertEquals(
            "product-2",
            ReflexDeepLinkParser.productId("reflex://product/product-2")
        )
        assertNull(ReflexDeepLinkParser.productId("https://shop.example.invalid/category/dresses"))
    }

    @Test
    fun `parses category sale and promotion links like iOS`() {
        assertEquals(
            "dresses",
            ReflexDeepLinkParser.categoryId("https://shop.example.invalid/category/dresses")
        )
        assertEquals(
            "boots",
            ReflexDeepLinkParser.categoryId("reflex://category/boots")
        )
        assertEquals("sale", ReflexDeepLinkParser.categoryId("reflex://sale"))
        assertEquals("sale", ReflexDeepLinkParser.categoryId("reflex://promotion"))
        assertEquals("new-arrivals", ReflexDeepLinkParser.categoryId("reflex://new-arrivals"))
        assertEquals("new-arrivals", ReflexDeepLinkParser.categoryId("reflex://new_arrivals"))
        assertNull(ReflexDeepLinkParser.categoryId("https://evil.example/category/dresses"))
    }

    @Test
    fun `parses web sale, promotion, new-arrivals and order links like iOS`() {
        assertEquals("sale", ReflexDeepLinkParser.categoryId("https://shop.example.invalid/sale"))
        assertEquals("sale", ReflexDeepLinkParser.categoryId("https://shop.example.invalid/promotion"))
        assertEquals("new-arrivals", ReflexDeepLinkParser.categoryId("https://shop.example.invalid/new-arrivals"))
        assertNull(ReflexDeepLinkParser.categoryId("https://evil.example/sale"))
        assertEquals("order-7", ReflexDeepLinkParser.orderTarget("https://shop.example.invalid/orders/order-7"))
        assertEquals("orders", ReflexDeepLinkParser.orderTarget("https://shop.example.invalid/orders"))
    }

    @Test
    fun `parses notification payload targets like iOS`() {
        assertEquals(
            "product-3",
            ReflexDeepLinkParser.productId(
                rawUrl = null,
                notificationType = "new_arrival",
                productId = "product-3"
            )
        )
        assertEquals(
            "sale",
            ReflexDeepLinkParser.categoryId(
                rawUrl = null,
                notificationType = "promotion",
                categoryId = null
            )
        )
        assertEquals(
            "new-arrivals",
            ReflexDeepLinkParser.categoryId(
                rawUrl = null,
                notificationType = "new_arrival",
                categoryId = null
            )
        )
        assertEquals(
            "boots",
            ReflexDeepLinkParser.categoryId(
                rawUrl = null,
                notificationType = "promotion",
                categoryId = "boots"
            )
        )
    }

    @Test
    fun `parses order notification and order links`() {
        assertEquals(
            "order-1",
            ReflexDeepLinkParser.orderTarget(
                rawUrl = null,
                notificationType = "order_update",
                orderId = "order-1"
            )
        )
        assertEquals(
            "orders",
            ReflexDeepLinkParser.orderTarget(
                rawUrl = null,
                notificationType = "order_update",
                orderId = null
            )
        )
        assertEquals(
            "order-2",
            ReflexDeepLinkParser.orderTarget(
                rawUrl = "https://shop.example.invalid/order/order-2",
                notificationType = null,
                orderId = null
            )
        )
        assertEquals(
            "orders",
            ReflexDeepLinkParser.orderTarget(
                rawUrl = "reflex://orders",
                notificationType = null,
                orderId = null
            )
        )
    }

    @Test
    fun `parses collection links like iOS`() {
        assertEquals("autumn-2026", ReflexDeepLinkParser.collectionId("reflex://collection/autumn-2026"))
        assertEquals("autumn-2026", ReflexDeepLinkParser.collectionId("https://shop.example.invalid/collection/autumn-2026"))
        assertNull(ReflexDeepLinkParser.collectionId("reflex://collection"))
        assertNull(ReflexDeepLinkParser.collectionId("reflex://collection/autumn-2026/extra"))
        assertNull(ReflexDeepLinkParser.collectionId("https://evil.example/collection/autumn-2026"))
        assertNull(ReflexDeepLinkParser.collectionId("reflex://category/autumn-2026"))
        // A collection link is neither a product nor a category.
        assertNull(ReflexDeepLinkParser.productId("reflex://collection/autumn-2026"))
        assertNull(ReflexDeepLinkParser.categoryId("reflex://collection/autumn-2026"))
    }

    @Test
    fun `collection push link beats the notification type fallback`() {
        val link = "reflex://collection/autumn-2026"
        assertEquals("autumn-2026", ReflexDeepLinkParser.collectionId(link))
        assertNull(ReflexDeepLinkParser.categoryId(link, notificationType = "promotion"))
        assertNull(ReflexDeepLinkParser.productId(link, notificationType = "new_arrival", productId = "dress-1"))
        assertNull(ReflexDeepLinkParser.orderTarget(link, notificationType = "order_update", orderId = "order-1"))
    }

    @Test
    fun `parses reflex order scheme links like iOS`() {
        assertEquals(
            "order-5",
            ReflexDeepLinkParser.orderTarget(rawUrl = "reflex://order/order-5")
        )
        assertEquals(
            "orders",
            ReflexDeepLinkParser.orderTarget(rawUrl = "reflex://order")
        )
        assertNull(ReflexDeepLinkParser.orderTarget(rawUrl = "reflex://product/product-1"))
        assertNull(ReflexDeepLinkParser.orderTarget(rawUrl = "https://evil.example/order/order-5"))
    }
}
