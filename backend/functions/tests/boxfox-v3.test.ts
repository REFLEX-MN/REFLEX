import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { normalizeBoxfoxDeliveryStatus, shouldQueueBoxfoxDeliveryJob } from "../src/lib/order-workflows";

const base = "https://boxfox.example.invalid/api/v1";
const addresses = [
    { id: "bayanzurkh-1", district: "БЗД", khoroo: "1" },
    { id: "bayangol-1", district: "БГД", khoroo: "1" },
    { id: "darhan", district: "ОН", khoroo: "Дархан" },
    { id: "unknown", district: "СХД", khoroo: "unknown" },
];
const input = {
    phone: "99000000", horooId: 42, address: "Test address", remoteId: "ref-1",
    memo: "Notes\n[REFLEX_ORDER_ID:ref-1]\nProducts", products: [{ code: "tee-m", qty: 2 }],
};
const fetchMock = vi.fn<typeof fetch>();
let provider: typeof import("../src/lib/providers/boxfox");

beforeEach(async () => {
    vi.resetModules();
    vi.stubEnv("BOXFOX_API_VERSION", "3");
    vi.stubEnv("BOXFOX_STORE_ID", "store-a");
    vi.stubEnv("BOXFOX_BASE_URL", base);
    vi.stubEnv("BOXFOX_USERNAME", "test-store");
    vi.stubEnv("BOXFOX_PASSWORD", "test-password");
    vi.stubGlobal("fetch", fetchMock.mockReset());
    provider = await import("../src/lib/providers/boxfox");
});

afterEach(() => {
    vi.unstubAllEnvs();
    vi.unstubAllGlobals();
});

function login(storeId = "store-a", token = "test-token") {
    fetchMock.mockResolvedValueOnce(Response.json({ accessToken: token }, { status: 201 }))
        .mockResolvedValueOnce(Response.json({ role: "STORE", storeId }));
}

function listForCancellation() {
    fetchMock.mockResolvedValueOnce(Response.json([
        { id: "abc", storeId: "store-a", comment: "[REFLEX_ORDER_ID:ref-1]", status: "CREATED" },
    ])).mockResolvedValueOnce(Response.json([]));
}

describe("Boxfox 3.0", () => {
    it("shares a verified login and preserves the existing address IDs regardless of provider sort order", async () => {
        login();
        fetchMock.mockImplementation(async url => Response.json(String(url).includes("/orders") ? [] : addresses));
        const [geo] = await Promise.all([provider.fetchBoxfoxGeoMetadata(), provider.listBoxfoxOrders()]);
        expect(fetchMock).toHaveBeenCalledTimes(5);
        expect(fetchMock).toHaveBeenNthCalledWith(1, base + "/auth/login", expect.objectContaining({
            method: "POST", redirect: "error",
            body: JSON.stringify({ identifier: "test-store", password: "test-password" }),
        }));
        expect(fetchMock).toHaveBeenNthCalledWith(2, base + "/auth/me", expect.objectContaining({
            headers: expect.objectContaining({ Authorization: "Bearer test-token" }),
        }));
        expect(geo.horooList.map(h => [h.id, h.duuregId])).toEqual([[8, 3], [42, 4], [1811, 345]]);
    });

    it("routes both regional destinations by provider ID while preserving numbered khoroos", async () => {
        login();
        const rows = [
            { id: "altai", district: "СХД", khoroo: "говь-алтай" },
            { id: "city", district: "СХД", khoroo: "1" },
            { id: "zamiin", district: "ОН", khoroo: "Замын-Үүд" },
        ];
        fetchMock.mockResolvedValueOnce(Response.json(rows));
        const geo = await provider.fetchBoxfoxGeoMetadata();
        expect(geo.horooList.map(h => [h.id, h.duuregId, h.name])).toEqual([
            [93, 6, "1-р хороо"], [10013, 345, "Замын-Үүд"], [10014, 345, "Говь-Алтай"],
        ]);
        for (const [horooId, areaId] of [[10013, "zamiin"], [10014, "altai"]] as const) {
            fetchMock.mockResolvedValueOnce(Response.json([...rows].reverse()))
                .mockResolvedValueOnce(Response.json({ id: "test-order" }));
            await provider.createBoxfoxOrder({ ...input, horooId });
            expect(JSON.parse(String(fetchMock.mock.calls.at(-1)?.[1]?.body)).areaId).toBe(areaId);
        }
    });

    it("refuses ambiguous Говь-Алтай labels across districts before submitting", async () => {
        login();
        const rows = [
            ...addresses,
            { id: "a", district: "СХД", khoroo: "говь-алтай" },
            { id: "b", district: "ОН", khoroo: "Говь-Алтай" },
        ];
        fetchMock.mockResolvedValueOnce(Response.json(rows));
        const mark = vi.fn();
        await expect(provider.createBoxfoxOrder({ ...input, horooId: 10014 }, mark))
            .rejects.toMatchObject({ code: "boxfox_area_missing" });
        expect(mark).not.toHaveBeenCalled();
    });

    it("quarantines all copies of a duplicated area and keeps other destinations usable", async () => {
        login();
        const rows = [...addresses, { ...addresses[0], id: "b" }, { ...addresses[0], id: "c" }];
        fetchMock.mockResolvedValueOnce(Response.json(rows))
            .mockResolvedValueOnce(Response.json(rows))
            .mockResolvedValueOnce(Response.json(rows))
            .mockResolvedValueOnce(Response.json({ id: "other" }));
        const geo = await provider.fetchBoxfoxGeoMetadata();
        expect(geo.horooList.map(h => h.id)).toEqual([8, 1811]);
        const beforeSubmit = vi.fn();
        await expect(provider.createBoxfoxOrder(input, beforeSubmit)).rejects.toMatchObject({ code: "boxfox_area_missing" });
        expect(beforeSubmit).not.toHaveBeenCalled();
        await expect(provider.createBoxfoxOrder({ ...input, horooId: 8 }, beforeSubmit)).resolves.toEqual({ sid: "v3:other" });
        expect(beforeSubmit).toHaveBeenCalledOnce();
    });

    it("keeps accepted orders out of the dispatch queue", () => {
        expect(shouldQueueBoxfoxDeliveryJob({ status: "pending", externalId: "v3:abc" })).toBe(false);
        expect(normalizeBoxfoxDeliveryStatus("Delivered successfully")).toBe("delivered");
        expect(normalizeBoxfoxDeliveryStatus("Delivered to customer")).toBe("delivered");
        expect(normalizeBoxfoxDeliveryStatus("Delivery completed")).toBe("delivered");
        expect(normalizeBoxfoxDeliveryStatus("not delivered")).not.toBe("delivered");
    });

    it.each([false, null, {}, { deleted: 0, success: true }])("requires positive cancellation evidence for %j", async result => {
        login();
        listForCancellation();
        fetchMock.mockResolvedValueOnce(Response.json(result));
        await expect(provider.deleteBoxfoxOrder("v3:abc", input.remoteId)).rejects.toMatchObject({ code: "boxfox_delete_failed" });
    });

    it("never records a submission when the store ID is missing", async () => {
        vi.stubEnv("BOXFOX_STORE_ID", "");
        login();
        fetchMock.mockResolvedValueOnce(Response.json(addresses));
        const beforeSubmit = vi.fn();
        await expect(provider.createBoxfoxOrder(input, beforeSubmit)).rejects.toMatchObject({ code: "boxfox_store_required" });
        expect(beforeSubmit).not.toHaveBeenCalled();
        expect(fetchMock.mock.calls.some(([url, init]) => url === base + "/orders" && init?.method === "POST")).toBe(false);
    });

    it("uses the unique listed order ID instead of a callback SID and rejects conflicting order IDs", async () => {
        login();
        listForCancellation();
        await expect(provider.deleteBoxfoxOrder("v3:different", input.remoteId)).rejects.toMatchObject({ code: "boxfox_order_mismatch" });
        listForCancellation();
        fetchMock.mockResolvedValueOnce(Response.json({ deleted: 1 }));
        await expect(provider.deleteBoxfoxOrder("v3:event-id", input.remoteId, "callback"))
            .resolves.toMatchObject({ deleted: true, sid: "v3:abc" });
        expect(fetchMock).toHaveBeenLastCalledWith(base + "/orders/delete", expect.objectContaining({
            body: JSON.stringify({ ids: ["abc"] }),
        }));
    });

    it("recovers a lost submission only from a unique matching store listing", async () => {
        login();
        fetchMock.mockResolvedValueOnce(Response.json([])).mockResolvedValueOnce(Response.json([]));
        await expect(provider.deleteBoxfoxOrder("", input.remoteId, "submission"))
            .rejects.toMatchObject({ code: "boxfox_order_mismatch" });
        expect(fetchMock.mock.calls.some(([url]) => url === base + "/orders/delete")).toBe(false);
        listForCancellation();
        fetchMock.mockResolvedValueOnce(Response.json({ deleted: 1 }));
        await expect(provider.deleteBoxfoxOrder("", input.remoteId, "submission"))
            .resolves.toMatchObject({ deleted: true, sid: "v3:abc" });
        expect(fetchMock).toHaveBeenLastCalledWith(base + "/orders/delete", expect.objectContaining({
            body: JSON.stringify({ ids: ["abc"] }),
        }));
    });

    it("refuses to delete a delivery already out with the courier", async () => {
        login();
        const row = { id: "abc", storeId: "store-a", comment: "[REFLEX_ORDER_ID:ref-1]", status: "OUT_FOR_DELIVERY" };
        fetchMock.mockResolvedValueOnce(Response.json([])).mockResolvedValueOnce(Response.json([row]));
        await expect(provider.deleteBoxfoxOrder("v3:abc", input.remoteId)).rejects.toMatchObject({ code: "boxfox_dispatch_unconfirmed" });
        expect(fetchMock.mock.calls.some(([url]) => url === base + "/orders/delete")).toBe(false);
    });

    it.each(["callback", "submission"] as const)("never resolves a %s to an ambiguous store order", async source => {
        login();
        const row = { id: "abc", storeId: "store-a", comment: "[REFLEX_ORDER_ID:ref-1]", status: "CREATED" };
        fetchMock.mockResolvedValueOnce(Response.json([row])).mockResolvedValueOnce(Response.json([{ ...row, id: "def" }]));
        await expect(provider.deleteBoxfoxOrder(source === "submission" ? "" : "v3:event-id", input.remoteId, source))
            .rejects.toMatchObject({ code: "boxfox_order_mismatch" });
        expect(fetchMock.mock.calls.some(([url]) => url === base + "/orders/delete")).toBe(false);
    });

    it("refuses to delete another order in the same store", async () => {
        login();
        listForCancellation();
        await expect(provider.deleteBoxfoxOrder("v3:abc", "other")).rejects.toMatchObject({ code: "boxfox_order_mismatch" });
        expect(fetchMock.mock.calls.some(([url]) => url === base + "/orders/delete")).toBe(false);
    });

    it("rejects a different store before sending any address or order", async () => {
        login("other");
        await expect(provider.createBoxfoxOrder(input)).rejects.toMatchObject({ code: "boxfox_store_mismatch" });
        expect(fetchMock).toHaveBeenCalledTimes(2);
    });

    it("does not send an order for an unmapped district or with an unconfirmed store ID", async () => {
        login();
        fetchMock.mockResolvedValueOnce(Response.json(addresses));
        await expect(provider.createBoxfoxOrder({ ...input, horooId: 1 })).rejects.toMatchObject({ code: "boxfox_area_missing" });
        vi.stubEnv("BOXFOX_STORE_ID", "");
        await expect(provider.deleteBoxfoxOrder("v3:abc", input.remoteId)).rejects.toMatchObject({ code: "boxfox_store_required" });
        expect(fetchMock).toHaveBeenCalledTimes(3);
    });

    it("sends prepaid quantities and recovers the same string order ID on reconciliation", async () => {
        login();
        fetchMock.mockResolvedValueOnce(Response.json(addresses))
            .mockResolvedValueOnce(Response.json({ id: "remote-123" }, { status: 201 }));
        await expect(provider.createBoxfoxOrder(input)).resolves.toEqual({ sid: "v3:remote-123" });
        const [url, init] = fetchMock.mock.calls[3];
        expect(url).toBe(base + "/orders");
        const payload = JSON.parse(String(init?.body));
        expect(payload).toMatchObject({
            areaId: "bayanzurkh-1", phone: input.phone, address: input.address,
            items: [{ name: "tee-m", qty: 2, price: 0, give: false }],
        });
        expect(payload.comment).toMatch(/^\[REFLEX_ORDER_ID:ref-1\]/);
        fetchMock.mockResolvedValueOnce(Response.json([
            { id: "other", storeId: "store-a", comment: "random [REFLEX_ORDER_ID:ref-1]", status: "DELIVERED" },
            { id: "remote-123", storeId: "store-a", comment: payload.comment, status: "CREATED" },
        ])).mockResolvedValueOnce(Response.json([
            { id: "remote-123", storeId: "store-a", comment: payload.comment, status: "OUT_FOR_DELIVERY" },
        ]));
        const { list } = await provider.listBoxfoxOrders();
        expect(fetchMock.mock.calls[5][0]).toBe(base + "/orders?notCreated=1");
        expect(list).toEqual([{ remoteId: "ref-1", sid: "v3:remote-123", status: "OUT_FOR_DELIVERY" }]);
        expect(normalizeBoxfoxDeliveryStatus(list?.[0]?.status)).toBe("sent");
        expect(normalizeBoxfoxDeliveryStatus("CREATED")).toBe("pending");
        expect(normalizeBoxfoxDeliveryStatus("DELIVERED")).toBe("delivered");
    });

    it("fails reconciliation if the delivery list is unavailable or mixed across stores", async () => {
        login();
        fetchMock.mockResolvedValueOnce(Response.json([]))
            .mockResolvedValueOnce(new Response(null, { status: 503 }))
            .mockResolvedValueOnce(Response.json([{ id: "foreign", storeId: "other", status: "CREATED" }]));
        await expect(provider.listBoxfoxOrders()).rejects.toMatchObject({ code: "boxfox_request_failed" });
        await expect(provider.listBoxfoxOrders()).rejects.toMatchObject({ code: "boxfox_store_mismatch" });
    });

    it("isolates conflicting deliveries to the affected REFLEX order", async () => {
        login();
        const first = { id: "a", storeId: "store-a", comment: "[REFLEX_ORDER_ID:ref-1]", status: "CREATED" };
        fetchMock.mockResolvedValueOnce(Response.json([first, { ...first, id: "b", comment: "[REFLEX_ORDER_ID:ref-2]" }]))
            .mockResolvedValueOnce(Response.json([{ ...first, id: "c" }]));
        const { list } = await provider.listBoxfoxOrders();
        expect(list).toMatchObject([{ remoteId: "ref-1", ambiguous: true }, { remoteId: "ref-2", sid: "v3:b" }]);
    });

    it("blocks 3.0 cancellation and regional IDs on legacy rollback", async () => {
        vi.stubEnv("BOXFOX_API_VERSION", "1");
        await expect(provider.deleteBoxfoxOrder("v3:abc", input.remoteId)).rejects.toMatchObject({ code: "boxfox_order_invalid" });
        await expect(provider.deleteBoxfoxOrder("", input.remoteId, "submission")).rejects.toMatchObject({ code: "boxfox_order_invalid" });
        await expect(provider.createBoxfoxOrder({ ...input, horooId: 10001 })).rejects.toMatchObject({ code: "boxfox_area_invalid" });
        expect(fetchMock).not.toHaveBeenCalled();
    });

    it("rejects a missing legacy handle after marking submission and accepts a numeric fallback", async () => {
        vi.stubEnv("BOXFOX_API_VERSION", "1");
        const mark = vi.fn();
        fetchMock.mockResolvedValueOnce(Response.json({ token: "test-token" }))
            .mockResolvedValueOnce(Response.json({ sid: " ", id: false }))
            .mockResolvedValueOnce(Response.json({ sid: " ", id: 42 }));
        await expect(provider.createBoxfoxOrder(input, mark)).rejects.toMatchObject({ code: "boxfox_order_invalid" });
        expect(mark).toHaveBeenCalledOnce();
        expect(fetchMock).toHaveBeenCalledTimes(2);
        await expect(provider.createBoxfoxOrder(input)).resolves.toEqual({ sid: "42" });
    });

    it("does not mark a create as sent without a provider order ID", async () => {
        login();
        fetchMock.mockResolvedValueOnce(Response.json(addresses))
            .mockResolvedValueOnce(Response.json({ error: "missing" }));
        await expect(provider.createBoxfoxOrder(input)).rejects.toMatchObject({ code: "boxfox_order_invalid" });
    });

    it("renews an expired read session once but never replays a write", async () => {
        login();
        fetchMock.mockResolvedValueOnce(new Response(null, { status: 401 }));
        login("store-a", "new-token");
        fetchMock.mockResolvedValueOnce(Response.json([]))
            .mockResolvedValueOnce(Response.json([]))
            .mockResolvedValueOnce(Response.json(addresses))
            .mockResolvedValueOnce(new Response(null, { status: 401 }));
        await provider.listBoxfoxOrders();
        expect(fetchMock.mock.calls[5][1]?.headers).toMatchObject({ Authorization: "Bearer new-token" });
        await expect(provider.createBoxfoxOrder(input)).rejects.toMatchObject({ code: "boxfox_request_failed" });
        expect(fetchMock).toHaveBeenCalledTimes(9);
    });

    it("never deletes a legacy ID on the new service", async () => {
        await expect(provider.deleteBoxfoxOrder("old")).rejects.toMatchObject({ code: "boxfox_order_invalid" });
        login();
        listForCancellation();
        fetchMock.mockResolvedValueOnce(Response.json({ deleted: 1 }));
        await provider.deleteBoxfoxOrder("v3:abc", input.remoteId);
        expect(fetchMock).toHaveBeenLastCalledWith(base + "/orders/delete", expect.objectContaining({
            method: "POST", body: JSON.stringify({ ids: ["abc"] }),
        }));
    });
});
