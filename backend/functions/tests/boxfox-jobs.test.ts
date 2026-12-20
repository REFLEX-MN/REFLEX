import { describe, expect, it } from "vitest";
import { canProcessBoxfoxDeliveryJob, shouldQueueBoxfoxDeliveryJob } from "../src/lib/order-workflows";

describe("Boxfox delivery job helpers", () => {
    it("queues only when the job is missing or not already being tracked", () => {
        expect(shouldQueueBoxfoxDeliveryJob(undefined)).toBe(true);
        expect(shouldQueueBoxfoxDeliveryJob({ status: "pending" })).toBe(true);
        expect(shouldQueueBoxfoxDeliveryJob({ status: "queued" })).toBe(false);
        expect(shouldQueueBoxfoxDeliveryJob({ status: "sent" })).toBe(false);
        expect(shouldQueueBoxfoxDeliveryJob({ status: "failed_retryable" })).toBe(false);
        expect(shouldQueueBoxfoxDeliveryJob({ status: "failed_terminal" })).toBe(false);
    });

    it("processes only due jobs without an active processing lease", () => {
        const now = Date.parse("2026-03-12T00:00:00.000Z");

        expect(canProcessBoxfoxDeliveryJob({ status: "queued" }, now)).toBe(true);
        expect(canProcessBoxfoxDeliveryJob({
            status: "failed_retryable",
            nextRetryAt: "2026-03-11T23:59:00.000Z",
        }, now)).toBe(true);
        expect(canProcessBoxfoxDeliveryJob({
            status: "failed_retryable",
            nextRetryAt: "2026-03-12T00:01:00.000Z",
        }, now)).toBe(false);
        expect(canProcessBoxfoxDeliveryJob({
            status: "queued",
            processingLeaseUntil: "2026-03-12T00:05:00.000Z",
        }, now)).toBe(false);
        expect(canProcessBoxfoxDeliveryJob({ status: "sent" }, now)).toBe(false);
    });
});
