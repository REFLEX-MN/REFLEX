import { z } from "zod";
import type { getBoxfoxConfig } from "../../config";
import { badRequest, conflict } from "../errors";
import type { BoxfoxOrderInput } from "./boxfox";

type Config = ReturnType<typeof getBoxfoxConfig>;
type Session = { token: string; expires: number };
const id = z.string().trim().min(1);
const loginSchema = z.object({ accessToken: id });
const profileSchema = z.object({ role: z.literal("STORE"), storeId: id });
const areasSchema = z.array(z.object({ id, district: id, khoroo: id })).min(1);
const ordersSchema = z.array(z.object({ id, storeId: id, status: id, comment: z.string().nullish() }));
const orderRef = "v3:";

async function request(config: Config, path: string, token?: string, data?: unknown) {
    return fetch(config.baseUrl + path, {
        method: data === undefined ? "GET" : "POST",
        redirect: "error",
        signal: AbortSignal.timeout(30_000),
        headers: {
            "Content-Type": "application/json",
            ...(token && { Authorization: `Bearer ${token}` }),
        },
        body: JSON.stringify(data),
    });
}

async function login(config: Config): Promise<Session> {
    if (!config.username || !config.password || !config.baseUrl.startsWith("https://")) {
        badRequest("boxfox_config_missing", "Boxfox requires HTTPS and a store login");
    }
    const auth = await request(config, "/auth/login", undefined, {
        identifier: config.username, password: config.password,
    });
    if (!auth.ok) conflict("boxfox_auth_failed", `Boxfox login failed with status ${auth.status}`);
    const login = loginSchema.safeParse(await auth.json().catch(() => null));
    if (!login.success) conflict("boxfox_auth_invalid", "Missing Boxfox access token");
    const token = login.data.accessToken;
    const me = await request(config, "/auth/me", token);
    if (!me.ok) conflict("boxfox_auth_failed", "Boxfox store verification failed");
    const profile = profileSchema.safeParse(await me.json().catch(() => null));
    if (!profile.success || (config.storeId && profile.data.storeId !== config.storeId)) {
        conflict("boxfox_store_mismatch", "Unexpected Boxfox store account");
    }
    return { token, expires: Date.now() + 55 * 60_000 };
}

// Keep concurrent jobs on the same verified session. A changed store or login must reauthenticate.
let cached: { config: Config; pending: Promise<Session> } | undefined;
async function session(config: Config): Promise<Session> {
    if (!cached || cached.config.username !== config.username || cached.config.password !== config.password
        || cached.config.baseUrl !== config.baseUrl || cached.config.storeId !== config.storeId) {
        cached = { config, pending: login(config) };
    }
    const active = cached;
    try {
        const result = await active.pending;
        if (result.expires > Date.now()) return result;
        if (cached === active) cached = undefined;
        return session(config);
    } catch (error) {
        if (cached === active) cached = undefined;
        throw error;
    }
}

async function api(config: Config, path: string, data?: unknown, beforeSubmit?: () => Promise<void>): Promise<unknown> {
    if (data !== undefined && !config.storeId) {
        badRequest("boxfox_store_required", "Confirm the Boxfox store ID before sending orders");
    }
    const current = await session(config);
    await beforeSubmit?.();
    let response = await request(config, path, current.token, data);
    if (response.status === 401) {
        current.expires = 0;
        // Never replay a write. Delivery jobs check for an existing REFLEX marker on retry.
        if (data === undefined) response = await request(config, path, (await session(config)).token);
    }
    if (!response.ok) conflict("boxfox_request_failed", `Boxfox request failed with status ${response.status}`);
    if (response.status === 204) return null;
    return response.json().catch(() => conflict("boxfox_request_invalid", "Invalid Boxfox response"));
}

// The app and saved addresses use the original numeric IDs. Match the district and
// khoroo together, never the position of an area in Boxfox's response.
const districts = [
    { key: "БГД", id: 3, code: "00001", name: "Баянгол", first: 8, count: 34 },
    { key: "БЗД", id: 4, code: "00002", name: "Баянзүрх", first: 42, count: 43 },
    { key: "СХД", id: 6, code: "00005", name: "Сонгинохайрхан", first: 93, count: 43 },
    { key: "СБД", id: 7, code: "00007", name: "Сүхбаатар", first: 136, count: 20 },
    { key: "ХУД", id: 8, code: "00008", name: "Хан уул", first: 156, count: 25 },
    { key: "ЧД", id: 9, code: "00009", name: "Чингэлтэй", first: 181, count: 24 },
];

const regional = { id: 345, code: "00015", name: "Орон нутаг" };
// Keep the original regional IDs. New 3.0 locations use a separate range so an old
// address (e.g. a numbered khoroo in Налайх) cannot silently change destination.
const regionalIds = new Map<string, number>([
    ["Архангай", 1805], ["Баян-Өлгий", 1806], ["Баянхонгор", 1807], ["Булган", 1808],
    ["Говьсүмбэр", 1810], ["Дархан", 1811], ["Дорноговь", 1812], ["Дорнод", 1813],
    ["Дундговь", 1814], ["Завхан", 1815], ["Өвөрхангай", 1817], ["Өмнөговь", 1818],
    ["Сүхбаатар", 1819], ["Сэлэнгэ", 1820], ["Төв аймаг", 1821], ["Увс", 1822],
    ["Ховд", 1823], ["Хөвсгөл", 1824], ["Хэнтий", 1825], ["Эрдэнэт", 1826],
    ["Багануур", 10001], ["Баян-Адарга", 10002], ["бор-өндөр", 10003], ["Дадал", 10004],
    ["Дэлгэрхаан", 10005], ["Зүүн хараа", 10006], ["Налайх", 10007], ["Норвилон", 10008],
    ["Өмнөдэлгэр", 10009], ["Хөтөл", 10010], ["цэнхэр мандал", 10011], ["Чойр", 10012],
    ["Замын-Үүд", 10013], ["Говь-Алтай", 10014],
]);

function location(district: string, khoroo: string) {
    // Boxfox currently lists Говь-Алтай under СХД. Accept only this named exception
    // and keep the same regional ID if Boxfox moves it to ОН.
    const isGoviAltai = (district === "СХД" || district === "ОН") && khoroo.toLowerCase() === "говь-алтай";
    if (district === "ОН" || isGoviAltai) {
        const name = isGoviAltai ? "Говь-Алтай" : khoroo;
        const id = regionalIds.get(name);
        return id && { id, name, duuregId: regional.id };
    }
    const d = districts.find(entry => entry.key === district);
    const number = Number(khoroo);
    if (!d || !/^[1-9]\d*$/.test(khoroo) || number > d.count) return;
    return { id: d.first + number - 1, name: `${number}-р хороо`, duuregId: d.id };
}

async function areas(config: Config) {
    const parsed = areasSchema.safeParse(await api(config, "/zones/areas/search"));
    if (!parsed.success) conflict("boxfox_geo_failed", "Invalid Boxfox area list");
    const byId = new Map<number, { areaId: string; duuregId: number; name: string }>();
    const ambiguous = new Set<number>();
    for (const area of parsed.data) {
        const match = location(area.district, area.khoroo);
        if (!match || ambiguous.has(match.id)) continue;
        if (byId.delete(match.id)) {
            ambiguous.add(match.id);
            continue;
        }
        byId.set(match.id, { areaId: area.id, duuregId: match.duuregId, name: match.name });
    }
    if (!byId.size) conflict("boxfox_geo_failed", "No matching Boxfox areas");
    return byId;
}

export async function fetchGeoMetadata(config: Config) {
    const mapped = await areas(config);
    const horooList = [...mapped].sort(([a], [b]) => a - b)
        .map(([id, { name, duuregId }]) => ({ id, name, code: "", duuregId }));
    const duuregList = [...districts, regional].filter(d => horooList.some(h => h.duuregId === d.id))
        .map(({ id, name, code }) => ({ id, name, code }));
    return { duuregList, horooList };
}

export async function listOrders(config: Config): Promise<{ list: Record<string, unknown>[] }> {
    if (!config.storeId) badRequest("boxfox_store_required", "Confirm the Boxfox store ID before syncing orders");
    // The merchant portal splits new orders and deliveries. Read in this order so a
    // dispatch between requests cannot disappear from the retry check.
    const matches = new Map<string, { sid: string; remoteId: string; status: string; ambiguous?: boolean }>();
    for (const path of ["/orders", "/orders?notCreated=1"]) {
        const parsed = ordersSchema.safeParse(await api(config, path));
        if (!parsed.success) conflict("boxfox_orders_invalid", "Invalid Boxfox order list");
        for (const row of parsed.data) {
            if (row.storeId !== config.storeId) conflict("boxfox_store_mismatch", "Unexpected Boxfox order owner");
            const remoteId = row.comment?.match(/^\[REFLEX_ORDER_ID:([A-Za-z0-9_-]+)\]/)?.[1];
            if (!remoteId) continue;
            const sid = orderRef + row.id;
            const existing = matches.get(remoteId);
            if (existing && existing.sid !== sid) {
                existing.ambiguous = true;
                continue;
            }
            if (existing?.ambiguous) continue;
            matches.set(remoteId, { sid, remoteId, status: row.status });
        }
    }
    return { list: [...matches.values()] };
}

export async function createOrder(config: Config, input: BoxfoxOrderInput, beforeSubmit?: () => Promise<void>) {
    if (!/^[A-Za-z0-9_-]+$/.test(input.remoteId)) badRequest("boxfox_order_invalid", "Invalid REFLEX order ID");
    const area = (await areas(config)).get(input.horooId);
    if (!area) badRequest("boxfox_area_missing", "Address is outside the mapped Boxfox areas");
    const marker = `[REFLEX_ORDER_ID:${input.remoteId}]`;
    const result = await api(config, "/orders", {
        phone: input.phone,
        areaId: area.areaId,
        address: input.address,
        comment: `${marker}\n${input.memo.replace(marker, "").trim()}`.trim(),
        isReturn: false,
        // REFLEX only forwards paid orders. Never collect a second payment at delivery.
        items: input.products.map(item => ({ name: item.code, qty: item.qty, price: 0, give: false })),
    }, beforeSubmit);
    const created = z.object({ id }).safeParse(result);
    if (!created.success) conflict("boxfox_order_invalid", "Missing Boxfox order ID");
    return { sid: orderRef + created.data.id };
}

export async function deleteOrder(config: Config, sid: string, remoteId: string | undefined, source: "order" | "callback" | "submission") {
    const validHandle = source === "submission"
        ? !sid && Boolean(remoteId)
        : sid.startsWith(orderRef) && sid.length > orderRef.length;
    if (!validHandle) {
        badRequest("boxfox_order_invalid", "Cannot cancel a legacy order through Boxfox 3.0");
    }
    // A callback SID may identify an event. Only an order ID from this store can target a delete.
    const match = (await listOrders(config)).list.find(row => row.remoteId === remoteId);
    if (!match || match.ambiguous || typeof match.sid !== "string" || (source === "order" && match.sid !== sid)) {
        conflict("boxfox_order_mismatch", "Cannot verify Boxfox cancellation target");
    }
    if (match.status !== "CREATED") {
        conflict("boxfox_dispatch_unconfirmed", "Check dispatch with Boxfox before releasing inventory");
    }
    const result = await api(config, "/orders/delete", { ids: [match.sid.slice(orderRef.length)] });
    const confirmation = z.object({
        deleted: z.union([z.literal(true), z.literal(1)]).optional(),
        success: z.literal(true).optional(),
        error: z.union([z.null(), z.literal(false), z.literal("")]).optional(),
    }).safeParse(result);
    if (!confirmation.success || !(confirmation.data.deleted || confirmation.data.success)) {
        conflict("boxfox_delete_failed", "Boxfox did not delete the order");
    }
    return { deleted: true, sid: match.sid };
}
