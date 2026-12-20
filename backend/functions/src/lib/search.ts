import { algoliasearch } from "algoliasearch";
import { getAlgoliaConfig } from "../config";

function getClient() {
    const { appId, adminApiKey } = getAlgoliaConfig();
    const apiKey = adminApiKey.trim();
    if (!appId || !apiKey) {
        return null;
    }
    return algoliasearch(appId, apiKey);
}

export async function upsertAlgoliaProduct(product: {
    id: string;
    name: string;
    description: string;
    price: number;
    salePrice?: number | null;
    saleEndsAt?: string | null;
    categoryId?: string | null;
    featured: boolean;
    isNewArrival: boolean;
    status: string;
    images: Array<{ url: string }>;
    sizes: string[];
    stock: Record<string, number>;
    sortOrder: number;
    updatedAt: string;
}) {
    const client = getClient();
    const { indexName } = getAlgoliaConfig();
    if (!client) {
        console.error("algolia_product_upsert_skipped", {
            productId: product.id,
            reason: "admin_credentials_missing",
        });
        return;
    }
    await client.saveObjects({
        indexName,
        objects: [
            {
                objectID: product.id,
                name: product.name,
                description: product.description,
                price: product.price,
                salePrice: product.salePrice ?? null,
                // Apps reading hits should treat a past saleEndsAt as no sale;
                // endExpiredSales clears both fields within minutes.
                saleEndsAt: product.saleEndsAt ?? null,
                categoryId: product.categoryId ?? null,
                featured: product.featured,
                isNewArrival: product.isNewArrival,
                status: product.status,
                images: product.images.map((image) => image.url),
                sizes: product.sizes,
                stock: product.stock,
                sortOrder: product.sortOrder,
                updatedAt: product.updatedAt,
            },
        ],
    });
}

export async function deleteAlgoliaProduct(productId: string) {
    const client = getClient();
    const { indexName } = getAlgoliaConfig();
    if (!client) {
        console.error("algolia_product_delete_skipped", {
            productId,
            reason: "admin_credentials_missing",
        });
        return;
    }
    await client.deleteObjects({
        indexName,
        objectIDs: [productId],
    });
}
