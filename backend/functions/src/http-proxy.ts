import { gzip } from "node:zlib";
import { promisify } from "node:util";

const gzipAsync = promisify(gzip);

type HeaderRecord = Record<string, unknown>;

type ProxyResponseHeaders = Record<string, string | string[] | undefined>;

const COMPRESSIBLE_CONTENT_TYPE = /json|text|javascript|xml|svg/i;
const MIN_COMPRESS_BYTES = 1024;

/**
 * True only when the client's Accept-Encoding actually permits gzip: a bare
 * substring check would also match "gzip;q=0", which explicitly refuses it.
 */
export function acceptsGzip(acceptEncoding: unknown): boolean {
    const raw = String(acceptEncoding ?? "").toLowerCase();
    if (!raw) return false;
    for (const part of raw.split(",")) {
        const [name, ...params] = part.split(";").map((entry) => entry.trim());
        if (name !== "gzip" && name !== "*") continue;
        const qParam = params.find((param) => param.startsWith("q="));
        if (!qParam) return true;
        const quality = Number.parseFloat(qParam.slice(2));
        return Number.isFinite(quality) && quality > 0;
    }
    return false;
}

function withVaryAcceptEncoding(headers: ProxyResponseHeaders): ProxyResponseHeaders {
    const merged: ProxyResponseHeaders = { ...headers };
    let existingVary = "";
    for (const key of Object.keys(merged)) {
        if (key.toLowerCase() === "vary") {
            existingVary = String(merged[key] ?? "");
            delete merged[key];
        }
    }
    merged.vary = existingVary && !/accept-encoding/i.test(existingVary)
        ? `${existingVary}, Accept-Encoding`
        : existingVary || "Accept-Encoding";
    return merged;
}

/**
 * Cloud Functions 2nd gen does not gzip responses. The catalog payloads are
 * hundreds of KB of JSON, so compress here when the client accepts it —
 * OkHttp and URLSession both decompress transparently.
 *
 * Every compressible response carries `Vary: Accept-Encoding` — including
 * the ones we skip — so a shared cache never serves one client's encoding
 * variant to another. Compression is async: gzipSync would stall the event
 * loop for the exact large payloads this targets.
 */
export async function maybeCompressResponse(input: {
    acceptEncoding: unknown;
    headers: ProxyResponseHeaders;
    body: string;
}): Promise<{ body: string | Buffer; headers: ProxyResponseHeaders }> {
    const contentType = String(input.headers["content-type"] ?? "");
    const alreadyEncoded = Boolean(input.headers["content-encoding"]);
    const compressible = COMPRESSIBLE_CONTENT_TYPE.test(contentType) && !alreadyEncoded;

    if (!compressible) {
        return { body: input.body, headers: input.headers };
    }

    const raw = Buffer.from(input.body ?? "");
    if (!acceptsGzip(input.acceptEncoding) || raw.length < MIN_COMPRESS_BYTES) {
        return { body: input.body, headers: withVaryAcceptEncoding(input.headers) };
    }

    const compressed = await gzipAsync(raw);
    const headers = withVaryAcceptEncoding(input.headers);
    for (const key of Object.keys(headers)) {
        if (key.toLowerCase() === "content-length") {
            delete headers[key];
        }
    }
    headers["content-encoding"] = "gzip";
    headers["content-length"] = String(compressed.length);
    return { body: compressed, headers };
}

export function normalizeHeaders(
    headers: HeaderRecord,
    forwardedUrl?: string,
    forwardedProto?: string,
) {
    const normalized: Record<string, string | string[]> = {};
    for (const [key, value] of Object.entries(headers)) {
        if (value == null) continue;
        const lowerKey = key.toLowerCase();
        if (["content-length", "transfer-encoding", "connection"].includes(lowerKey)) {
            continue;
        }
        normalized[key] = Array.isArray(value)
            ? value.map((entry) => String(entry))
            : String(value);
    }
    if (forwardedUrl) {
        normalized["x-reflex-forwarded-url"] = forwardedUrl;
    }
    if (forwardedProto) {
        normalized["x-forwarded-proto"] = forwardedProto;
    }
    if (headers.host) {
        normalized["x-forwarded-host"] = Array.isArray(headers.host)
            ? String(headers.host[0])
            : String(headers.host);
    }
    return normalized;
}

export function requestPayload(request: {
    method?: string;
    rawBody?: Buffer;
    body?: unknown;
    headers: HeaderRecord;
}) {
    if (request.rawBody) {
        return request.rawBody.length > 0 ? request.rawBody : undefined;
    }
    if (request.body == null) {
        return undefined;
    }
    const method = typeof request.method === "string" ? request.method.toUpperCase() : "";
    const isSyntheticEmptyObject = typeof request.body === "object"
        && !Buffer.isBuffer(request.body)
        && Object.keys(request.body as Record<string, unknown>).length === 0;
    if (isSyntheticEmptyObject && ["DELETE", "GET", "HEAD", "OPTIONS"].includes(method)) {
        return undefined;
    }
    if (typeof request.body === "string" || Buffer.isBuffer(request.body)) {
        return request.body;
    }
    return JSON.stringify(request.body);
}
