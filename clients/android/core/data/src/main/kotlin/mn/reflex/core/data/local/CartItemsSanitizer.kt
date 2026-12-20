package mn.reflex.core.data.local

import mn.reflex.core.domain.model.CartItem

internal object CartItemsSanitizer {
    fun normalize(items: List<CartItem>): List<CartItem> =
        items.mapNotNull { item ->
            val productId = item.productId.trim()
            if (productId.isEmpty()) return@mapNotNull null

            item.copy(
                productId = productId,
                productName = item.productName.trim(),
                productImageUrl = item.productImageUrl?.trim()?.takeIf { it.isNotEmpty() },
                color = item.color?.trim()?.takeIf { it.isNotEmpty() },
                quantity = item.quantity.coerceIn(CartItem.MIN_QUANTITY, CartItem.MAX_QUANTITY)
            )
        }

    fun retainValidProducts(items: List<CartItem>, validProductIds: Set<String>): List<CartItem> {
        val normalizedValidIds = validProductIds.map { it.trim() }.filter { it.isNotEmpty() }.toSet()
        if (normalizedValidIds.isEmpty()) return normalize(items)

        return normalize(items)
            .filter { it.productId in normalizedValidIds }
    }
}
