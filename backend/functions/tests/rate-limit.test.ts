import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { assertRateLimit, resetRateLimits } from "../src/lib/rate-limit";

describe("instance rate limits", () => {
    beforeEach(() => {
        resetRateLimits();
        vi.useFakeTimers();
        vi.setSystemTime(0);
    });

    afterEach(() => {
        vi.useRealTimers();
        vi.restoreAllMocks();
    });

    it("keeps long windows when a shorter scope triggers pruning", () => {
        const longWindow = { max: 1, windowMs: 60_000 };
        assertRateLimit("long", "account", longWindow);
        for (let index = 0; index < 9999; index += 1) {
            assertRateLimit("short", String(index), { max: 1, windowMs: 100 });
        }

        vi.setSystemTime(101);
        assertRateLimit("short", "new", { max: 1, windowMs: 100 });
        expect(() => assertRateLimit("long", "account", longWindow)).toThrow(
            expect.objectContaining({ statusCode: 429, code: "rate_limited" }),
        );
    });

    it("bounds active keys without evicting limits and admits new keys after expiry", () => {
        const options = { max: 2, windowMs: 1000 };
        for (let index = 0; index < 10_000; index += 1) {
            assertRateLimit("checkout", String(index), options);
        }

        const iterator = vi.spyOn(Map.prototype, Symbol.iterator);
        for (let index = 0; index < 10; index += 1) {
            expect(() => assertRateLimit("checkout", `overflow:${index}`, options)).toThrow(
                expect.objectContaining({ statusCode: 429, code: "rate_limited" }),
            );
        }
        expect(iterator).not.toHaveBeenCalled();
        iterator.mockRestore();
        expect(() => assertRateLimit("checkout", "0", options)).not.toThrow();
        expect(() => assertRateLimit("checkout", "0", options)).toThrow();

        vi.setSystemTime(1000);
        expect(() => assertRateLimit("checkout", "new", options)).not.toThrow();
    });
});
