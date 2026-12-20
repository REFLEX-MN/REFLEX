import * as logger from "firebase-functions/logger";
import { asNumber, asString } from "./utils";

const KHANBANK_RATES_URL = "https://api.khanbank.com/v1/rates";
const RATES_CACHE_TTL_MS = 6 * 60 * 60 * 1000;
const RATES_FETCH_TIMEOUT_MS = 5_000;
// Currencies REFLEX sources inventory in: USD, Chinese yuan, Korean won,
// euro. Order here is the display order in the admin app.
const TRACKED_CURRENCIES = ["USD", "CNY", "KRW", "EUR"];

export type ExchangeRate = {
    currency: string;
    midRate: number;
    buyRate: number | null;
    sellRate: number | null;
};

export type ExchangeRatesResult = {
    rates: ExchangeRate[];
    fetchedAt: string;
    source: string;
};

// IMF DataMapper: annual values with current-year estimates and forecasts.
// PCPIPCH = CPI inflation %, NGDP_RPCH = real GDP growth %, LUR = unemployment %.
const IMF_MACRO_URL = "https://www.imf.org/external/datamapper/api/v1/PCPIPCH/NGDP_RPCH/LUR/MNG";
const MACRO_CACHE_TTL_MS = 24 * 60 * 60 * 1000;
const MACRO_FETCH_TIMEOUT_MS = 8_000;
const MACRO_INDICATORS: Array<{ imfCode: string; code: string }> = [
    { imfCode: "PCPIPCH", code: "inflation" },
    { imfCode: "NGDP_RPCH", code: "gdpGrowth" },
    { imfCode: "LUR", code: "unemployment" },
];

export type MacroIndicator = {
    code: string;
    year: number;
    value: number;
    previousYear: number | null;
    previousValue: number | null;
};

export type MacroIndicatorsResult = {
    indicators: MacroIndicator[];
    fetchedAt: string;
    source: string;
};

let cached: { result: ExchangeRatesResult; fetchedAtMs: number } | null = null;
let cachedMacro: { result: MacroIndicatorsResult; fetchedAtMs: number } | null = null;
let ratesInflight: Promise<ExchangeRatesResult | null> | null = null;
let macroInflight: Promise<MacroIndicatorsResult | null> | null = null;

export function resetExchangeRatesCache() {
    cached = null;
    cachedMacro = null;
    ratesInflight = null;
    macroInflight = null;
}

// IMF years and "current year" must follow the store's timezone, not the
// server's UTC clock — otherwise the dashboard lags a year for the first
// 8 hours of Jan 1 in Ulaanbaatar.
function ulaanbaatarYear(now = new Date()): number {
    return Number.parseInt(
        new Intl.DateTimeFormat("en-US", { timeZone: "Asia/Ulaanbaatar", year: "numeric" }).format(now),
        10,
    );
}

export function parseKhanbankRates(payload: unknown): ExchangeRate[] {
    if (!Array.isArray(payload)) return [];
    const byCurrency = new Map<string, ExchangeRate>();
    for (const entry of payload) {
        if (typeof entry !== "object" || entry == null) continue;
        const record = entry as Record<string, unknown>;
        const currency = asString(record.currency).toUpperCase();
        if (!TRACKED_CURRENCIES.includes(currency)) continue;
        const midRate = asNumber(record.midRate);
        if (!(midRate > 0)) continue;
        const buyRate = asNumber(record.buyRate);
        const sellRate = asNumber(record.sellRate);
        byCurrency.set(currency, {
            currency,
            midRate,
            buyRate: buyRate > 0 ? buyRate : null,
            sellRate: sellRate > 0 ? sellRate : null,
        });
    }
    return TRACKED_CURRENCIES
        .map((currency) => byCurrency.get(currency))
        .filter((rate): rate is ExchangeRate => rate != null);
}

async function fetchExchangeRates(fetchImpl: typeof fetch): Promise<ExchangeRatesResult | null> {
    try {
        const response = await fetchImpl(KHANBANK_RATES_URL, {
            signal: AbortSignal.timeout(RATES_FETCH_TIMEOUT_MS),
            headers: { accept: "application/json" },
        });
        if (!response.ok) {
            throw new Error(`unexpected status ${response.status}`);
        }
        const rates = parseKhanbankRates(await response.json());
        if (rates.length === 0) {
            throw new Error("no tracked currencies in response");
        }
        const result: ExchangeRatesResult = {
            rates,
            fetchedAt: new Date().toISOString(),
            source: "Хаан банк",
        };
        cached = { result, fetchedAtMs: Date.now() };
        return result;
    } catch (error) {
        logger.warn("market.exchange_rates_fetch_failed", { error: String(error) });
        return cached?.result ?? null;
    }
}

/**
 * Live MNT exchange rates for the admin dashboard, cached in memory for six
 * hours. Best-effort: on fetch failure this serves the stale cache if one
 * exists, otherwise null — the dashboard must never fail because a bank API
 * is down. Stale-while-revalidate: once a cache exists, an expired TTL never
 * blocks the request — the stale value is served and the refresh runs in the
 * background. Only the first-ever call on an instance awaits the network.
 */
export async function getMarketExchangeRates(
    fetchImpl: typeof fetch = fetch,
): Promise<ExchangeRatesResult | null> {
    if (cached && Date.now() - cached.fetchedAtMs < RATES_CACHE_TTL_MS) {
        return cached.result;
    }
    const refresh = ratesInflight ?? (ratesInflight = fetchExchangeRates(fetchImpl)
        .finally(() => { ratesInflight = null; }));
    if (cached) {
        return cached.result;
    }
    return refresh;
}

export function parseImfMacroIndicators(payload: unknown, currentYear: number): MacroIndicator[] {
    if (typeof payload !== "object" || payload == null) return [];
    const values = (payload as Record<string, unknown>).values;
    if (typeof values !== "object" || values == null) return [];

    const indicators: MacroIndicator[] = [];
    for (const { imfCode, code } of MACRO_INDICATORS) {
        const series = (values as Record<string, unknown>)[imfCode];
        if (typeof series !== "object" || series == null) continue;
        const mongolia = (series as Record<string, unknown>).MNG;
        if (typeof mongolia !== "object" || mongolia == null) continue;

        const byYear = new Map<number, number>();
        for (const [yearKey, rawValue] of Object.entries(mongolia as Record<string, unknown>)) {
            const year = Number.parseInt(yearKey, 10);
            if (!Number.isFinite(year) || typeof rawValue !== "number" || !Number.isFinite(rawValue)) continue;
            byYear.set(year, rawValue);
        }

        // Latest year that is not a far-future forecast: prefer the current
        // year's IMF estimate, otherwise the newest available past year.
        const availableYears = Array.from(byYear.keys()).filter((year) => year <= currentYear);
        if (availableYears.length === 0) continue;
        const year = Math.max(...availableYears);
        const previousYear = byYear.has(year - 1) ? year - 1 : null;
        indicators.push({
            code,
            year,
            value: byYear.get(year) as number,
            previousYear,
            previousValue: previousYear == null ? null : byYear.get(previousYear) as number,
        });
    }
    return indicators;
}

async function fetchMacroIndicators(fetchImpl: typeof fetch): Promise<MacroIndicatorsResult | null> {
    try {
        const response = await fetchImpl(IMF_MACRO_URL, {
            signal: AbortSignal.timeout(MACRO_FETCH_TIMEOUT_MS),
            headers: { accept: "application/json" },
        });
        if (!response.ok) {
            throw new Error(`unexpected status ${response.status}`);
        }
        const indicators = parseImfMacroIndicators(await response.json(), ulaanbaatarYear());
        if (indicators.length === 0) {
            throw new Error("no indicators in response");
        }
        const result: MacroIndicatorsResult = {
            indicators,
            fetchedAt: new Date().toISOString(),
            source: "ОУВС (IMF)",
        };
        cachedMacro = { result, fetchedAtMs: Date.now() };
        return result;
    } catch (error) {
        logger.warn("market.macro_indicators_fetch_failed", { error: String(error) });
        return cachedMacro?.result ?? null;
    }
}

/**
 * Mongolia macro indicators (inflation, GDP growth, unemployment) from the
 * public IMF DataMapper API, cached for a day. Best-effort like the exchange
 * rates: stale cache on failure, otherwise null, and stale-while-revalidate
 * so an expired cache never blocks the dashboard request.
 */
export async function getMacroIndicators(
    fetchImpl: typeof fetch = fetch,
): Promise<MacroIndicatorsResult | null> {
    if (cachedMacro && Date.now() - cachedMacro.fetchedAtMs < MACRO_CACHE_TTL_MS) {
        return cachedMacro.result;
    }
    const refresh = macroInflight ?? (macroInflight = fetchMacroIndicators(fetchImpl)
        .finally(() => { macroInflight = null; }));
    if (cachedMacro) {
        return cachedMacro.result;
    }
    return refresh;
}
