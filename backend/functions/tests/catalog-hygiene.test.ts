import { describe, expect, it } from "vitest";
import {
    extractImageUrls,
    findDuplicateProductGroups,
    findPrimaryImageConflict,
    primaryImageUrl,
} from "../src/lib/catalog-hygiene";

describe("catalog hygiene", () => {
    it("extracts ordered unique image URLs", () => {
        expect(extractImageUrls([
            { url: "https://cdn.example.invalid/b.jpg", sortOrder: 2 },
            "https://cdn.example.invalid/a.jpg",
            { url: "https://cdn.example.invalid/b.jpg", sortOrder: 1 },
        ])).toEqual([
            "https://cdn.example.invalid/a.jpg",
            "https://cdn.example.invalid/b.jpg",
        ]);
        expect(primaryImageUrl([
            { url: "https://cdn.example.invalid/b.jpg", sortOrder: 2 },
            { url: "https://cdn.example.invalid/a.jpg", sortOrder: 0 },
        ])).toBe("https://cdn.example.invalid/a.jpg");
    });

    it("detects primary image conflicts across active products", () => {
        expect(findPrimaryImageConflict([
            {
                id: "product-1",
                status: "active",
                images: [{ url: "https://cdn.example.invalid/a.jpg", sortOrder: 0 }],
            },
            {
                id: "product-2",
                status: "archived",
                images: [{ url: "https://cdn.example.invalid/b.jpg", sortOrder: 0 }],
            },
        ], {
            images: [{ url: "https://cdn.example.invalid/a.jpg", sortOrder: 0 }],
        })).toBe("product-1");
    });

    it("groups duplicate products by normalized name", () => {
        expect(findDuplicateProductGroups([
            {
                id: "product-1",
                name: "Reflex Tee",
                createdAt: "2025-01-01T00:00:00.000Z",
                images: [{ url: "https://cdn.example.invalid/a.jpg", sortOrder: 0 }],
            },
            {
                id: "product-2",
                name: " reflex tee ",
                createdAt: "2025-01-02T00:00:00.000Z",
                images: [{ url: "https://cdn.example.invalid/b.jpg", sortOrder: 0 }],
            },
            {
                id: "product-3",
                name: "Reflex Hoodie",
                createdAt: "2025-01-03T00:00:00.000Z",
                images: [{ url: "https://cdn.example.invalid/c.jpg", sortOrder: 0 }],
            },
        ])).toEqual([
            {
                key: "reflex tee",
                products: [
                    {
                        id: "product-1",
                        name: "Reflex Tee",
                        createdAt: "2025-01-01T00:00:00.000Z",
                        primaryImageUrl: "https://cdn.example.invalid/a.jpg",
                    },
                    {
                        id: "product-2",
                        name: "reflex tee",
                        createdAt: "2025-01-02T00:00:00.000Z",
                        primaryImageUrl: "https://cdn.example.invalid/b.jpg",
                    },
                ],
            },
        ]);
    });
});
