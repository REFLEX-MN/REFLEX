package mn.reflex.core.data.local

import org.junit.Assert.assertEquals
import org.junit.Test

class FavoriteIdsSanitizerTest {

    @Test
    fun `normalizes blank and spaced ids`() {
        val result = FavoriteIdsSanitizer.normalize(setOf(" product-1 ", "", "   ", "product-2"))

        assertEquals(setOf("product-1", "product-2"), result)
    }

    @Test
    fun `keeps only ids that exist in catalog`() {
        val result = FavoriteIdsSanitizer.retainValidIds(
            currentIds = setOf("old-random-id", " product-1 ", "product-2"),
            validIds = setOf("product-1")
        )

        assertEquals(setOf("product-1"), result)
    }

    @Test
    fun `does not clear favorites when catalog ids are missing`() {
        val result = FavoriteIdsSanitizer.retainValidIds(
            currentIds = setOf("product-1"),
            validIds = emptySet()
        )

        assertEquals(setOf("product-1"), result)
    }
}
