package mn.reflex.core.data.local

internal object SearchHistorySanitizer {
    fun normalize(history: List<String>, maxItems: Int): List<String> =
        history
            .asSequence()
            .map { it.trim() }
            .filter { it.isNotEmpty() }
            .fold(emptyList<String>()) { distinct, query ->
                if (distinct.any { it.equals(query, ignoreCase = true) }) {
                    distinct
                } else {
                    distinct + query
                }
            }
            .take(maxItems)
            .toList()

    fun add(history: List<String>, query: String, maxItems: Int): List<String> {
        val trimmed = query.trim()
        if (trimmed.isEmpty()) return normalize(history, maxItems)

        return normalize(
            listOf(trimmed) + history.filterNot { it.equals(trimmed, ignoreCase = true) },
            maxItems
        )
    }

    fun remove(history: List<String>, query: String, maxItems: Int): List<String> =
        normalize(
            history.filterNot { it.equals(query.trim(), ignoreCase = true) },
            maxItems
        )
}
