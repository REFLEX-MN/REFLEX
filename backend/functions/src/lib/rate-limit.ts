import { HttpError } from "./errors";

type WindowEntry = {
    count: number;
    expiresAtMs: number;
};

const windows = new Map<string, WindowEntry>();
const MAX_TRACKED_KEYS = 10_000;
let earliestExpiryMs = Infinity;

function pruneExpired(nowMs: number) {
    if (windows.size < MAX_TRACKED_KEYS || earliestExpiryMs > nowMs) return;
    earliestExpiryMs = Infinity;
    for (const [key, entry] of windows) {
        if (entry.expiresAtMs <= nowMs) {
            windows.delete(key);
        } else {
            earliestExpiryMs = Math.min(earliestExpiryMs, entry.expiresAtMs);
        }
    }
}

/**
 * Best-effort in-memory fixed-window rate limit, scoped per function instance.
 * Good enough to stop a single account hammering invoice creation; not a
 * substitute for global rate limiting.
 */
export function assertRateLimit(scope: string, key: string, options: {
    max: number;
    windowMs: number;
}) {
    const nowMs = Date.now();
    const mapKey = `${scope}:${key}`;
    const entry = windows.get(mapKey);

    if (!entry || entry.expiresAtMs <= nowMs) {
        pruneExpired(nowMs);
        if (windows.size < MAX_TRACKED_KEYS || windows.has(mapKey)) {
            const expiresAtMs = nowMs + options.windowMs;
            windows.set(mapKey, { count: 1, expiresAtMs });
            earliestExpiryMs = Math.min(earliestExpiryMs, expiresAtMs);
            return;
        }
    } else {
        entry.count += 1;
        if (entry.count <= options.max) return;
    }

    throw new HttpError(429, "rate_limited", "Хэт олон оролдлого хийлээ. Түр хүлээгээд дахин оролдоно уу.");
}

export function resetRateLimits() {
    windows.clear();
    earliestExpiryMs = Infinity;
}
