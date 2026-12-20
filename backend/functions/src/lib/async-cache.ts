import * as logger from "firebase-functions/logger";

export type AsyncCacheEntry<T> = {
    expiresAt: number;
    staleUntil: number;
    promise: Promise<T>;
    value?: T;
    refreshPromise?: Promise<T>;
    refreshExpiresAt?: number;
};

const MAX_CACHE_ENTRIES = 1000;

export function cachedAsync<T>(
    cache: Map<string, AsyncCacheEntry<T>>,
    cacheKey: string,
    producer: () => Promise<T>,
    refreshLogName: string,
    // waitForRefresh: when the value is stale, wait for the reload instead of
    // answering with the stale value (falls back to it if the reload fails).
    options: { ttlMs?: number; staleMs?: number; waitForRefresh?: boolean } = {},
): Promise<T> {
    const now = Date.now();
    const ttlMs = options.ttlMs ?? 60_000;
    const staleMs = options.staleMs ?? 10 * 60_000;
    const cached = cache.get(cacheKey);
    if (cached && cached.expiresAt > now) {
        return cached.promise;
    }

    if (cached?.value !== undefined && cached.staleUntil > now) {
        if (!cached.refreshPromise) {
            cached.refreshExpiresAt = now + ttlMs + staleMs;
            cached.refreshPromise = producer()
                .then((value) => {
                    const refreshedAt = Date.now();
                    if (cache.get(cacheKey) === cached) {
                        cache.set(cacheKey, {
                            expiresAt: refreshedAt + ttlMs,
                            staleUntil: refreshedAt + ttlMs + staleMs,
                            promise: Promise.resolve(value),
                            value,
                        });
                    }
                    return value;
                })
                .catch((error) => {
                    cached.refreshPromise = undefined;
                    logger.warn(refreshLogName, {
                        error: error instanceof Error ? error.message : String(error),
                    });
                    throw error;
                });
            cached.refreshPromise.catch(() => undefined);
        }
        const staleValue = cached.value;
        if (options.waitForRefresh) {
            return cached.refreshPromise.catch(() => staleValue);
        }
        return Promise.resolve(staleValue);
    }

    if (cached?.refreshPromise && (cached.refreshExpiresAt ?? 0) > now) {
        return cached.refreshPromise;
    }

    const promise = producer();
    const entry: AsyncCacheEntry<T> = {
        // Bound the join window while the producer is still pending so a call
        // that never settles can't wedge this key forever; completion below
        // restarts the TTL from the moment the value actually arrived.
        expiresAt: now + ttlMs,
        staleUntil: now + ttlMs + staleMs,
        promise,
    };
    cache.delete(cacheKey);
    while (cache.size >= MAX_CACHE_ENTRIES) {
        const oldestKey = cache.keys().next().value;
        if (oldestKey === undefined) break;
        cache.delete(oldestKey);
    }
    cache.set(cacheKey, entry);
    promise
        .then((value) => {
            const completedAt = Date.now();
            entry.value = value;
            entry.expiresAt = completedAt + ttlMs;
            entry.staleUntil = completedAt + ttlMs + staleMs;
        })
        .catch(() => {
            if (cache.get(cacheKey) === entry) {
                cache.delete(cacheKey);
            }
        });
    return promise;
}
