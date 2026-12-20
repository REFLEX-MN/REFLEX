import { createHash, randomUUID } from "crypto";
import { Timestamp } from "firebase-admin/firestore";
import { DEFAULT_DELIVERY_FEE, PAYMENT_EXPIRY_MINUTES } from "../config";

export function nowIso(): string {
    return new Date().toISOString();
}

export function isoTimestamp(value: unknown, fallback = nowIso()): string {
    if (!value) return fallback;
    if (value instanceof Timestamp) {
        return value.toDate().toISOString();
    }
    if (value instanceof Date) {
        return value.toISOString();
    }
    if (typeof value === "string") {
        const parsed = Date.parse(value);
        return Number.isNaN(parsed) ? fallback : new Date(parsed).toISOString();
    }
    if (typeof value === "object" && value !== null && "toDate" in value && typeof value.toDate === "function") {
        return value.toDate().toISOString();
    }
    return fallback;
}

export function normalizePhone(rawPhone: string): string {
    const trimmed = rawPhone.trim();
    const digits = rawPhone.replace(/\D/g, "");
    if (trimmed.startsWith("+") && digits.length >= 8 && digits.length <= 15) {
        return `+${digits}`;
    }
    if (digits.startsWith("976") && digits.length === 11) {
        return `+${digits}`;
    }
    if (digits.length === 8) {
        return `+976${digits}`;
    }
    return trimmed;
}

export function localPhoneDigits(rawPhone: string): string {
    const normalized = normalizePhone(rawPhone);
    return normalized.replace(/^\+976/, "");
}

export function formatAddress(address: {
    district: string;
    khoroo: string;
    building: string;
    apartment: string;
}): string {
    return [address.district, address.khoroo, `${address.building}, ${address.apartment}`]
        .map((value) => value.trim())
        .filter(Boolean)
        .join(", ");
}

export function formatBoxfoxAddress(address: {
    building: string;
    apartment: string;
}): string {
    return [address.building, address.apartment]
        .map((value) => value.trim())
        .filter(Boolean)
        .join(", ");
}

export function hashValue(value: string): string {
    return createHash("sha256").update(value).digest("hex");
}

function canonicalJsonValue(value: unknown): unknown {
    if (Array.isArray(value)) {
        return value.map((entry) => entry === undefined ? null : canonicalJsonValue(entry));
    }
    if (value && typeof value === "object") {
        return Object.keys(value as Record<string, unknown>)
            .sort()
            .reduce<Record<string, unknown>>((acc, key) => {
                const entry = (value as Record<string, unknown>)[key];
                if (entry !== undefined && typeof entry !== "function" && typeof entry !== "symbol") {
                    acc[key] = canonicalJsonValue(entry);
                }
                return acc;
            }, {});
    }
    return value;
}

export function canonicalJsonStringify(value: unknown): string {
    return JSON.stringify(canonicalJsonValue(value));
}

export function newId(): string {
    return randomUUID();
}

export function asString(value: unknown, fallback = ""): string {
    // Blank strings must fall through to the fallback. Firestore mobile settings
    // and similar docs often store "" for unset Algolia fields; treating those as
    // real values blocked env/secret defaults and broke client search config.
    if (typeof value === "string") {
        const trimmed = value.trim();
        return trimmed || fallback;
    }
    if (typeof value === "number" || typeof value === "boolean") return String(value);
    return fallback;
}

export function asNumber(value: unknown, fallback = 0): number {
    if (typeof value === "number" && Number.isFinite(value)) return value;
    if (typeof value === "string" && value.trim()) {
        const parsed = Number(value);
        return Number.isFinite(parsed) ? parsed : fallback;
    }
    return fallback;
}

export function asBoolean(value: unknown, fallback = false): boolean {
    if (typeof value === "boolean") return value;
    if (typeof value === "string") {
        const normalized = value.trim().toLowerCase();
        if (["true", "1", "yes", "on"].includes(normalized)) return true;
        if (["false", "0", "no", "off"].includes(normalized)) return false;
    }
    return fallback;
}

type SaleFields = { price?: unknown; salePrice?: unknown; saleEndsAt?: unknown };

/**
 * A product is on sale while salePrice is above 0 and below price, and
 * saleEndsAt (when set) is still ahead. A saleEndsAt we cannot read counts
 * as ended.
 */
export function isSaleLive(product: SaleFields, now = Date.now()): boolean {
    const price = asNumber(product.price);
    const salePrice = asNumber(product.salePrice);
    if (!(salePrice > 0 && salePrice < price)) return false;
    if (!product.saleEndsAt) return true;
    const endsAtMs = Date.parse(isoTimestamp(product.saleEndsAt, ""));
    return Number.isFinite(endsAtMs) && endsAtMs > now;
}

export function chooseUnitPrice(product: SaleFields, now = Date.now()): number {
    return Math.round(isSaleLive(product, now) ? asNumber(product.salePrice) : asNumber(product.price));
}

export function calculateOrderTotals(
    items: Array<{ unitPrice: number; quantity: number }>,
    deliveryOption: "delivery" | "pickup",
): { subtotal: number; deliveryFee: number; total: number } {
    const subtotal = items.reduce((sum, item) => sum + (item.unitPrice * item.quantity), 0);
    const deliveryFee = deliveryOption === "delivery" ? DEFAULT_DELIVERY_FEE : 0;
    return {
        subtotal,
        deliveryFee,
        total: subtotal + deliveryFee,
    };
}

/**
 * What each order line was really paid: its value (unitPrice x quantity)
 * minus a share of the order's coupon discount in proportion to that value.
 * Shares are whole MNT: each line gets the floor of its exact share, then
 * the leftover 1₮ units go to the lines with the largest fractions that still
 * have room. A share never exceeds its line, so no line goes below 0 and a
 * 0₮ line stays 0. The result sums to the lines' total minus the discount.
 */
export function chargedLineAmounts(lineValues: number[], discount: number): number[] {
    const gross = lineValues.reduce((sum, value) => sum + value, 0);
    const cut = Math.min(Math.max(0, Math.round(discount)), gross);
    if (cut === 0) return lineValues;
    const exact = lineValues.map((value) => (cut * value) / gross);
    const shares = exact.map(Math.floor);
    let left = cut - shares.reduce((sum, share) => sum + share, 0);
    const byFraction = lineValues
        .map((_, index) => index)
        .sort((a, b) => (exact[b] - shares[b]) - (exact[a] - shares[a]) || a - b);
    // cut <= gross, so there is always room for every leftover unit.
    while (left > 0) {
        for (const index of byFraction) {
            if (left === 0) break;
            if (shares[index] < lineValues[index]) {
                shares[index] += 1;
                left -= 1;
            }
        }
    }
    return lineValues.map((value, index) => value - shares[index]);
}

export function paymentExpiresAt(createdAtIso: string): string {
    const createdAt = new Date(createdAtIso).getTime();
    return new Date(createdAt + PAYMENT_EXPIRY_MINUTES * 60_000).toISOString();
}

export function isPaymentExpired(createdAtIso: string, now = Date.now()): boolean {
    return new Date(paymentExpiresAt(createdAtIso)).getTime() <= now;
}

export function normalizeListLimit(value: unknown, fallback = 100, max = 500): number {
    const parsed = asNumber(value, fallback);
    if (!Number.isFinite(parsed) || parsed < 1) return fallback;
    return Math.min(Math.trunc(parsed), max);
}

export function isEmulatorRuntime(): boolean {
    return process.env.FUNCTIONS_EMULATOR === "true"
        || Boolean(process.env.FIREBASE_STORAGE_EMULATOR_HOST)
        || Boolean(process.env.FIREBASE_AUTH_EMULATOR_HOST)
        || Boolean(process.env.FIRESTORE_EMULATOR_HOST);
}

export function storageObjectPathFromUrl(value: string, bucketName = ""): string | null {
    const raw = value.trim();
    if (!raw) return null;
    if (!raw.startsWith("http://") && !raw.startsWith("https://")) {
        return raw.replace(/^\/+/, "");
    }

    try {
        const url = new URL(raw);
        const decodedPath = decodeURIComponent(url.pathname);

        const firebaseStorageMatch = decodedPath.match(/\/o\/(.+)$/);
        if (firebaseStorageMatch) {
            return firebaseStorageMatch[1];
        }

        const pathSegments = decodedPath.split("/").filter(Boolean);
        if (url.hostname === "storage.googleapis.com") {
            if (pathSegments.length >= 2) {
                return pathSegments.slice(1).join("/");
            }
            return null;
        }

        if (bucketName && pathSegments[0] === bucketName && pathSegments.length >= 2) {
            return pathSegments.slice(1).join("/");
        }

        return null;
    } catch {
        return null;
    }
}
