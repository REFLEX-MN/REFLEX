package mn.reflex.core.data.local

internal object RecentlyViewedIdsSanitizer {
    fun normalize(ids: List<String>, maxItems: Int): List<String> =
        ids.asSequence()
            .map { it.trim() }
            .filter { it.isNotEmpty() }
            .fold(emptyList<String>()) { distinct, id ->
                if (id in distinct) distinct else distinct + id
            }
            .take(maxItems)
            .toList()

    fun add(ids: List<String>, productId: String, maxItems: Int): List<String> {
        val normalizedProductId = productId.trim()
        if (normalizedProductId.isEmpty()) return normalize(ids, maxItems)

        return normalize(
            listOf(normalizedProductId) + ids.filterNot { it.trim() == normalizedProductId },
            maxItems
        )
    }

    fun retainValidIds(ids: List<String>, validProductIds: Set<String>, maxItems: Int): List<String> {
        val normalizedValidIds = validProductIds.map { it.trim() }.filter { it.isNotEmpty() }.toSet()
        if (normalizedValidIds.isEmpty()) return normalize(ids, maxItems)

        return normalize(ids, maxItems)
            .filter { it in normalizedValidIds }
    }
}
