import { describe, expect, it } from "vitest";
import { CampaignMutationSchema } from "@reflex/contracts";
import { mapCampaign, mapCategory, mapOrder } from "../src/lib/firestore";

describe("firestore compatibility", () => {
    it("maps legacy flat delivery fields into the new order contract", () => {
        const order = mapOrder("order_1", {
            userId: "user_1",
            phone: "+97699112233",
            items: [
                {
                    productId: "product_1",
                    productName: "Legacy Product",
                    size: "M",
                    price: 25000,
                    quantity: 2,
                },
            ],
            deliveryOption: "delivery",
            address: "БЗД, 1-р хороо, 10-12",
            deliveryAddress: "БЗД, 1-р хороо, 10-12",
            district: "Баянзүрх",
            districtId: 1,
            khoroo: "1-р хороо",
            horooId: 11,
            building: "10",
            apartment: "12",
            subtotal: 50000,
            deliveryFee: 6000,
            total: 56000,
            status: "pending",
            paymentStatus: "awaiting_payment",
            paymentMethod: "qpay",
            createdAt: "2025-03-01T00:00:00.000Z",
            updatedAt: "2025-03-01T00:05:00.000Z",
        });

        expect(order.deliveryAddress).toMatchObject({
            district: "Баянзүрх",
            khoroo: "1-р хороо",
            building: "10",
            apartment: "12",
        });
        expect(order.items[0]).toMatchObject({
            productId: "product_1",
            unitPrice: 25000,
            quantity: 2,
        });
    });

    it("accepts and preserves collection campaign link types", () => {
        const mutation = CampaignMutationSchema.parse({
            title: "Winter Collection",
            subtitle: null,
            imageUrl: "https://example.com/campaign.jpg",
            videoUrl: null,
            ctaText: "ҮЗЭХ",
            linkType: "collection",
            linkId: "winter-2026",
            externalUrl: null,
            isActive: true,
            sortOrder: 0,
        });

        const campaign = mapCampaign("campaign_1", {
            title: mutation.title,
            subtitle: mutation.subtitle,
            imageUrl: mutation.imageUrl,
            ctaText: mutation.ctaText,
            linkType: mutation.linkType,
            linkId: mutation.linkId,
            externalUrl: mutation.externalUrl,
            isActive: mutation.isActive,
            sortOrder: mutation.sortOrder,
            createdAt: "2025-03-01T00:00:00.000Z",
            updatedAt: "2025-03-01T00:05:00.000Z",
        });

        expect(campaign.linkType).toBe("collection");
        expect(campaign.linkId).toBe("winter-2026");
    });

    it("falls back category timestamps when legacy documents are missing createdAt", () => {
        const category = mapCategory("legacy-category", {
            name: "Legacy",
            sortOrder: 3,
            updatedAt: "2025-03-01T00:05:00.000Z",
        });

        expect(category.createdAt).toBe("2025-03-01T00:05:00.000Z");
        expect(category.updatedAt).toBe("2025-03-01T00:05:00.000Z");
    });
});
