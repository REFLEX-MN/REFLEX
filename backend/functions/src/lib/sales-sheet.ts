import type { ManualSale, SalesSheetSyncResult } from "@reflex/contracts";
import { GoogleAuth } from "google-auth-library";
import { db } from "../firebase";
import { COLLECTIONS } from "./firestore";
import { mapManualSale } from "./manual-sales";
import { asNumber, asString, isoTimestamp } from "./utils";

// Nightly export of every sale into a Google Sheet, for pivot tables in
// Google Sheets or Excel. Each run rewrites two tabs in full, so a missed
// night or a voided sale fixes itself on the next run:
//   Борлуулалт  one row per sold item: paid app orders + manual sales
//   Бараа       one row per product size with the stock left right now
// Only our own columns are touched, so extra columns or tabs the owner adds
// (notes, pivot tables) stay.

const SHEETS_API = "https://sheets.googleapis.com/v4/spreadsheets";
const SHEETS_SCOPE = "https://www.googleapis.com/auth/spreadsheets";
export const SALES_TAB = "Борлуулалт";
export const STOCK_TAB = "Бараа";

type Cell = string | number;
type Row = Cell[];

export const SALES_HEADER: Row = ["Огноо", "Суваг", "Дугаар", "Бараа", "Хэмжээ", "Өнгө", "Тоо", "Нэгж үнэ", "Дүн", "Төлбөр", "Бүртгэсэн"];
export const STOCK_HEADER: Row = ["Бараа", "Төлөв", "Үнэ", "Хямдралтай үнэ", "Хэмжээ", "Үлдэгдэл"];

const CHANNEL_LABELS: Record<ManualSale["channel"], string> = {
    store: "Дэлгүүр",
    instagram: "Instagram",
    facebook: "Facebook",
    shoppy: "Shoppy",
    other: "Бусад",
};

const PAYMENT_LABELS: Record<ManualSale["paymentMethod"], string> = {
    cash: "Бэлэн",
    card: "Карт",
    transfer: "Шилжүүлэг",
    qpay: "QPay",
};

const STATUS_LABELS: Record<string, string> = {
    active: "Идэвхтэй",
    draft: "Ноорог",
    archived: "Архив",
};

// "2026-11-25 14:20" in Ulaanbaatar time; Sheets reads it as a date.
const sheetDateFormat = new Intl.DateTimeFormat("sv-SE", {
    timeZone: "Asia/Ulaanbaatar",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
});

function sheetDate(iso: string) {
    return sheetDateFormat.format(new Date(iso));
}

// Values are written as USER_ENTERED so dates and numbers become real cells.
// A leading quote keeps text like "=..." from running as a formula.
function text(value: string) {
    return /^[=+\-@]/.test(value) ? `'${value}` : value;
}

type DocInput = { id: string; data: Record<string, unknown> };
type DatedRow = { at: string; row: Row };

// Paid, not cancelled app orders. A coupon discount becomes its own negative
// row with 0 pieces, so Дүн sums to what customers paid for goods and Тоо to
// the pieces sold. The delivery fee is left out: it pays for delivery, not
// for clothes.
function orderPaymentLabel(method: string) {
    return method === "qpay" || !method ? "QPay" : method;
}

function orderRows(order: DocInput): DatedRow[] {
    const data = order.data;
    if (asString(data.paymentStatus) !== "paid" || asString(data.status) === "cancelled") {
        return [];
    }
    const at = isoTimestamp(data.createdAt);
    const code = order.id.slice(0, 8).toUpperCase();
    const payment = text(orderPaymentLabel(asString(data.paymentMethod)));
    const items = Array.isArray(data.items) ? data.items as Array<Record<string, unknown>> : [];
    const rows: DatedRow[] = items.map((item) => {
        const quantity = asNumber(item.quantity, 1);
        const unitPrice = asNumber(item.unitPrice);
        return {
            at,
            row: [sheetDate(at), "Апп", code, text(asString(item.productName)), text(asString(item.size)), text(asString(item.color)), quantity, unitPrice, quantity * unitPrice, payment, "Апп"],
        };
    });
    const discount = asNumber(data.discount);
    if (discount > 0) {
        rows.push({ at, row: [sheetDate(at), "Апп", code, "Купон хөнгөлөлт", "", "", 0, -discount, -discount, payment, "Апп"] });
    }
    return rows;
}

function manualSaleRows(sale: ManualSale): DatedRow[] {
    if (sale.voidedAt) {
        return [];
    }
    const channel = sale.channel === "other" && sale.channelName ? sale.channelName : CHANNEL_LABELS[sale.channel];
    const code = sale.id.slice(0, 8).toUpperCase();
    return sale.items.map((item) => ({
        at: sale.createdAt,
        row: [
            sheetDate(sale.createdAt),
            text(channel),
            code,
            text(item.productName),
            text(item.size),
            text(item.color ?? ""),
            item.quantity,
            item.unitPrice,
            item.quantity * item.unitPrice,
            PAYMENT_LABELS[sale.paymentMethod],
            text(sale.soldByName ?? ""),
        ],
    }));
}

// Header plus one row per sold item, newest first.
export function buildSaleRows(input: { orders: DocInput[]; manualSales: ManualSale[] }): Row[] {
    const dated = [
        ...input.orders.flatMap(orderRows),
        ...input.manualSales.flatMap(manualSaleRows),
    ].sort((left, right) => right.at.localeCompare(left.at));
    return [SALES_HEADER, ...dated.map((entry) => entry.row)];
}

// Header plus one row per product size, in the product's own size order.
export function buildStockRows(products: DocInput[]): Row[] {
    const rows = products
        .map(({ data }) => {
            const stock = typeof data.stock === "object" && data.stock != null ? data.stock as Record<string, unknown> : {};
            const declared = Array.isArray(data.sizes) ? data.sizes.map((size) => asString(size)).filter(Boolean) : [];
            const sizes = [...new Set([...declared, ...Object.keys(stock)])];
            const name = asString(data.name);
            const salePrice = data.salePrice == null ? "" : asNumber(data.salePrice);
            const base: Row = [text(name), STATUS_LABELS[asString(data.status)] ?? asString(data.status), asNumber(data.price), salePrice];
            return { name, rows: sizes.map((size): Row => [...base, text(size), asNumber(stock[size])]) };
        })
        .sort((left, right) => left.name.localeCompare(right.name))
        .flatMap((product) => product.rows);
    return [STOCK_HEADER, ...rows];
}

// 1 -> "A", 11 -> "K" (our tabs stay under 26 columns).
function columnLetter(index: number) {
    return String.fromCharCode(64 + index);
}

async function sheetsRequest(token: string, path: string, init: { method: "GET" | "POST"; body?: unknown }) {
    const response = await fetch(`${SHEETS_API}/${path}`, {
        method: init.method,
        headers: {
            authorization: `Bearer ${token}`,
            ...(init.body === undefined ? {} : { "content-type": "application/json" }),
        },
        body: init.body === undefined ? undefined : JSON.stringify(init.body),
    });
    if (!response.ok) {
        const detail = (await response.text()).slice(0, 300);
        throw new Error(`sheets_api_${response.status}: ${detail}`);
    }
    return response.json() as Promise<Record<string, unknown>>;
}

// Reads all sales and stock, then rewrites both tabs. Missing tabs are added.
export async function syncSalesSheet(spreadsheetId: string): Promise<SalesSheetSyncResult> {
    const [productsSnapshot, ordersSnapshot, salesSnapshot] = await Promise.all([
        db.collection(COLLECTIONS.products).get(),
        db.collection(COLLECTIONS.orders).where("paymentStatus", "==", "paid").get(),
        db.collection(COLLECTIONS.manualSales).get(),
    ]);
    const saleRows = buildSaleRows({
        orders: ordersSnapshot.docs.map((doc) => ({ id: doc.id, data: doc.data() || {} })),
        manualSales: salesSnapshot.docs.map((doc) => mapManualSale(doc.id, doc.data() || {})),
    });
    const stockRows = buildStockRows(productsSnapshot.docs.map((doc) => ({ id: doc.id, data: doc.data() || {} })));

    const token = await new GoogleAuth({ scopes: [SHEETS_SCOPE] }).getAccessToken();
    if (!token) {
        throw new Error("sheets_auth_no_token");
    }
    const id = encodeURIComponent(spreadsheetId);
    const meta = await sheetsRequest(token, `${id}?fields=sheets.properties.title`, { method: "GET" });
    const existing = new Set(
        (Array.isArray(meta.sheets) ? meta.sheets as Array<{ properties?: { title?: string } }> : [])
            .map((sheet) => sheet.properties?.title),
    );
    const missing = [SALES_TAB, STOCK_TAB].filter((title) => !existing.has(title));
    if (missing.length > 0) {
        await sheetsRequest(token, `${id}:batchUpdate`, {
            method: "POST",
            body: { requests: missing.map((title) => ({ addSheet: { properties: { title } } })) },
        });
    }
    // Write first, then clear only the rows left over from a longer earlier
    // export. If the write fails, the last good export stays in place.
    await sheetsRequest(token, `${id}/values:batchUpdate`, {
        method: "POST",
        body: {
            valueInputOption: "USER_ENTERED",
            data: [
                { range: `'${SALES_TAB}'!A1`, values: saleRows },
                { range: `'${STOCK_TAB}'!A1`, values: stockRows },
            ],
        },
    });
    await sheetsRequest(token, `${id}/values:batchClear`, {
        method: "POST",
        body: {
            ranges: [
                `'${SALES_TAB}'!A${saleRows.length + 1}:${columnLetter(SALES_HEADER.length)}`,
                `'${STOCK_TAB}'!A${stockRows.length + 1}:${columnLetter(STOCK_HEADER.length)}`,
            ],
        },
    });
    return { spreadsheetId, saleRows: saleRows.length - 1, stockRows: stockRows.length - 1 };
}
