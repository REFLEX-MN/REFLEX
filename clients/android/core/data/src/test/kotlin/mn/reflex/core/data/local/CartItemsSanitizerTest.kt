package mn.reflex.core.data.local

import mn.reflex.core.domain.model.CartItem
import mn.reflex.core.domain.model.ProductSize
import org.junit.Assert.assertEquals
import org.junit.Test

class CartItemsSanitizerTest {

    @Test
    fun `normalizes product ids and quantity`() {
        val result = CartItemsSanitizer.normalize(
            listOf(cartItem(productId = " product-1 ", quantity = 99))
        )

        assertEquals("product-1", result.single().productId)
        assertEquals(CartItem.MAX_QUANTITY, result.single().quantity)
    }

    @Test
    fun `removes blank product ids`() {
        val result = CartItemsSanitizer.normalize(
            listOf(cartItem(productId = "   "))
        )

        assertEquals(emptyList<CartItem>(), result)
    }

    @Test
    fun `keeps only cart items that exist in catalog`() {
        val result = CartItemsSanitizer.retainValidProducts(
            items = listOf(
                cartItem(productId = "old-random-id"),
                cartItem(productId = " product-1 ")
            ),
            validProductIds = setOf("product-1")
        )

        assertEquals(listOf("product-1"), result.map { it.productId })
    }

    @Test
    fun `does not clear cart when catalog ids are missing`() {
        val result = CartItemsSanitizer.retainValidProducts(
            items = listOf(cartItem(productId = "product-1")),
            validProductIds = emptySet()
        )

        assertEquals(listOf("product-1"), result.map { it.productId })
    }

    private fun cartItem(
        productId: String,
        quantity: Int = 1
    ): CartItem = CartItem(
        productId = productId,
        productName = "Product",
        productImageUrl = null,
        size = ProductSize.M,
        unitPrice = 10_000L,
        quantity = quantity
    )
}
