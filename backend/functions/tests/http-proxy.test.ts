import { gunzipSync } from "node:zlib";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import type { FastifyInstance } from "fastify";
import { buildApp } from "../src/app";
import { maybeCompressResponse, normalizeHeaders, requestPayload } from "../src/http-proxy";

describe("maybeCompressResponse", () => {
    const bigJson = JSON.stringify({ items: Array.from({ length: 200 }, (_, i) => ({ id: i, name: `product-${i}` })) });

    it("gzips large json when the client accepts gzip", async () => {
        const { body, headers } = await maybeCompressResponse({
            acceptEncoding: "gzip, deflate, br",
            headers: { "content-type": "application/json; charset=utf-8", "content-length": String(bigJson.length) },
            body: bigJson,
        });

        expect(Buffer.isBuffer(body)).toBe(true);
        expect(headers["content-encoding"]).toBe("gzip");
        expect(headers.vary).toBe("Accept-Encoding");
        expect(Number(headers["content-length"])).toBeLessThan(bigJson.length);
        expect(gunzipSync(body as Buffer).toString()).toBe(bigJson);
    });

    it("skips compression but still varies on Accept-Encoding when the client does not accept gzip", async () => {
        const { body, headers } = await maybeCompressResponse({
            acceptEncoding: undefined,
            headers: { "content-type": "application/json" },
            body: bigJson,
        });

        expect(body).toBe(bigJson);
        expect(headers["content-encoding"]).toBeUndefined();
        // A shared cache must key identity and gzip variants separately even
        // when this particular response was not compressed.
        expect(headers.vary).toBe("Accept-Encoding");
    });

    it("honors gzip;q=0 as a refusal", async () => {
        const { body, headers } = await maybeCompressResponse({
            acceptEncoding: "br, gzip;q=0",
            headers: { "content-type": "application/json" },
            body: bigJson,
        });

        expect(body).toBe(bigJson);
        expect(headers["content-encoding"]).toBeUndefined();
        expect(headers.vary).toBe("Accept-Encoding");
    });

    it("skips small bodies and non-text content types", async () => {
        const small = await maybeCompressResponse({
            acceptEncoding: "gzip",
            headers: { "content-type": "application/json" },
            body: "{\"ok\":true}",
        });
        expect(small.body).toBe("{\"ok\":true}");
        expect(small.headers.vary).toBe("Accept-Encoding");

        const binary = await maybeCompressResponse({
            acceptEncoding: "gzip",
            headers: { "content-type": "image/png" },
            body: bigJson,
        });
        expect(binary.body).toBe(bigJson);
        // Non-compressible types have no encoding variants to vary on.
        expect(binary.headers.vary).toBeUndefined();
    });

    it("merges Accept-Encoding into an existing Vary header", async () => {
        const { headers } = await maybeCompressResponse({
            acceptEncoding: "gzip",
            headers: { "content-type": "application/json", vary: "Origin" },
            body: bigJson,
        });

        expect(headers.vary).toBe("Origin, Accept-Encoding");
    });

    it("does not double-compress already encoded responses", async () => {
        const { body, headers } = await maybeCompressResponse({
            acceptEncoding: "gzip",
            headers: { "content-type": "application/json", "content-encoding": "gzip" },
            body: bigJson,
        });

        expect(body).toBe(bigJson);
        expect(headers["content-encoding"]).toBe("gzip");
    });
});

describe("http proxy helpers", () => {
    it("keeps malformed json strings unchanged", () => {
        const payload = requestPayload({
            body: "{\"invalid_json\":",
            headers: { "content-type": "application/json" },
        });

        expect(payload).toBe("{\"invalid_json\":");
    });

    it("serializes empty json objects instead of dropping them", () => {
        const payload = requestPayload({
            body: {},
            headers: { "content-type": "application/json" },
        });

        expect(payload).toBe("{}");
    });

    it("does not synthesize a body when Firebase provides an empty raw body", () => {
        const payload = requestPayload({
            rawBody: Buffer.alloc(0),
            body: {},
            headers: { "content-type": "application/octet-stream" },
        });

        expect(payload).toBeUndefined();
    });

    it("does not synthesize a body for Firebase DELETE requests without rawBody", () => {
        const payload = requestPayload({
            method: "DELETE",
            body: {},
            headers: {},
        });

        expect(payload).toBeUndefined();
    });

    it("normalizes proxy headers and strips hop-by-hop headers", () => {
        const headers = normalizeHeaders(
            {
                host: "example.com",
                connection: "keep-alive",
                "content-length": "12",
                accept: "application/json",
            },
            "/v1/admin/products",
            "https",
        );

        expect(headers).toMatchObject({
            host: "example.com",
            accept: "application/json",
            "x-forwarded-host": "example.com",
            "x-reflex-forwarded-url": "/v1/admin/products",
            "x-forwarded-proto": "https",
        });
        expect(headers).not.toHaveProperty("connection");
        expect(headers).not.toHaveProperty("content-length");
    });
});

describe("http proxy malformed json regression", () => {
    let app: FastifyInstance;

    beforeAll(async () => {
        app = await buildApp({ skipBootstrapping: true });
        await app.ready();
    });

    afterAll(async () => {
        await app.close();
    });

    it("returns 400 instead of leaking a 500 for malformed json", async () => {
        const payload = requestPayload({
            body: "{\"invalid_json\":",
            headers: { "content-type": "application/json" },
        });

        const response = await app.inject({
            method: "POST",
            url: "/v1/webhooks/qpay",
            headers: {
                "content-type": "application/json",
                "x-webhook-secret": "test-secret",
            },
            payload,
        });

        expect(response.statusCode).toBe(400);
        expect(response.json()).toMatchObject({
            code: "FST_ERR_CTP_INVALID_JSON_BODY",
        });
    });

    it("does not reject empty Firebase DELETE requests at the content-type layer", async () => {
        const payload = requestPayload({
            rawBody: Buffer.alloc(0),
            body: {},
            headers: { "content-type": "application/octet-stream" },
        });

        const response = await app.inject({
            method: "DELETE",
            url: "/v1/admin/products/product-1",
            headers: {
                "content-type": "application/octet-stream",
            },
            payload,
        });

        expect(response.statusCode).not.toBe(415);
        expect(response.json()).not.toMatchObject({
            code: "FST_ERR_CTP_INVALID_MEDIA_TYPE",
        });
    });

    it("does not reject proxied Firebase DELETE requests that omit rawBody", async () => {
        const payload = requestPayload({
            method: "DELETE",
            body: {},
            headers: {},
        });

        const response = await app.inject({
            method: "DELETE",
            url: "/v1/admin/products/product-1",
            payload,
        });

        expect(response.statusCode).toBe(401);
        expect(response.json()).toMatchObject({
            code: "unauthorized",
        });
    });

    it("authenticates protected admin mutations before validating request bodies", async () => {
        const response = await app.inject({
            method: "POST",
            url: "/v1/admin/products",
            headers: {
                "content-type": "application/json",
            },
            payload: "{}",
        });

        expect(response.statusCode).toBe(401);
        expect(response.json()).toMatchObject({
            code: "unauthorized",
        });
    });

    it("authenticates protected customer mutations before validating request bodies", async () => {
        const response = await app.inject({
            method: "PATCH",
            url: "/v1/notifications/preferences",
            headers: {
                "content-type": "application/json",
            },
            payload: "{}",
        });

        expect(response.statusCode).toBe(401);
        expect(response.json()).toMatchObject({
            code: "unauthorized",
        });
    });

    it("keeps public validation behavior for public read routes", async () => {
        const response = await app.inject({
            method: "GET",
            url: "/v1/reviews",
        });

        expect(response.statusCode).toBe(400);
        expect(response.json()).toMatchObject({
            code: "FST_ERR_VALIDATION",
        });
    });
});
