package mn.reflex.feature.checkout

import mn.reflex.core.domain.model.CartItem
import mn.reflex.core.domain.model.ProductSize
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Test

class CheckoutFingerprintTest {
    private val item = CartItem(
        productId = "dress", productName = "Dress", productImageUrl = null,
        size = ProductSize.M, color = "Хар", unitPrice = 10000
    )

    @Test
    fun `color changes invalidate a checkout retry key`() {
        val original = CheckoutUiState(items = listOf(item))
        val changed = original.copy(items = listOf(item.copy(color = "Цагаан")))
        assertNotEquals(original.checkoutRequestFingerprint("user", null), changed.checkoutRequestFingerprint("user", null))
        assertEquals(original.checkoutRequestFingerprint("user", null), original.copy().checkoutRequestFingerprint("user", null))
    }

    @Test
    fun `absent color differs from a literal null color name`() {
        val absent = CheckoutUiState(items = listOf(item.copy(color = null)))
        val literal = absent.copy(items = listOf(item.copy(color = "null")))
        assertNotEquals(absent.checkoutRequestFingerprint("user", null), literal.checkoutRequestFingerprint("user", null))
    }
}
