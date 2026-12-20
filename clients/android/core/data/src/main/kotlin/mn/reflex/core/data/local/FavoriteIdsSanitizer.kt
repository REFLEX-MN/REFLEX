package mn.reflex.core.data.local

internal object FavoriteIdsSanitizer {
    fun normalize(ids: Set<String>): Set<String> =
        ids.map { it.trim() }
            .filter { it.isNotEmpty() }
            .toSet()

    fun retainValidIds(currentIds: Set<String>, validIds: Set<String>): Set<String> {
        val normalizedValidIds = normalize(validIds)
        if (normalizedValidIds.isEmpty()) return normalize(currentIds)

        return normalize(currentIds)
            .filter { it in normalizedValidIds }
            .toSet()
    }
}
