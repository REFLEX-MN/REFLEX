import { describe, expect, it } from "vitest";
import {
    buildBoxfoxOrderMemo,
    buildStructuredBoxfoxOrderMemo,
    calcDeliveryRetryAt,
    extractOrderIdFromBoxfoxRow,
    getOrderStatusMessage,
    nextOrderStatusFromDelivery,
    nextDeliveryFailureState,
    normalizeBoxfoxDeliveryStatus,
    orderStatusFromDeliveryStatus,
} from "../src/lib/order-workflows";

describe("order workflow helpers", () => {
    it("builds stable order status messages", () => {
        expect(getOrderStatusMessage("confirmed", "ABC12345")).toEqual({
            title: "Захиалга баталгаажлаа",
            body: "Таны #ABC12345 захиалга баталгаажлаа. Захиалгын явцыг \"Захиалгууд\" хэсгээс харна уу.",
        });
        expect(getOrderStatusMessage("cancelled", "ABC12345")?.title).toBe("Захиалга цуцлагдлаа");
    });

    it("builds and extracts the Boxfox memo marker", () => {
        const memo = buildBoxfoxOrderMemo("order-123", "Call on arrival");
        expect(memo).toContain("Хэрэглэгчийн тэмдэглэл: Call on arrival");
        expect(memo).toContain("[REFLEX_ORDER_ID:order-123]");
        expect(extractOrderIdFromBoxfoxRow({ memo })).toBe("order-123");
        expect(extractOrderIdFromBoxfoxRow({ remote_id: "order-remote" })).toBe("order-remote");
    });

    it("adds readable product details to the Boxfox memo", () => {
        const memo = buildStructuredBoxfoxOrderMemo("order-123456789", "Call on arrival", {
            handoffCode: "BX-ORDER-1",
            itemCount: 3,
            items: [
                {
                    productName: "Black Hoodie",
                    size: "M",
                    quantity: 1,
                    lineCode: "hoodie-m",
                    productImageUrl: "https://cdn.example.invalid/hoodie.jpg",
                },
                {
                    productName: "Reflex Tee",
                    size: "L",
                    quantity: 2,
                    lineCode: "tee-l",
                },
            ],
        });

        expect(memo).toContain("REFLEX захиалга #ORDER-12");
        expect(memo).toContain("Хүлээлгэн өгөх код: BX-ORDER-1");
        expect(memo).toContain("Нийт бараа: 3");
        expect(memo).toContain("Бараа:");
        expect(memo).toContain("1. Black Hoodie | Хэмжээ: M | Тоо: 1 | Код: hoodie-m | Зураг: https://cdn.example.invalid/hoodie.jpg");
        expect(memo).toContain("2. Reflex Tee | Хэмжээ: L | Тоо: 2 | Код: tee-l");
    });

    it("normalizes external delivery statuses", () => {
        expect(normalizeBoxfoxDeliveryStatus("Delivered")).toBe("delivered");
        expect(normalizeBoxfoxDeliveryStatus("cancelled")).toBe("cancelled");
        expect(normalizeBoxfoxDeliveryStatus("queue")).toBe("queued");
        expect(normalizeBoxfoxDeliveryStatus("error")).toBe("failed_retryable");
        expect(normalizeBoxfoxDeliveryStatus("on route")).toBe("sent");
        expect(normalizeBoxfoxDeliveryStatus("")).toBe("queued");
        expect(normalizeBoxfoxDeliveryStatus("unexpected_status")).toBe("queued");
    });

    it("maps delivery progress to order progress", () => {
        expect(orderStatusFromDeliveryStatus("queued")).toBe("processing");
        expect(orderStatusFromDeliveryStatus("sent")).toBe("shipped");
        expect(orderStatusFromDeliveryStatus("delivered")).toBe("delivered");
        expect(orderStatusFromDeliveryStatus("failed_retryable")).toBeNull();
    });

    it("only advances order status forward from delivery updates", () => {
        expect(nextOrderStatusFromDelivery("confirmed", "queued")).toBe("processing");
        expect(nextOrderStatusFromDelivery("processing", "sent")).toBe("shipped");
        expect(nextOrderStatusFromDelivery("shipped", "delivered")).toBe("delivered");
        expect(nextOrderStatusFromDelivery("delivered", "sent")).toBeNull();
        expect(nextOrderStatusFromDelivery("cancelled", "delivered")).toBeNull();
    });

    it("calculates retry backoff and terminal state", () => {
        expect(calcDeliveryRetryAt(1, Date.parse("2025-01-01T00:00:00.000Z"))).toBe("2025-01-01T00:01:00.000Z");
        expect(calcDeliveryRetryAt(3, Date.parse("2025-01-01T00:00:00.000Z"))).toBe("2025-01-01T00:04:00.000Z");
        expect(nextDeliveryFailureState(1)).toBe("failed_retryable");
        expect(nextDeliveryFailureState(5)).toBe("failed_terminal");
    });
});
