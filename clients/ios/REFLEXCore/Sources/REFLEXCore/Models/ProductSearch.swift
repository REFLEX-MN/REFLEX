import Foundation

private let aliases: [String: [String]] = {
    var index = [String: [String]]()
    for row in productSearchTerms {
        let terms = row.components(separatedBy: "|")
        let bounded = terms.map { " \($0) " }
        for term in terms { index[term] = bounded }
    }
    let shoes = index["shoes"] ?? []
    let expanded = shoes + footwear.flatMap { index[$0] ?? [] }
    for term in shoes { index[term.trimmingCharacters(in: .whitespaces)] = expanded }
    return index
}()

private func correctable(_ word: String) -> Bool {
    (4...24).contains(word.count) && word.allSatisfy(\.isLetter)
}

private let spellings = aliases.map { ($0.key.components(separatedBy: " "), $0.value) }

private func unknown(_ word: String) -> Bool {
    aliases[word] == nil && !optionalWords.contains(word) && !noCorrection.contains(word)
}

private func prefixMatch(_ word: String) -> [String]? {
    guard word.count >= 3, unknown(word) else { return nil }
    var match: [String]?
    for (candidate, group) in aliases where !candidate.contains(" ") && candidate.hasPrefix(word) {
        if let match, match != group { return nil }
        match = group
    }
    return match
}

private func oneTypo(_ a: [Character], _ b: [Character]) -> Bool {
    guard abs(a.count - b.count) <= 1 else { return false }
    var i = 0
    while i < min(a.count, b.count) && a[i] == b[i] { i += 1 }
    if a.count < b.count { return a.dropFirst(i) == b.dropFirst(i + 1) }
    if a.count > b.count { return a.dropFirst(i + 1) == b.dropFirst(i) }
    return a.dropFirst(i + 1) == b.dropFirst(i + 1) ||
        (i + 1 < a.count && a[i] == b[i + 1] && a[i + 1] == b[i] && a.dropFirst(i + 2) == b.dropFirst(i + 2))
}

private func correction(_ words: [String]) -> [String]? {
    var match: [String]?
    for (candidate, group) in spellings where candidate.count == words.count {
        guard let i = words.indices.first(where: { words[$0] != candidate[$0] }),
              unknown(words[i]), correctable(words[i]), correctable(candidate[i]),
              oneTypo(Array(words[i]), Array(candidate[i])),
              words.indices.allSatisfy({ $0 == i || words[$0] == candidate[$0] }) else { continue }
        if let match, match != group { return nil }
        match = group
    }
    return match
}

private func queryClauses(_ words: [String], retry: Bool) -> [[String]] {
    var clauses = [[String]]()
    var changed = false
    var i = 0
    while i < words.count {
        for end in stride(from: min(i + 3, words.count), through: i + 1, by: -1) {
            let chunk = Array(words[i..<end])
            let term = chunk.joined(separator: " ")
            let group = aliases[term]
            let prefix = retry && group == nil && i == words.count - 1 ? prefixMatch(term) : nil
            let guess = prefix ?? (retry && group == nil && chunk.contains(where: unknown) ? correction(chunk) : nil)
            if group == nil && guess == nil && end > i + 1 { continue }
            if retry && optionalWords.contains(term) {
                changed = true
            } else if retry && words.count > 1, let group, group == aliases["jeans"] {
                clauses.append(group + (aliases["denim"] ?? []))
                changed = true
            } else {
                if guess != nil { changed = true }
                clauses.append(group ?? ([term] + (guess ?? [])))
            }
            i = end
            break
        }
    }
    return retry && !changed ? [] : clauses
}

private func normalizeSearch(_ text: String) -> String {
    text.precomposedStringWithCompatibilityMapping.lowercased()
        .split { !$0.isLetter && !$0.isNumber && $0 != "&" }
        .joined(separator: " ")
}

public extension Array where Element == Product {
    /// Same longest-phrase and whole-word rules as shared/contracts/src/productSearch.ts.
    func searchCatalog(_ query: String, categories: [Category] = []) -> [Product] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return self }
        let normalized = normalizeSearch(trimmed)
        guard !normalized.isEmpty else { return [] }
        let literal = " " + normalized + " "
        let words = normalized.components(separatedBy: " ")
        let names = Dictionary(categories.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let matches = rankProducts(names, literal, queryClauses(words, retry: false))
        guard matches.isEmpty else { return matches }
        let corrected = queryClauses(words, retry: true)
        return corrected.isEmpty ? [] : rankProducts(names, literal, corrected)
    }

    private func rankProducts(_ names: [String: String], _ literal: String, _ clauses: [[String]]) -> [Product] {
        var results: [(product: Product, score: Int)] = []
        products: for product in self {
            let title = " " + normalizeSearch(product.name) + " "
            let fields = [product.categoryId.flatMap { names[$0] } ?? "", product.description] + product.colors
            let details = " " + fields.map(normalizeSearch).joined(separator: " | ")
                .replacingOccurrences(of: "хөх хэсэг", with: "цээж хэсэг") + " "
            var score = title == literal ? 2 : (title.contains(literal) ? 1 : 0)
            for options in clauses {
                if options.contains(where: { title.contains($0) }) {
                    score += 3
                } else if !options.contains(where: { details.contains($0) }) {
                    continue products
                }
            }
            results.append((product, score))
        }
        return results.sorted { $0.score > $1.score }.map(\.product)
    }
}
