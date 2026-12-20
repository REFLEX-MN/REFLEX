import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { cachedAsync, type AsyncCacheEntry } from "../src/lib/async-cache";
import { CATALOG_PRODUCTS_FRESH_MS } from "../src/lib/catalog-warm";

vi.mock("firebase-functions/logger", () => ({ warn: vi.fn() }));

const MINUTE = 60_000;
const KEY = "__all__:500";

describe("catalog warm job against the product cache", () => {
    let cache: Map<string, AsyncCacheEntry<string>>;

    beforeEach(() => {
        cache = new Map();
        vi.useFakeTimers();
        vi.setSystemTime(new Date("2026-10-06T00:00:00Z"));
    });

    afterEach(() => vi.useRealTimers());

    const warm = (producer: () => Promise<string>) =>
        cachedAsync(cache, KEY, producer, "refresh.failed", {
            ttlMs: CATALOG_PRODUCTS_FRESH_MS,
            waitForRefresh: true,
        });
    const shop = (producer: () => Promise<string>) =>
        cachedAsync(cache, KEY, producer, "refresh.failed", { ttlMs: CATALOG_PRODUCTS_FRESH_MS });

    it("waits for the reload when the list is stale, so it finishes while CPU is allocated", async () => {
        let version = 0;
        const producer = vi.fn(async () => `products-v${++version}`);
        await warm(producer);

        await vi.advanceTimersByTimeAsync(CATALOG_PRODUCTS_FRESH_MS + 1);
        // A shopper still gets the stale list at once...
        await expect(shop(producer)).resolves.toBe("products-v1");
        // ...but the warm request waits for the same reload, without a second load.
        await expect(warm(producer)).resolves.toBe("products-v2");
        expect(producer).toHaveBeenCalledTimes(2);
    });

    it("answers with the stale list when the reload fails", async () => {
        let fail = false;
        const producer = vi.fn(async () => {
            if (fail) throw new Error("firestore unavailable");
            return "products";
        });
        await warm(producer);

        fail = true;
        await vi.advanceTimersByTimeAsync(CATALOG_PRODUCTS_FRESH_MS + 1);
        await expect(warm(producer)).resolves.toBe("products");
    });

    // A full day with no shoppers (like night time), with one ping a minute:
    // shoppers always hit memory, and the list loads once per 5 minutes.
    it("keeps the list in memory all day with one load per 5 minutes", async () => {
        // A slow Firestore load, since the database sits across the Pacific.
        const producer = vi.fn(() => new Promise<string>((resolve) => {
            setTimeout(() => resolve("products"), 2_000);
        }));
        const servedFromMemory = () => {
            const entry = cache.get(KEY);
            return entry?.value !== undefined && entry.staleUntil > Date.now();
        };

        for (let minute = 0; minute < 24 * 60; minute += 1) {
            void warm(producer);
            for (let second = 0; second < 60; second += 10) {
                await vi.advanceTimersByTimeAsync(10_000);
                // The very first cold load needs its 2s before it can serve.
                if (minute > 0) expect(servedFromMemory()).toBe(true);
            }
        }

        expect(producer).toHaveBeenCalledTimes((24 * 60) / 5);
    });
});
