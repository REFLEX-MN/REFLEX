import { MAX_BOXFOX_DELIVERY_ATTEMPTS } from "../config";

type OrderStatus = "pending" | "confirmed" | "processing" | "shipped" | "delivered" | "cancelled";
type DeliveryStatus = "pending" | "queued" | "sent" | "delivered" | "failed_retryable" | "failed_terminal" | "cancelled";
type HandoffStatus = "ready_for_handoff" | "handed_to_boxfox" | "in_transit" | "delivered" | "issue";
type BoxfoxMemoItem = {
    productName: string;
    size: string;
    quantity: number;
    lineCode?: string;
    productImageUrl?: string | null;
};

const ORDER_MEMO_MARKER = "REFLEX_ORDER_ID";
const ORDER_PROGRESS_RANK: Record<OrderStatus, number> = {
    pending: 0,
    confirmed: 1,
    processing: 2,
    shipped: 3,
    delivered: 4,
    cancelled: -1,
};
const NON_QUEUEABLE_DELIVERY_STATUSES = new Set<DeliveryStatus>([
    "queued",
    "sent",
    "delivered",
    "failed_retryable",
    "failed_terminal",
    "cancelled",
]);

function readString(value: unknown) {
    return typeof value === "string" ? value.trim() : "";
}

function memoText(value: string) {
    return value.replace(/\s+/g, " ").trim();
}

function boxfoxMemoItemLine(item: BoxfoxMemoItem, index: number) {
    const name = memoText(item.productName);
    const size = memoText(item.size);
    const code = item.lineCode ? memoText(item.lineCode) : "";
    const imageUrl = item.productImageUrl ? memoText(item.productImageUrl) : "";
    const quantity = Number.isFinite(item.quantity) ? Math.max(1, Math.floor(item.quantity)) : 1;
    return [
        `${index + 1}. ${name || "Бүтээгдэхүүн"}`,
        size ? `Хэмжээ: ${size}` : "",
        `Тоо: ${quantity}`,
        code ? `Код: ${code}` : "",
        imageUrl ? `Зураг: ${imageUrl}` : "",
    ].filter(Boolean).join(" | ");
}

export function getOrderStatusMessage(status: OrderStatus, shortOrderId: string) {
    const messages: Record<OrderStatus, { title: string; body: string }> = {
        pending: {
            title: "Захиалга хүлээн авлаа",
            body: `Таны #${shortOrderId} захиалгыг хүлээн авлаа. Захиалгын явцыг \"Захиалгууд\" хэсгээс харна уу.`,
        },
        confirmed: {
            title: "Захиалга баталгаажлаа",
            body: `Таны #${shortOrderId} захиалга баталгаажлаа. Захиалгын явцыг \"Захиалгууд\" хэсгээс харна уу.`,
        },
        processing: {
            title: "Захиалга бэлтгэгдэж байна",
            body: `Таны #${shortOrderId} захиалгыг бэлтгэж байна. Захиалгын явцыг \"Захиалгууд\" хэсгээс харна уу.`,
        },
        shipped: {
            title: "Захиалга хүргэлтэнд гарлаа",
            body: `Таны #${shortOrderId} захиалга хүргэлтэнд гарлаа. Захиалгын явцыг \"Захиалгууд\" хэсгээс харна уу.`,
        },
        delivered: {
            title: "Захиалга хүргэгдлээ",
            body: `Таны #${shortOrderId} захиалга амжилттай хүргэгдлээ!`,
        },
        cancelled: {
            title: "Захиалга цуцлагдлаа",
            body: `Таны #${shortOrderId} захиалга цуцлагдлаа.`,
        },
    };

    return messages[status];
}

export function buildBoxfoxOrderMemo(orderId: string, notes?: string | null) {
    const marker = `[${ORDER_MEMO_MARKER}:${orderId}]`;
    const cleanNotes = notes ? memoText(notes) : "";
    return cleanNotes ? `Хэрэглэгчийн тэмдэглэл: ${cleanNotes}\n${marker}` : marker;
}

export function buildBoxfoxProductCode(productId: string, size: string) {
    return `${productId.trim()}-${size.trim().toUpperCase()}`;
}

export function buildBoxfoxHandoffCode(orderId: string) {
    return `BX-${orderId.slice(0, 8).toUpperCase()}`;
}

export function buildStructuredBoxfoxOrderMemo(
    orderId: string,
    notes: string | null | undefined,
    options: { itemCount?: number; handoffCode?: string; items?: BoxfoxMemoItem[] } = {},
) {
    const base = buildBoxfoxOrderMemo(orderId, notes);
    const shortOrderId = orderId.slice(0, 8).toUpperCase();
    const lines = [
        `REFLEX захиалга #${shortOrderId}`,
    ];
    if (options.handoffCode?.trim()) {
        lines.push(`Хүлээлгэн өгөх код: ${options.handoffCode.trim()}`);
    }
    if (typeof options.itemCount === "number" && Number.isFinite(options.itemCount)) {
        lines.push(`Нийт бараа: ${Math.max(0, Math.floor(options.itemCount))}`);
    }
    if (options.items?.length) {
        lines.push("Бараа:");
        lines.push(...options.items.map(boxfoxMemoItemLine));
    }
    return `${base}\n${lines.join("\n")}`;
}

export function handoffStatusFromDeliveryStatus(
    deliveryStatus: DeliveryStatus,
    source: "boxfox_dispatched" | "boxfox_webhook" | "boxfox_reconciled" | "manual" = "manual",
): HandoffStatus {
    if (deliveryStatus === "delivered") return "delivered";
    if (deliveryStatus === "sent" && source === "boxfox_dispatched") return "handed_to_boxfox";
    if (deliveryStatus === "sent") return "in_transit";
    if (deliveryStatus === "failed_retryable" || deliveryStatus === "failed_terminal" || deliveryStatus === "cancelled") {
        return "issue";
    }
    return "ready_for_handoff";
}

function extractOrderIdMarker(value: string) {
    const match = value.match(/\[REFLEX_ORDER_ID:([A-Za-z0-9_-]+)\]/);
    return match?.[1] || null;
}

export function extractOrderIdFromBoxfoxRow(row: Record<string, unknown>) {
    const directRemoteId = typeof row.remoteId === "string"
        ? row.remoteId
        : typeof row.remote_id === "string"
            ? row.remote_id
            : "";
    if (directRemoteId.trim()) {
        return directRemoteId.trim();
    }

    if (typeof row.comment === "string") {
        const marker = row.comment.match(/^\[REFLEX_ORDER_ID:([A-Za-z0-9_-]+)\]/);
        if (marker) return marker[1];
    }
    for (const key of ["memo", "memo1", "memoJolooch"]) {
        const raw = row[key];
        if (typeof raw !== "string") continue;
        const extracted = extractOrderIdMarker(raw);
        if (extracted) return extracted;
    }

    return null;
}

export function normalizeBoxfoxDeliveryStatus(value: unknown): DeliveryStatus {
    const status = typeof value === "string" ? value.trim().toLowerCase() : "";
    if (status === "created") return "pending";
    if (status === "out_for_delivery" || status === "postponed") return "sent";
    if (status === "returned" || status === "pickup_return") return "failed_terminal";
    if (["delivered", "delivered successfully", "delivered to customer", "delivery completed"].includes(status)) return "delivered";
    if (status.includes("cancel")) return "cancelled";
    if (status.includes("queue") || status.includes("pending")) return "queued";
    if (status.includes("error") || status.includes("fail")) return "failed_retryable";
    if (
        status.includes("sent")
        || status.includes("ship")
        || status.includes("route")
        || status.includes("transit")
    ) {
        return "sent";
    }
    return "queued";
}

export function orderStatusFromDeliveryStatus(status: DeliveryStatus): OrderStatus | null {
    switch (status) {
    case "queued":
        return "processing";
    case "sent":
        return "shipped";
    case "delivered":
        return "delivered";
    default:
        return null;
    }
}

export function nextOrderStatusFromDelivery(currentStatus: OrderStatus, deliveryStatus: DeliveryStatus): OrderStatus | null {
    if (currentStatus === "cancelled") {
        return null;
    }

    const targetStatus = orderStatusFromDeliveryStatus(deliveryStatus);
    if (!targetStatus) {
        return null;
    }

    return ORDER_PROGRESS_RANK[targetStatus] > ORDER_PROGRESS_RANK[currentStatus]
        ? targetStatus
        : null;
}

export function calcDeliveryRetryAt(attempts: number, now = Date.now()) {
    const boundedAttempts = Math.max(1, attempts);
    const delayMinutes = Math.min(60, Math.max(1, 2 ** (boundedAttempts - 1)));
    return new Date(now + delayMinutes * 60_000).toISOString();
}

export function nextDeliveryFailureState(attempts: number) {
    if (attempts >= MAX_BOXFOX_DELIVERY_ATTEMPTS) {
        return "failed_terminal" as const;
    }
    return "failed_retryable" as const;
}

export function shouldQueueBoxfoxDeliveryJob(raw: Record<string, unknown> | null | undefined) {
    const status = readString(raw?.status).toLowerCase() as DeliveryStatus;
    if (status === "pending" && readString(raw?.externalId)) return false;
    return !NON_QUEUEABLE_DELIVERY_STATUSES.has(status);
}

export function canProcessBoxfoxDeliveryJob(raw: Record<string, unknown> | null | undefined, now = Date.now()) {
    const status = readString(raw?.status).toLowerCase();
    if (status !== "queued" && status !== "failed_retryable") {
        return false;
    }

    const processingLeaseUntil = readString(raw?.processingLeaseUntil);
    if (processingLeaseUntil) {
        const leaseUntilMs = Date.parse(processingLeaseUntil);
        if (Number.isFinite(leaseUntilMs) && leaseUntilMs > now) {
            return false;
        }
    }

    const nextRetryAt = readString(raw?.nextRetryAt);
    if (!nextRetryAt) {
        return true;
    }

    const retryAtMs = Date.parse(nextRetryAt);
    return !Number.isFinite(retryAtMs) || retryAtMs <= now;
}
