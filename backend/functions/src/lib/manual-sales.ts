import { ManualSaleSchema } from "@reflex/contracts";
import type { ManualSale, Role } from "@reflex/contracts";
import { db } from "../firebase";
import { COLLECTIONS } from "./firestore";
import { asBoolean, asNumber, asString, isoTimestamp } from "./utils";

// Manual sales live in `manualSales/{saleId}`. One doc is one sale made
// outside the app (see ManualSaleMutationSchema). Docs are never deleted:
// a wrong entry is voided (voidedAt set), which puts its stock back and drops
// it from totals and the sales sheet.

export function manualSaleRef(saleId: string) {
    return db.collection(COLLECTIONS.manualSales).doc(saleId);
}

// Admins can always record sales. A worker needs the per-user switch an
// admin sets on users/{uid}.canRecordSales.
export function canRecordSales(role: Role, userData: Record<string, unknown> | undefined) {
    return role === "admin" || (role === "staff" && asBoolean(userData?.canRecordSales));
}

export function manualSaleTotal(items: ReadonlyArray<{ unitPrice: number; quantity: number }>) {
    return items.reduce((sum, item) => sum + item.unitPrice * item.quantity, 0);
}

export function mapManualSale(id: string, raw: Record<string, unknown>): ManualSale {
    const items = Array.isArray(raw.items) ? raw.items as Array<Record<string, unknown>> : [];
    return ManualSaleSchema.parse({
        id,
        items: items.map((item) => ({
            productId: asString(item.productId),
            productName: asString(item.productName),
            productImageUrl: item.productImageUrl ? asString(item.productImageUrl) : null,
            size: asString(item.size),
            color: item.color ? asString(item.color) : null,
            quantity: asNumber(item.quantity, 1),
            unitPrice: asNumber(item.unitPrice),
        })),
        channel: asString(raw.channel, "other"),
        channelName: raw.channelName ? asString(raw.channelName) : null,
        paymentMethod: asString(raw.paymentMethod, "cash"),
        note: raw.note ? asString(raw.note) : null,
        total: asNumber(raw.total),
        soldByUid: asString(raw.soldByUid),
        soldByName: raw.soldByName ? asString(raw.soldByName) : null,
        voidedAt: raw.voidedAt ? isoTimestamp(raw.voidedAt) : null,
        voidedByUid: raw.voidedByUid ? asString(raw.voidedByUid) : null,
        createdAt: isoTimestamp(raw.createdAt),
        updatedAt: isoTimestamp(raw.updatedAt),
    });
}
