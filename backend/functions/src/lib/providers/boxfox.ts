import { getBoxfoxConfig } from "../../config";
import { badRequest, conflict } from "../errors";
import * as v3 from "./boxfox-v3";

type BoxfoxTokenCache = {
    token: string;
    expiresAt: number;
};

let tokenCache: BoxfoxTokenCache | null = null;
let tokenRequest: Promise<string> | null = null;

const REQUEST_TIMEOUT_MS = 30_000;

async function getBoxfoxToken(): Promise<string> {
    if (tokenCache && tokenCache.expiresAt > Date.now() + 60_000) {
        return tokenCache.token;
    }

    if (!tokenRequest) {
        tokenRequest = requestBoxfoxToken().finally(() => {
            tokenRequest = null;
        });
    }
    return tokenRequest;
}

async function requestBoxfoxToken(): Promise<string> {
    const boxfoxConfig = getBoxfoxConfig();
    if (!boxfoxConfig.username || !boxfoxConfig.password) {
        badRequest("boxfox_config_missing", "Boxfox credentials are not configured");
    }

    const response = await fetch(`${boxfoxConfig.baseUrl}/token`, {
        signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS),
        method: "POST",
        headers: {
            "Content-Type": "application/json",
        },
        body: JSON.stringify({
            username: boxfoxConfig.username,
            password: boxfoxConfig.password,
        }),
    });

    if (!response.ok) {
        conflict("boxfox_auth_failed", `Boxfox auth failed with status ${response.status}`);
    }

    const body: unknown = await response.json();
    // Boxfox can reject a login with HTTP 200. The guide spells хэрэглэгчийн with an extra э.
    const result = body && typeof body === "object" ? body : null;
    const rawError = typeof body === "string" ? body : result && "error" in result ? result.error : undefined;
    const error = typeof rawError === "string" ? rawError.trim() : rawError;
    if (typeof error === "string" && /^Хэрэгэ?лэгчийн нэр, нууц үг буруу байна\.?$/iu.test(error)) {
        conflict("boxfox_auth_failed", "Boxfox rejected the configured credentials");
    }
    if (typeof error === "string" && error) {
        conflict("boxfox_auth_failed", "Boxfox rejected the login request");
    }
    const token = result && !error && "token" in result ? result.token : undefined;
    if (typeof token !== "string" || !token.trim()) {
        badRequest("boxfox_auth_invalid", "Boxfox auth response is invalid");
    }
    tokenCache = {
        token,
        expiresAt: Date.now() + (55 * 60_000),
    };
    return token;
}

async function authedBoxfoxRequest<T>(path: string, init: RequestInit, beforeSubmit?: () => Promise<void>): Promise<T> {
    const boxfoxConfig = getBoxfoxConfig();
    const token = await getBoxfoxToken();
    await beforeSubmit?.();
    const response = await fetch(`${boxfoxConfig.baseUrl}${path}`, {
        ...init,
        signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS),
        headers: {
            ...(init.headers || {}),
            "Content-Type": "application/json",
            token,
        },
    });

    if (!response.ok) {
        conflict("boxfox_request_failed", `Boxfox request failed with status ${response.status}`);
    }

    return response.json() as Promise<T>;
}

export async function fetchBoxfoxGeoMetadata() {
    const boxfoxConfig = getBoxfoxConfig();
    if (boxfoxConfig.useV3) return v3.fetchGeoMetadata(boxfoxConfig);
    const response = await fetch(`${boxfoxConfig.baseUrl}/duureg_list`, {
        signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS),
    });
    if (!response.ok) {
        conflict("boxfox_geo_failed", `Boxfox geo sync failed with status ${response.status}`);
    }
    const body = await response.json() as {
        duuregList?: Array<{ id?: number; code?: string; name?: string }>;
        horooList?: Array<{ id?: number; code?: string; name?: string; duuregId?: number }>;
    };

    return {
        duuregList: (body.duuregList || []).filter((entry) => entry.id && entry.name),
        horooList: (body.horooList || []).filter((entry) => entry.id && entry.name && entry.duuregId),
    };
}

export type BoxfoxOrderInput = {
    phone: string;
    horooId: number;
    address: string;
    memo: string;
    remoteId: string;
    products: Array<{ code: string; qty: number }>;
};

function legacyHandle(value: unknown) {
    if (typeof value === "number" && Number.isSafeInteger(value) && value > 0) return String(value);
    if (typeof value !== "string") return "";
    const handle = value.trim();
    return handle.startsWith("v3:") ? "" : handle;
}

export async function createBoxfoxOrder(input: BoxfoxOrderInput, beforeSubmit?: () => Promise<void>): Promise<{ id?: number; sid?: string }> {
    const config = getBoxfoxConfig();
    if (config.useV3) return v3.createOrder(config, input, beforeSubmit);
    if (input.horooId >= 10_000) badRequest("boxfox_area_invalid", "Address requires Boxfox 3.0");
    const result = await authedBoxfoxRequest<{ id?: unknown; sid?: unknown } | null>("/order_create", {
        method: "POST",
        body: JSON.stringify(input),
    }, beforeSubmit);
    const sid = legacyHandle(result?.sid) || legacyHandle(result?.id);
    if (!sid) conflict("boxfox_order_invalid", "Missing or invalid legacy Boxfox order ID");
    return { sid };
}

export async function deleteBoxfoxOrder(sid: string, remoteId?: string, source: "order" | "callback" | "submission" = "order"): Promise<{ deleted?: boolean; sid?: string }> {
    const config = getBoxfoxConfig();
    if (config.useV3) return v3.deleteOrder(config, sid, remoteId, source);
    if (source === "submission" || sid.startsWith("v3:")) badRequest("boxfox_order_invalid", "Cancellation requires Boxfox 3.0");
    return authedBoxfoxRequest<{ deleted?: boolean }>("/order_delete", {
        method: "POST",
        body: JSON.stringify({ sid }),
    });
}

export async function listBoxfoxOrders() {
    const config = getBoxfoxConfig();
    if (config.useV3) return v3.listOrders(config);
    return authedBoxfoxRequest<{ list?: Array<Record<string, unknown>> }>("/order_list", {
        method: "GET",
    });
}
