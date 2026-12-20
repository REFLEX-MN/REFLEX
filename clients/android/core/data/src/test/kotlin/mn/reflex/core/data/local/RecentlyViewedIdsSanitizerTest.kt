package mn.reflex.core.data.local

import org.junit.Assert.assertEquals
import org.junit.Test

class RecentlyViewedIdsSanitizerTest {

    @Test
    fun `normalizes blank duplicate and spaced ids`() {
        val result = RecentlyViewedIdsSanitizer.normalize(
            ids = listOf(" product-1 ", "", "product-2", "product-1"),
            maxItems = 10
        )

        assertEquals(listOf("product-1", "product-2"), result)
    }

    @Test
    fun `adds product to front and keeps cap`() {
        val result = RecentlyViewedIdsSanitizer.add(
            ids = listOf("product-1", "product-2"),
            productId = "product-2",
            maxItems = 2
        )

        assertEquals(listOf("product-2", "product-1"), result)
    }

    @Test
    fun `keeps only ids that exist in catalog`() {
        val result = RecentlyViewedIdsSanitizer.retainValidIds(
            ids = listOf("old-random-id", " product-1 ", "product-2"),
            validProductIds = setOf("product-1"),
            maxItems = 10
        )

        assertEquals(listOf("product-1"), result)
    }

    @Test
    fun `does not clear recent ids when catalog ids are missing`() {
        val result = RecentlyViewedIdsSanitizer.retainValidIds(
            ids = listOf("product-1"),
            validProductIds = emptySet(),
            maxItems = 10
        )

        assertEquals(listOf("product-1"), result)
    }
}
