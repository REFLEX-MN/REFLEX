import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { cachedAsync, type AsyncCacheEntry } from "../src/lib/async-cache";

vi.mock("firebase-functions/logger", () => ({ warn: vi.fn() }));

function deferred() {
    let resolve!: (value: string) => void;
    let reject!: (error: Error) => void;
    const promise = new Promise<string>((resolvePromise, rejectPromise) => {
        resolve = resolvePromise;
        reject = rejectPromise;
    });
    return { promise, resolve, reject };
}

describe("async catalog cache", () => {
    let cache: Map<string, AsyncCacheEntry<string>>;
    const options = { ttlMs: 100, staleMs: 1000 };

    beforeEach(() => {
        cache = new Map();
        vi.useFakeTimers();
        vi.setSystemTime(0);
    });

    afterEach(() => vi.useRealTimers());

    it("shares a slow cold request and starts its TTL when it completes", async () => {
        const pending = deferred();
        const producer = vi.fn(() => pending.promise);
        const first = cachedAsync(cache, "home", producer, "refresh.failed", options);

        vi.setSystemTime(50);
        const concurrent = cachedAsync(cache, "home", producer, "refresh.failed", options);
        expect(concurrent).toBe(first);
        expect(producer).toHaveBeenCalledTimes(1);

        pending.resolve("home");
        await first;
        vi.setSystemTime(140);
        await expect(cachedAsync(cache, "home", producer, "refresh.failed", options)).resolves.toBe("home");
        expect(producer).toHaveBeenCalledTimes(1);
    });

    it("abandons a producer that outlives the TTL and starts a fresh one", async () => {
        const hung = deferred();
        const producer = vi.fn<() => Promise<string>>()
            .mockReturnValueOnce(hung.promise)
            .mockResolvedValueOnce("recovered");
        void cachedAsync(cache, "home", producer, "refresh.failed", options);

        vi.setSystemTime(101);
        await expect(cachedAsync(cache, "home", producer, "refresh.failed", options)).resolves.toBe("recovered");
        expect(producer).toHaveBeenCalledTimes(2);
    });

    it("serves stale data once per refresh and joins it after hard expiry", async () => {
        const pending = deferred();
        const producer = vi.fn<() => Promise<string>>()
            .mockResolvedValueOnce("cached")
            .mockReturnValue(pending.promise);
        await cachedAsync(cache, "home", producer, "refresh.failed", options);

        vi.setSystemTime(101);
        const responses = await Promise.all(Array.from({ length: 20 }, () =>
            cachedAsync(cache, "home", producer, "refresh.failed", options)));
        expect(responses).toEqual(Array(20).fill("cached"));
        expect(producer).toHaveBeenCalledTimes(2);

        vi.setSystemTime(1101);
        const expired = cachedAsync(cache, "home", producer, "refresh.failed", options);
        expect(expired).toBe(cache.get("home")?.refreshPromise);
        expect(producer).toHaveBeenCalledTimes(2);
        pending.resolve("refreshed");
        await expect(expired).resolves.toBe("refreshed");
    });

    it("does not overwrite a post-invalidation result with an old refresh", async () => {
        const pending = deferred();
        const producer = vi.fn<() => Promise<string>>()
            .mockResolvedValueOnce("cached")
            .mockReturnValueOnce(pending.promise)
            .mockResolvedValueOnce("admin edit");
        await cachedAsync(cache, "home", producer, "refresh.failed", options);
        vi.setSystemTime(101);
        await cachedAsync(cache, "home", producer, "refresh.failed", options);
        const oldRefresh = cache.get("home")?.refreshPromise;

        cache.clear();
        await cachedAsync(cache, "home", producer, "refresh.failed", options);
        pending.resolve("old result");
        await oldRefresh;

        await expect(cachedAsync(cache, "home", producer, "refresh.failed", options)).resolves.toBe("admin edit");
        expect(producer).toHaveBeenCalledTimes(3);
    });

    it("retries a failed cold request", async () => {
        const producer = vi.fn<() => Promise<string>>()
            .mockRejectedValueOnce(new Error("unavailable"))
            .mockResolvedValueOnce("recovered");
        await expect(cachedAsync(cache, "home", producer, "refresh.failed", options)).rejects.toThrow("unavailable");
        await expect(cachedAsync(cache, "home", producer, "refresh.failed", options)).resolves.toBe("recovered");
        expect(producer).toHaveBeenCalledTimes(2);
    });

    it("keeps stale data after a refresh failure and allows retry", async () => {
        const pending = deferred();
        const producer = vi.fn<() => Promise<string>>()
            .mockResolvedValueOnce("cached")
            .mockReturnValueOnce(pending.promise)
            .mockResolvedValueOnce("recovered");
        await cachedAsync(cache, "home", producer, "refresh.failed", options);
        vi.setSystemTime(101);
        await cachedAsync(cache, "home", producer, "refresh.failed", options);
        const refresh = cache.get("home")?.refreshPromise;

        pending.reject(new Error("unavailable"));
        await expect(refresh).rejects.toThrow("unavailable");
        await expect(cachedAsync(cache, "home", producer, "refresh.failed", options)).resolves.toBe("cached");
        await expect(cachedAsync(cache, "home", producer, "refresh.failed", options)).resolves.toBe("recovered");
        expect(producer).toHaveBeenCalledTimes(3);
    });

    it("bounds retained keys and does not resurrect an evicted refresh", async () => {
        const pending = deferred();
        await cachedAsync(cache, "oldest", async () => "old", "refresh.failed", options);
        vi.setSystemTime(101);
        await cachedAsync(cache, "oldest", () => pending.promise, "refresh.failed", options);
        const refresh = cache.get("oldest")?.refreshPromise;

        for (let index = 0; index < 1000; index += 1) {
            await cachedAsync(cache, `category:${index}`, async () => "value", "refresh.failed", options);
        }

        expect(cache.size).toBe(1000);
        expect(cache.has("oldest")).toBe(false);
        pending.resolve("late refresh");
        await refresh;
        expect(cache.size).toBe(1000);
        expect(cache.has("oldest")).toBe(false);
    });

    it("abandons a hung refresh after its join window without accepting its late result", async () => {
        const pending = deferred();
        const producer = vi.fn<() => Promise<string>>()
            .mockResolvedValueOnce("cached")
            .mockReturnValueOnce(pending.promise)
            .mockResolvedValueOnce("recovered");
        await cachedAsync(cache, "home", producer, "refresh.failed", options);
        vi.setSystemTime(101);
        await cachedAsync(cache, "home", producer, "refresh.failed", options);
        const refresh = cache.get("home")?.refreshPromise;

        vi.setSystemTime(1202);
        const recovered = cachedAsync(cache, "home", producer, "refresh.failed", options);
        expect(producer).toHaveBeenCalledTimes(3);
        await expect(recovered).resolves.toBe("recovered");
        pending.resolve("late refresh");
        await refresh;
        await expect(cachedAsync(cache, "home", producer, "refresh.failed", options)).resolves.toBe("recovered");
    });
});
