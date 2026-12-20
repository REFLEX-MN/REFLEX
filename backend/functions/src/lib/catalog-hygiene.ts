import { isoTimestamp } from "./utils";

function isRecord(value: unknown): value is Record<string, unknown> {
    return typeof value === "object" && value !== null;
}

function stringOrNull(value: unknown) {
    return typeof value === "string" && value.trim().length > 0 ? value.trim() : null;
}

export function extractImageUrls(images: unknown): string[] {
    if (!Array.isArray(images)) {
        return [];
    }

    const entries = images
        .map((entry, index) => {
            if (typeof entry === "string") {
                return { url: stringOrNull(entry), sortOrder: index, index };
            }
            if (!isRecord(entry)) {
                return null;
            }
            return {
                url: stringOrNull(entry.url),
                sortOrder: typeof entry.sortOrder === "number" ? entry.sortOrder : index,
                index,
            };
        })
        .filter((entry): entry is { url: string | null; sortOrder: number; index: number } => Boolean(entry?.url))
        .sort((left, right) => left.sortOrder - right.sortOrder || left.index - right.index);

    return Array.from(new Set(entries.map((entry) => entry.url as string)));
}

export function primaryImageUrl(images: unknown) {
    return extractImageUrls(images)[0] || null;
}

export function findPrimaryImageConflict(
    products: Array<{ id: string; images: unknown; status?: string }>,
    candidate: { id?: string; images: unknown },
) {
    const candidatePrimary = primaryImageUrl(candidate.images);
    if (!candidatePrimary) {
        return null;
    }

    for (const product of products) {
        if (candidate.id && product.id === candidate.id) {
            continue;
        }
        if (product.status && product.status !== "active") {
            continue;
        }
        if (primaryImageUrl(product.images) === candidatePrimary) {
            return product.id;
        }
    }

    return null;
}

export function findDuplicateProductGroups(products: Array<{ id: string; name?: string; images?: unknown; createdAt?: unknown }>) {
    const groups = new Map<string, Array<{ id: string; name: string; createdAt: string; primaryImageUrl: string | null }>>();

    for (const product of products) {
        const name = typeof product.name === "string" ? product.name.trim() : "";
        if (!name) continue;
        const key = name.toLowerCase();
        if (!groups.has(key)) {
            groups.set(key, []);
        }
        groups.get(key)?.push({
            id: product.id,
            name,
            createdAt: isoTimestamp(product.createdAt),
            primaryImageUrl: primaryImageUrl(product.images),
        });
    }

    return Array.from(groups.entries())
        .filter(([, group]) => group.length > 1)
        .map(([key, group]) => ({
            key,
            products: group.sort((left, right) => left.createdAt.localeCompare(right.createdAt)),
        }));
}
