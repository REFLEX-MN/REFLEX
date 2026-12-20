import { beforeEach, describe, expect, it, vi } from "vitest";
import type { ManualSale } from "@reflex/contracts";
// vi.mock calls below are hoisted above this import.
import { buildSaleRows, buildStockRows, SALES_HEADER, STOCK_HEADER, syncSalesSheet } from "../src/lib/sales-sheet";

// Nightly Google Sheet export: row building and the Sheets API calls.

const collections = new Map<string, Array<{ id: string; data: Record<string, unknown> }>>();

vi.mock("../src/firebase", () => ({
    db: {
        collection: (name: string) => {
            const query = {
                where: (field: string, _op: string, value: unknown) => ({
                    get: async () => ({
                        docs: (collections.get(name) ?? [])
                            .filter((doc) => doc.data[field] === value)
                            .map((doc) => ({ id: doc.id, data: () => doc.data })),
                    }),
                }),
                get: async () => ({
                    docs: (collections.get(name) ?? []).map((doc) => ({ id: doc.id, data: () => doc.data })),
                }),
            };
            return query;
        },
    },
}));

vi.mock("google-auth-library", () => ({
    GoogleAuth: class {
        async getAccessToken() {
            return "sheet-token";
        }
    },
}));


function manualSale(overrides: Partial<ManualSale> = {}): ManualSale {
    return {
        id: "abcdef1234",
        items: [{ productId: "p1", productName: "Хар даашинз", size: "L", color: "Хар", quantity: 2, unitPrice: 80000 }],
        channel: "store",
        channelName: null,
        paymentMethod: "cash",
        note: null,
        total: 160000,
        soldByUid: "staff_user",
        soldByName: "Номин",
        voidedAt: null,
        voidedByUid: null,
        createdAt: "2026-11-25T06:20:00.000Z",
        updatedAt: "2026-11-25T06:20:00.000Z",
        ...overrides,
    };
}

describe("buildSaleRows", () => {
    it("lists paid app orders and live manual sales, newest first, in Ulaanbaatar time", () => {
        const rows = buildSaleRows({
            orders: [
                {
                    id: "order0001xyz",
                    data: {
                        paymentStatus: "paid",
                        status: "delivered",
                        paymentMethod: "qpay",
                        createdAt: "2026-11-24T16:30:00.000Z",
                        discount: 5000,
                        items: [{ productName: "Пальто", size: "M", color: "Бор", quantity: 1, unitPrice: 320000 }],
                    },
                },
                { id: "cancelled1", data: { paymentStatus: "paid", status: "cancelled", createdAt: "2026-11-25T00:00:00.000Z", items: [{ productName: "X", size: "S", quantity: 1, unitPrice: 1 }] } },
            ],
            manualSales: [
                manualSale(),
                manualSale({ id: "voided0001", voidedAt: "2026-11-25T07:00:00.000Z" }),
                manualSale({ id: "other00001", channel: "other", channelName: "=Zary", createdAt: "2026-11-20T02:00:00.000Z" }),
            ],
        });

        expect(rows).toEqual([
            SALES_HEADER,
            ["2026-11-25 14:20", "Дэлгүүр", "ABCDEF12", "Хар даашинз", "L", "Хар", 2, 80000, 160000, "Бэлэн", "Номин"],
            ["2026-11-25 00:30", "Апп", "ORDER000", "Пальто", "M", "Бор", 1, 320000, 320000, "QPay", "Апп"],
            ["2026-11-25 00:30", "Апп", "ORDER000", "Купон хөнгөлөлт", "", "", 0, -5000, -5000, "QPay", "Апп"],
            ["2026-11-20 10:00", "'=Zary", "OTHER000", "Хар даашинз", "L", "Хар", 2, 80000, 160000, "Бэлэн", "Номин"],
        ]);
    });
});

describe("buildStockRows", () => {
    it("writes one row per size, declared sizes first, products by name", () => {
        const rows = buildStockRows([
            { id: "p2", data: { name: "Цамц", status: "draft", price: 59000, salePrice: null, sizes: ["S"], stock: { S: 0 } } },
            { id: "p1", data: { name: "Ваар", status: "active", price: 89000, salePrice: 69000, sizes: ["M", "S"], stock: { S: 3, M: 1, XL: 2 } } },
        ]);
        expect(rows).toEqual([
            STOCK_HEADER,
            ["Ваар", "Идэвхтэй", 89000, 69000, "M", 1],
            ["Ваар", "Идэвхтэй", 89000, 69000, "S", 3],
            ["Ваар", "Идэвхтэй", 89000, 69000, "XL", 2],
            ["Цамц", "Ноорог", 59000, "", "S", 0],
        ]);
    });
});

describe("syncSalesSheet", () => {
    const calls: Array<{ url: string; method: string; body: unknown; auth: string | null }> = [];
    let failWrite = false;

    beforeEach(() => {
        calls.length = 0;
        failWrite = false;
        collections.clear();
        collections.set("products", [{ id: "p1", data: { name: "Ваар", status: "active", price: 1000, sizes: ["M"], stock: { M: 2 } } }]);
        collections.set("orders", [
            { id: "paid", data: { paymentStatus: "paid", status: "confirmed", createdAt: "2026-11-25T00:00:00.000Z", items: [{ productName: "Ваар", size: "M", quantity: 1, unitPrice: 1000 }] } },
            { id: "unpaid", data: { paymentStatus: "pending", status: "pending", createdAt: "2026-11-25T00:00:00.000Z", items: [{ productName: "Ваар", size: "M", quantity: 1, unitPrice: 1000 }] } },
        ]);
        collections.set("manualSales", [{ id: "sale1", data: { ...manualSale(), id: undefined } }]);
        vi.stubGlobal("fetch", vi.fn(async (url: string, init: RequestInit) => {
            calls.push({
                url,
                method: init.method ?? "GET",
                body: init.body ? JSON.parse(String(init.body)) : undefined,
                auth: new Headers(init.headers).get("authorization"),
            });
            if (failWrite && url.endsWith("values:batchUpdate")) {
                return new Response("quota", { status: 429 });
            }
            const body = url.includes("?fields=") ? { sheets: [{ properties: { title: "Борлуулалт" } }] } : {};
            return new Response(JSON.stringify(body), { status: 200 });
        }));
    });

    it("adds the missing tab, writes both, then clears only leftover rows", async () => {
        const result = await syncSalesSheet("sheet123");

        expect(result).toEqual({ spreadsheetId: "sheet123", saleRows: 2, stockRows: 1 });
        expect(calls.map((call) => `${call.method} ${call.url.replace("https://sheets.googleapis.com/v4/spreadsheets/", "")}`)).toEqual([
            "GET sheet123?fields=sheets.properties.title",
            "POST sheet123:batchUpdate",
            "POST sheet123/values:batchUpdate",
            "POST sheet123/values:batchClear",
        ]);
        expect(calls.every((call) => call.auth === "Bearer sheet-token")).toBe(true);
        expect(calls[1].body).toEqual({ requests: [{ addSheet: { properties: { title: "Бараа" } } }] });
        expect(calls[3].body).toEqual({ ranges: ["'Борлуулалт'!A4:K", "'Бараа'!A3:F"] });
        expect(calls[2].body).toMatchObject({
            valueInputOption: "USER_ENTERED",
            data: [
                { range: "'Борлуулалт'!A1", values: expect.arrayContaining([SALES_HEADER]) },
                { range: "'Бараа'!A1", values: [STOCK_HEADER, ["Ваар", "Идэвхтэй", 1000, "", "M", 2]] },
            ],
        });
    });

    it("fails loudly when Google refuses the write and keeps the old rows", async () => {
        failWrite = true;
        await expect(syncSalesSheet("sheet123")).rejects.toThrow("sheets_api_429: quota");
        expect(calls.some((call) => call.url.endsWith("values:batchClear"))).toBe(false);
    });
});
