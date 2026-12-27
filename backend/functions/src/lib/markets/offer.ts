import { z } from "zod";
import { approvedImage, identify } from "./links";

export const money = z.number().int().positive().max(100_000_000);
export const count = z.number().int().nonnegative().max(100_000_000);
export const Offer = z.object({
    link: z.string().max(2048).refine(value => !!identify(value), "Unsupported product link"),
    title: z.string().trim().min(1).max(300),
    description: z.string().max(4000).default(""),
    seller: z.string().trim().min(1).max(120),
    currency: z.enum(["CNY", "USD"]),
    minimum: count.min(1),
    observedAt: z.number().int().positive().safe(),
    images: z.array(z.string().max(2048).refine(url => !!approvedImage(url), "Unsupported image host")).min(1).max(8),
    variants: z.array(z.object({
        skuId: z.string().trim().min(1).max(128),
        label: z.string().trim().min(1).max(160),
        priceMinor: money, stock: count,
    })).min(1).max(200).refine(rows => new Set(rows.map(v => v.skuId)).size === rows.length, "Duplicate SKU"),
    sold: count.optional(),
    rating: z.number().min(0).max(5).optional(),
    category: z.string().trim().min(1).max(80).optional(),
}).strict();
export const Feed = z.object({ offers: z.array(Offer).min(1).max(50) });
export type Offer = z.infer<typeof Offer>;

// Search cards carry no verified inventory. Keep this shape separate from Offer.
export const LeadBatch = z.object({
    leads: z.array(z.object({
        link: z.string().max(2048).refine(value => !!identify(value), "Unsupported product link"),
        title: z.string().trim().min(2).max(300),
        image: z.string().max(2048).refine(value => !!approvedImage(value), "Unsupported image host").optional(),
    }).strict()).min(1).max(200),
}).strict();
