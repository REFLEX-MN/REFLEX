import { beforeEach, describe, expect, it, vi } from "vitest";
import {
    getMacroIndicators,
    getMarketExchangeRates,
    parseImfMacroIndicators,
    parseKhanbankRates,
    resetExchangeRatesCache,
} from "../src/lib/market-insights";

const khanbankPayload = [
    { currency: "USD", midRate: 3580.84, buyRate: 3570, sellRate: 3595, name: "АНУ ДОЛЛАР" },
    { currency: "CNY", midRate: 527.53, buyRate: 525.5, sellRate: 529.5, name: "БНХАУ ЮАНЬ" },
    { currency: "AUD", midRate: 2467.18, buyRate: 2441, sellRate: 2527, name: "АВСТРАЛИ ДОЛЛАР" },
    { currency: "KRW", midRate: 2.61, buyRate: 2.55, sellRate: 2.67, name: "БНСУ ВОН" },
    { currency: "EUR", midRate: 0, buyRate: 0, sellRate: 0, name: "ЕВРО" },
];

const imfPayload = {
    values: {
        PCPIPCH: {
            MNG: { "2024": 6.2, "2025": 8.6, "2026": 7.4, "2027": 7.2 },
        },
        NGDP_RPCH: {
            MNG: { "2024": 5.1, "2025": 6.8, "2026": 5.3, "2027": 5.3 },
        },
        LUR: {
            MNG: { "2024": 5.9, "2025": 5.3, "2026": 5, "2027": 5 },
        },
    },
};

function jsonResponse(payload: unknown, ok = true, status = 200) {
    return {
        ok,
        status,
        json: async () => payload,
    } as unknown as Response;
}

beforeEach(() => {
    resetExchangeRatesCache();
});

describe("parseKhanbankRates", () => {
    it("keeps only tracked currencies in display order and drops zero rates", () => {
        const rates = parseKhanbankRates(khanbankPayload);
        expect(rates.map((rate) => rate.currency)).toEqual(["USD", "CNY", "KRW"]);
        expect(rates[0]).toEqual({
            currency: "USD",
            midRate: 3580.84,
            buyRate: 3570,
            sellRate: 3595,
        });
    });

    it("returns an empty list for malformed payloads", () => {
        expect(parseKhanbankRates(null)).toEqual([]);
        expect(parseKhanbankRates({ rates: [] })).toEqual([]);
        expect(parseKhanbankRates(["not-an-object", 42])).toEqual([]);
    });
});

describe("parseImfMacroIndicators", () => {
    it("picks the current-year estimate with the previous year for context", () => {
        const indicators = parseImfMacroIndicators(imfPayload, 2026);
        expect(indicators).toEqual([
            { code: "inflation", year: 2026, value: 7.4, previousYear: 2025, previousValue: 8.6 },
            { code: "gdpGrowth", year: 2026, value: 5.3, previousYear: 2025, previousValue: 6.8 },
            { code: "unemployment", year: 2026, value: 5, previousYear: 2025, previousValue: 5.3 },
        ]);
    });

    it("falls back to the latest available past year and ignores far-future forecasts", () => {
        const indicators = parseImfMacroIndicators(imfPayload, 2030);
        expect(indicators[0]).toMatchObject({ code: "inflation", year: 2027, value: 7.2 });
    });

    it("returns an empty list for malformed payloads", () => {
        expect(parseImfMacroIndicators(null, 2026)).toEqual([]);
        expect(parseImfMacroIndicators({ values: null }, 2026)).toEqual([]);
        expect(parseImfMacroIndicators({ values: { PCPIPCH: { MNG: { bad: "x" } } } }, 2026)).toEqual([]);
    });
});

describe("getMarketExchangeRates", () => {
    it("fetches once and serves the cache afterwards", async () => {
        const fetchImpl = vi.fn(async () => jsonResponse(khanbankPayload));
        const first = await getMarketExchangeRates(fetchImpl as unknown as typeof fetch);
        const second = await getMarketExchangeRates(fetchImpl as unknown as typeof fetch);

        expect(first?.rates.map((rate) => rate.currency)).toEqual(["USD", "CNY", "KRW"]);
        expect(first?.source).toBe("Хаан банк");
        expect(second).toBe(first);
        expect(fetchImpl).toHaveBeenCalledTimes(1);
    });

    it("returns null when the API fails and nothing is cached", async () => {
        const fetchImpl = vi.fn(async () => jsonResponse({}, false, 503));
        expect(await getMarketExchangeRates(fetchImpl as unknown as typeof fetch)).toBeNull();
    });

    it("never throws on network errors", async () => {
        const fetchImpl = vi.fn(async () => {
            throw new Error("network down");
        });
        expect(await getMarketExchangeRates(fetchImpl as unknown as typeof fetch)).toBeNull();
    });

    it("serves the stale cache immediately after the TTL and refreshes in the background", async () => {
        vi.useFakeTimers({ toFake: ["Date"] });
        try {
            const fetchImpl = vi.fn(async () => jsonResponse(khanbankPayload));
            const first = await getMarketExchangeRates(fetchImpl as unknown as typeof fetch);
            expect(fetchImpl).toHaveBeenCalledTimes(1);

            vi.setSystemTime(Date.now() + 7 * 60 * 60 * 1000);
            const second = await getMarketExchangeRates(fetchImpl as unknown as typeof fetch);
            // The expired cache is served without waiting on the network...
            expect(second).toBe(first);
            // ...while a single background refresh fires.
            expect(fetchImpl).toHaveBeenCalledTimes(2);

            await new Promise((resolve) => setImmediate(resolve));
            const third = await getMarketExchangeRates(fetchImpl as unknown as typeof fetch);
            expect(fetchImpl).toHaveBeenCalledTimes(2);
            expect(third).not.toBe(first);
        } finally {
            vi.useRealTimers();
        }
    });
});

describe("getMacroIndicators", () => {
    it("fetches, parses, and caches IMF indicators", async () => {
        const fetchImpl = vi.fn(async () => jsonResponse(imfPayload));
        const first = await getMacroIndicators(fetchImpl as unknown as typeof fetch);
        const second = await getMacroIndicators(fetchImpl as unknown as typeof fetch);

        expect(first?.indicators.map((indicator) => indicator.code))
            .toEqual(["inflation", "gdpGrowth", "unemployment"]);
        expect(first?.source).toBe("ОУВС (IMF)");
        expect(second).toBe(first);
        expect(fetchImpl).toHaveBeenCalledTimes(1);
    });

    it("returns null when the API fails and nothing is cached", async () => {
        const fetchImpl = vi.fn(async () => jsonResponse(null, false, 500));
        expect(await getMacroIndicators(fetchImpl as unknown as typeof fetch)).toBeNull();
    });
});
