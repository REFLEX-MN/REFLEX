import { groups, footwear, optionalWords, noCorrection } from "./product-search.json";

const aliases = new Map<string, string[]>();
for (const group of groups) {
    const terms = group.split("|");
    // Bound known terms so "suit" won't match "jumpsuit" or "хар" match "харагдана".
    const bounded = terms.map(term => ` ${term} `);
    for (const term of terms) aliases.set(term, bounded);
}

// Expand the broad request only. A specific query like "boots" stays specific.
const shoeTerms = aliases.get("shoes")!;
shoeTerms.push(...footwear.flatMap(key => aliases.get(key)!));

function unknown(word: string) {
    return !aliases.has(word) && !optionalWords.includes(word) && !noCorrection.includes(word);
}

function prefixMatch(word: string) {
    if (word.length < 3 || !unknown(word)) return;
    let match: string[] | undefined;
    for (const [candidate, group] of aliases) {
        if (candidate.includes(" ") || !candidate.startsWith(word)) continue;
        if (match && match !== group) return;
        match = group;
    }
    return match;
}

// At the first difference, skip one inserted, missing, replaced or swapped
// letter. The rest must be identical. Only compare against the small lexicon.
function oneTypo(a: string, b: string) {
    if (Math.abs(a.length - b.length) > 1) return false;
    let i = 0;
    while (i < a.length && a[i] === b[i]) i++;
    if (a.length < b.length) return a.slice(i) === b.slice(i + 1);
    if (a.length > b.length) return a.slice(i + 1) === b.slice(i);
    return a.slice(i + 1) === b.slice(i + 1) ||
        (a[i] === b[i + 1] && a[i + 1] === b[i] && a.slice(i + 2) === b.slice(i + 2));
}

const correctable = /^\p{L}{4,24}$/u;
const spellings = [...aliases].map(([term, group]) => ({ words: term.split(" "), group }));

// A phrase can contain one typo in one word. Never guess a short word, a
// model number, or a spelling that could refer to two different groups.
function correction(words: string[]) {
    let match: string[] | undefined;
    for (const candidate of spellings) {
        if (candidate.words.length !== words.length) continue;
        const i = words.findIndex((word, index) => word !== candidate.words[index]);
        if (i < 0 || !unknown(words[i]) || !correctable.test(words[i]) || !correctable.test(candidate.words[i])) continue;
        if (!oneTypo(words[i], candidate.words[i])) continue;
        if (words.some((word, index) => index !== i && word !== candidate.words[index])) continue;
        if (match && match !== candidate.group) return;
        match = candidate.group;
    }
    return match;
}

function normalize(value: string) {
    return value.normalize("NFKC").toLowerCase().replace(/[^\p{L}\p{N}&]+/gu, " ").trim();
}

interface Searchable {
    name: string;
    description: string;
    colors: string[];
    brand?: string | null;
    categoryId?: string | null;
}

export function searchCatalog<T extends Searchable>(
    products: T[], query: string, categories: { id: string; name: string }[] = [],
): T[] {
    if (!query.trim()) return products;
    const normalized = normalize(query);
    if (!normalized) return [];
    const literal = ` ${normalized} `;
    const words = normalized.split(" ");
    const names = new Map(categories.map(c => [c.id, c.name]));
    const matches = rankProducts(products, names, literal, queryClauses(words, false));
    if (matches.length) return matches;

    // Only retry when the literal query had no hits, preserving brand and model searches.
    const corrected = queryClauses(words, true);
    return corrected.length ? rankProducts(products, names, literal, corrected) : [];
}

function queryClauses(words: string[], retry: boolean) {
    const clauses: string[][] = [];
    let changed = false;
    for (let i = 0; i < words.length;) {
        // Longest phrases win ("малгайтай цамц" means hoodie).
        for (let end = Math.min(i + 3, words.length); end > i; end--) {
            const chunk = words.slice(i, end);
            const term = chunk.join(" ");
            const group = aliases.get(term);
            const prefix = retry && !group && i === words.length - 1 ? prefixMatch(term) : undefined;
            const guess = prefix ?? (retry && !group && chunk.some(unknown) ? correction(chunk) : undefined);
            if (!group && !guess && end > i + 1) continue;
            if (retry && optionalWords.includes(term)) {
                changed = true;
            } else if (retry && words.length > 1 && group === aliases.get("jeans")) {
                // "jins yubka" describes a denim skirt. Keep "jins" alone specific.
                clauses.push([...group!, ...aliases.get("denim")!]);
                changed = true;
            } else {
                if (guess) changed = true;
                clauses.push(group ?? (guess ? [term, ...guess] : [term]));
            }
            i = end;
            break;
        }
    }
    return retry && !changed ? [] : clauses;
}

function rankProducts<T extends Searchable>(products: T[], names: Map<string, string>, literal: string, clauses: string[][]): T[] {
    const results = [];
    for (const product of products) {
        const title = " " + normalize(product.name) + " ";
        const fields = [product.brand ?? "", ...product.colors, names.get(product.categoryId ?? "") ?? "", product.description];
        // In fit descriptions "хөх хэсэг" refers to the chest, not a blue color.
        const details = " " + fields.map(normalize).join(" | ").replaceAll("хөх хэсэг", "цээж хэсэг") + " ";
        // Break ties between equally good title matches before using catalog order.
        let score = title === literal ? 2 : title.includes(literal) ? 1 : 0;
        const matches = clauses.every(options => {
            if (options.some(term => title.includes(term))) {
                score += 3;
                return true;
            }
            return options.some(term => details.includes(term));
        });
        if (matches) results.push({ product, score });
    }
    return results.sort((a, b) => b.score - a.score).map(result => result.product);
}
