package mn.reflex.core.domain.model

import java.text.Normalizer

private val separators = Regex("[^\\p{L}\\p{N}&]+")
private fun normalizeSearch(text: String) =
    Normalizer.normalize(text, Normalizer.Form.NFKC).lowercase().replace(separators, " ").trim()

private val aliases = buildMap<String, List<String>> {
    for (row in productSearchTerms) {
        val terms = row.split('|')
        val bounded = terms.map { " $it " }
        for (term in terms) put(term, bounded)
    }
    val shoes = getValue("shoes")
    val expanded = shoes + footwear.flatMap { getValue(it) }
    for (term in shoes) put(term.trim(), expanded)
}

private val correctable = Regex("\\p{L}{4,24}")
private val spellings = aliases.map { (term, group) -> term.split(' ') to group }
private fun unknown(word: String) = word !in aliases && word !in optionalWords && word !in noCorrection

private fun prefixMatch(word: String): List<String>? {
    if (word.length < 3 || !unknown(word)) return null
    var match: List<String>? = null
    for ((candidate, group) in aliases) {
        if (' ' in candidate || !candidate.startsWith(word)) continue
        if (match != null && match !== group) return null
        match = group
    }
    return match
}

private fun oneTypo(a: String, b: String): Boolean {
    if (kotlin.math.abs(a.length - b.length) > 1) return false
    var i = 0
    while (i < minOf(a.length, b.length) && a[i] == b[i]) i++
    if (a.length < b.length) return a.drop(i) == b.drop(i + 1)
    if (a.length > b.length) return a.drop(i + 1) == b.drop(i)
    return a.drop(i + 1) == b.drop(i + 1) ||
        (i + 1 < a.length && a[i] == b[i + 1] && a[i + 1] == b[i] && a.drop(i + 2) == b.drop(i + 2))
}

private fun correction(words: List<String>): List<String>? {
    var match: List<String>? = null
    for ((candidate, group) in spellings) {
        if (words.size != candidate.size) continue
        val i = words.indices.firstOrNull { words[it] != candidate[it] } ?: continue
        if (!unknown(words[i]) || !correctable.matches(words[i]) || !correctable.matches(candidate[i]) || !oneTypo(words[i], candidate[i])) continue
        if (words.indices.any { it != i && words[it] != candidate[it] }) continue
        if (match != null && match !== group) return null
        match = group
    }
    return match
}

private fun queryClauses(words: List<String>, retry: Boolean): List<List<String>> {
    val clauses = mutableListOf<List<String>>()
    var changed = false
    var i = 0
    while (i < words.size) {
        for (end in minOf(i + 3, words.size) downTo i + 1) {
            val chunk = words.subList(i, end)
            val term = chunk.joinToString(" ")
            val group = aliases[term]
            val prefix = if (retry && group == null && i == words.lastIndex) prefixMatch(term) else null
            val guess = prefix ?: if (retry && group == null && chunk.any(::unknown)) correction(chunk) else null
            if (group == null && guess == null && end > i + 1) continue
            when {
                retry && term in optionalWords -> changed = true
                retry && words.size > 1 && group === aliases.getValue("jeans") -> {
                    clauses.add(aliases.getValue("jeans") + aliases.getValue("denim"))
                    changed = true
                }
                else -> {
                    if (guess != null) changed = true
                    clauses.add(group ?: (listOf(term) + guess.orEmpty()))
                }
            }
            i = end
            break
        }
    }
    return if (retry && !changed) emptyList() else clauses
}

// Same longest-phrase and whole-word rules as shared/contracts/src/productSearch.ts.
fun List<Product>.searchCatalog(query: String, categories: List<Category> = emptyList()): List<Product> {
    if (query.isBlank()) return this
    val normalized = normalizeSearch(query)
    if (normalized.isEmpty()) return emptyList()
    val literal = " $normalized "
    val words = normalized.split(' ')
    val names = categories.associate { it.id to it.name }
    val matches = rankProducts(names, literal, queryClauses(words, retry = false))
    if (matches.isNotEmpty()) return matches
    val corrected = queryClauses(words, retry = true)
    return if (corrected.isEmpty()) emptyList() else rankProducts(names, literal, corrected)
}

private fun List<Product>.rankProducts(names: Map<String, String>, literal: String, clauses: List<List<String>>): List<Product> {
    return mapNotNull { product ->
        val title = " ${normalizeSearch(product.name)} "
        val fields = listOfNotNull(names[product.categoryId], product.description) + product.colors
        val details = fields.joinToString(" | ", prefix = " ", postfix = " ", transform = ::normalizeSearch)
            .replace("хөх хэсэг", "цээж хэсэг")
        var score = when {
            title == literal -> 2
            title.contains(literal) -> 1
            else -> 0
        }
        for (options in clauses) {
            if (options.any { title.contains(it) }) score += 3
            else if (options.none { details.contains(it) }) return@mapNotNull null
        }
        product to score
    }.sortedByDescending { it.second }.map { it.first }
}
