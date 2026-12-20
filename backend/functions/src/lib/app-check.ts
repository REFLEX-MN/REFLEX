import type { FastifyRequest } from "fastify";
import { isCustomerAppCheckEnforced } from "../config";
import { appCheck } from "../firebase";
import { unauthorized } from "./errors";

function readAppCheckHeader(headers: Record<string, unknown>) {
    const header = headers["x-firebase-appcheck"];
    if (typeof header === "string") return header.trim();
    if (Array.isArray(header) && typeof header[0] === "string") return header[0].trim();
    return "";
}

// Public read-only endpoints stay open so catalog warmers, link previews, and
// CDN fetches keep working when enforcement is turned on.
const PUBLIC_READ_PREFIXES = [
    "/v1/webhooks/",
    "/v1/catalog/",
    "/v1/media",
    "/v1/search",
    "/v1/delivery/metadata",
];

export function requiresCustomerAppCheck(path: string) {
    const normalizedPath = (path || "/").split("?")[0];
    return normalizedPath.startsWith("/v1/") &&
        !PUBLIC_READ_PREFIXES.some((prefix) => normalizedPath.startsWith(prefix));
}

export async function verifyCustomerAppCheck(request: FastifyRequest) {
    if (!isCustomerAppCheckEnforced()) {
        return null;
    }

    if (!requiresCustomerAppCheck(request.url || "/")) {
        return null;
    }

    const token = readAppCheckHeader(request.headers as Record<string, unknown>);
    if (!token) {
        unauthorized("App Check token is required");
    }

    try {
        return await appCheck.verifyToken(token);
    } catch {
        unauthorized("App Check token is invalid");
    }
}
