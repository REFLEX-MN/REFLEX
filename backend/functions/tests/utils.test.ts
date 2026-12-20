import { describe, expect, it } from "vitest";
import {
    asString,
    calculateOrderTotals,
    canonicalJsonStringify,
    chargedLineAmounts,
    chooseUnitPrice,
    formatBoxfoxAddress,
    hashValue,
    isEmulatorRuntime,
    localPhoneDigits,
    normalizeListLimit,
    normalizePhone,
    paymentExpiresAt,
    storageObjectPathFromUrl,
} from "../src/lib/utils";

describe("utils", () => {
    it("treats blank strings as missing when a fallback is provided", () => {
        expect(asString("  APP  ", "fallback")).toBe("APP");
        expect(asString("", "from-secret")).toBe("from-secret");
        expect(asString("   ", "from-secret")).toBe("from-secret");
        expect(asString(undefined, "from-secret")).toBe("from-secret");
        expect(asString(null, "from-secret")).toBe("from-secret");
        // No fallback: blank stays blank.
        expect(asString("")).toBe("");
        expect(asString(42)).toBe("42");
        expect(asString(true)).toBe("true");
    });

    it("normalizes Mongolian phone numbers", () => {
        expect(normalizePhone("99112233")).toBe("+97699112233");
        expect(normalizePhone("+976 9911 2233")).toBe("+97699112233");
        expect(normalizePhone("+86 138 0013 8000")).toBe("+8613800138000");
        expect(normalizePhone("8613800138000")).toBe("8613800138000");
        expect(localPhoneDigits("+97699112233")).toBe("99112233");
    });

    it("chooses sale price only when valid", () => {
        expect(chooseUnitPrice({ price: 20000, salePrice: 15000 })).toBe(15000);
        expect(chooseUnitPrice({ price: 20000, salePrice: 30000 })).toBe(20000);
    });

    it("spreads an order discount over its lines by value", () => {
        expect(chargedLineAmounts([40000, 20000], 0)).toEqual([40000, 20000]);
        expect(chargedLineAmounts([40000, 20000], 5000)).toEqual([36667, 18333]);
        expect(chargedLineAmounts([10000, 10000, 10000], 5000)).toEqual([8333, 8333, 8334]);
        // The leftover 1₮ goes to a line with room, never to the 0₮ line.
        expect(chargedLineAmounts([40000, 40000, 40000, 30000, 0], 5000)).toEqual([38666, 38667, 38667, 29000, 0]);
    });

    it("keeps every discount share between 0 and its line, summing to the discount", () => {
        let seed = 7;
        const random = (max: number) => {
            seed = (seed * 1103515245 + 12345) % 2147483648;
            return seed % max;
        };
        for (let cart = 0; cart < 200; cart += 1) {
            // Repeated prices and 0₮ lines (free gifts) are where rounding bites.
            const lines = Array.from({ length: 2 + random(5) }, () => random(3) === 0 ? 0 : (1 + random(5)) * 10000);
            const gross = lines.reduce((sum, value) => sum + value, 0);
            const discount = Math.min(gross, (1 + random(30)) * 1000 + random(3));
            const charged = chargedLineAmounts(lines, discount);
            const shares = lines.map((value, index) => value - charged[index]);
            expect(shares.reduce((sum, share) => sum + share, 0)).toBe(discount);
            shares.forEach((share, index) => {
                expect(share).toBeGreaterThanOrEqual(0);
                expect(share).toBeLessThanOrEqual(lines[index]);
            });
        }
    });

    it("calculates totals with delivery fee", () => {
        expect(calculateOrderTotals([{ unitPrice: 10000, quantity: 2 }], "delivery")).toEqual({
            subtotal: 20000,
            deliveryFee: 6000,
            total: 26000,
        });
    });

    it("creates stable hashes and expiry timestamps", () => {
        expect(hashValue("abc")).toHaveLength(64);
        expect(paymentExpiresAt("2025-01-01T00:00:00.000Z")).toBe("2025-01-01T00:15:00.000Z");
    });

    it("canonicalizes JSON objects by semantic key order", () => {
        expect(canonicalJsonStringify({
            b: 2,
            a: {
                d: true,
                c: [3, { f: "yes", e: "no" }],
            },
        })).toBe(canonicalJsonStringify({
            a: {
                c: [3, { e: "no", f: "yes" }],
                d: true,
            },
            b: 2,
        }));
    });

    it("normalizes list limits into a safe bounded integer", () => {
        expect(normalizeListLimit(undefined, 100, 500)).toBe(100);
        expect(normalizeListLimit("999", 100, 500)).toBe(500);
        expect(normalizeListLimit("42", 100, 500)).toBe(42);
    });

    it("extracts storage object paths from supported URLs", () => {
        expect(storageObjectPathFromUrl("products/demo.jpg")).toBe("products/demo.jpg");
        expect(storageObjectPathFromUrl("https://storage.googleapis.com/demo-bucket/products/demo.jpg", "demo-bucket")).toBe("products/demo.jpg");
        expect(storageObjectPathFromUrl("https://firebasestorage.googleapis.com/v0/b/demo-bucket/o/products%2Fdemo.jpg?alt=media", "demo-bucket")).toBe("products/demo.jpg");
    });

    it("formats Boxfox addresses with only detailed location info", () => {
        expect(formatBoxfoxAddress({ building: "5-р байр", apartment: "10 тоот" })).toBe("5-р байр, 10 тоот");
        expect(formatBoxfoxAddress({ building: "  A блок ", apartment: " 1201 " })).toBe("A блок, 1201");
    });

    it("detects emulator runtimes from Firebase emulator environment variables", () => {
        const original = process.env.FIREBASE_STORAGE_EMULATOR_HOST;
        delete process.env.FIREBASE_STORAGE_EMULATOR_HOST;
        expect(isEmulatorRuntime()).toBe(false);
        process.env.FIREBASE_STORAGE_EMULATOR_HOST = "127.0.0.1:9199";
        expect(isEmulatorRuntime()).toBe(true);
        if (original == null) {
            delete process.env.FIREBASE_STORAGE_EMULATOR_HOST;
        } else {
            process.env.FIREBASE_STORAGE_EMULATOR_HOST = original;
        }
    });
});
