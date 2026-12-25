import cors from "@fastify/cors";
import swagger from "@fastify/swagger";
import Fastify from "fastify";
import { serializerCompiler, validatorCompiler, jsonSchemaTransform } from "fastify-type-provider-zod";
import { HttpError, unauthorized } from "./lib/errors";
import { isDependencyUnavailableError } from "./lib/error-classification";
import { verifyCustomerAppCheck } from "./lib/app-check";
import { authenticateOptional } from "./lib/auth";
import { registerRoutes } from "./routes";

function routeRequiresViewer(url: string, rawMethod: string) {
    const path = url.split("?")[0] || "";
    const method = rawMethod.toUpperCase();
    return path.startsWith("/v1/admin")
        || path === "/v1/session/bootstrap"
        || path === "/v1/me"
        || path.startsWith("/v1/me/")
        || path.startsWith("/v1/orders")
        || path.startsWith("/v1/notifications")
        || path.startsWith("/v1/stock-alerts")
        || path === "/v1/feedback"
        || (path === "/v1/reviews" && method !== "GET");
}

export async function buildApp(options: { skipBootstrapping?: boolean } = {}) {
    const app = Fastify({
        logger: true,
    });

    app.decorateRequest("viewer", null);
    app.setValidatorCompiler(validatorCompiler);
    app.setSerializerCompiler(serializerCompiler);
    app.addContentTypeParser(/^image\/.*/, { parseAs: "buffer" }, (_request, body, done) => done(null, body));
    app.addContentTypeParser(/^video\/.*/, { parseAs: "buffer" }, (_request, body, done) => done(null, body));
    app.addContentTypeParser("application/octet-stream", { parseAs: "buffer" }, (_request, body, done) => done(null, body));
    app.addContentTypeParser("*", { parseAs: "buffer" }, (request, body, done) => {
        if (body.length === 0) {
            done(null, undefined);
            return;
        }

        const contentType = request.headers["content-type"];
        const mediaType = Array.isArray(contentType) ? contentType[0] : contentType;
        done(new HttpError(
            415,
            "FST_ERR_CTP_INVALID_MEDIA_TYPE",
            `Unsupported Media Type${mediaType ? `: ${mediaType}` : ""}`,
        ));
    });

    // The API is consumed by the native apps (no CORS) and our own web origins.
    // Mobile clients are unaffected; this only restricts browsers.
    const project = process.env.GCLOUD_PROJECT || process.env.GCP_PROJECT;
    const adminOrigins = new Set([
        "https://reflexshop.mn",
        "https://www.reflexshop.mn",
        ...(project ? ["https://" + project + ".web.app", "https://" + project + ".firebaseapp.com"] : []),
        ...(process.env.ADMIN_WEB_ORIGINS || "").split(",").map(origin => origin.trim()).filter(Boolean),
    ]);
    await app.register(cors, {
        methods: ["GET", "HEAD", "POST", "PUT", "PATCH", "DELETE"],
        origin: [
            ...adminOrigins,
            "https://reflex.example",
            "https://www.reflex.example",
            "https://shop.example.invalid",
            "https://auth.example.invalid",
        ],
    });

    await app.register(swagger, {
        openapi: {
            info: {
                title: "REFLEX Backend API",
                version: "1.0.0",
            },
            servers: [
                {
                    url: "/",
                },
            ],
            components: {
                securitySchemes: {
                    bearerAuth: {
                        type: "http",
                        scheme: "bearer",
                        bearerFormat: "JWT",
                    },
                },
            },
        },
        transform: jsonSchemaTransform,
    });

    app.addHook("onRequest", async (request, reply) => {
        // The Functions wrapper handles preflights globally. Restrict actual
        // browser requests here as well, while retaining native app access.
        if (request.url.startsWith("/v1/admin/")) {
            reply.header("Cache-Control", "private, no-store");
            const origin = request.headers.origin;
            if (origin !== undefined && !adminOrigins.has(origin)) {
                throw new HttpError(403, "forbidden", "Admin web origin is not configured");
            }
        }
        await verifyCustomerAppCheck(request);
        request.viewer = await authenticateOptional(request);
        if (routeRequiresViewer(request.url, request.method) && !request.viewer) {
            unauthorized();
        }
    });

    app.setErrorHandler(async (error, request, reply) => {
        if (error instanceof HttpError) {
            reply.code(error.statusCode).send({
                error: error.message,
                code: error.code,
                details: error.details,
            });
            return;
        }
        if (
            typeof (error as { statusCode?: unknown }).statusCode === "number"
            && (error as { statusCode: number }).statusCode >= 400
            && (error as { statusCode: number }).statusCode < 500
        ) {
            const message = error instanceof Error ? error.message : "Invalid request";
            reply.code((error as { statusCode: number }).statusCode).send({
                error: message,
                code: typeof (error as { code?: unknown }).code === "string"
                    ? (error as { code: string }).code
                    : "invalid_request",
            });
            return;
        }
        if (isDependencyUnavailableError(error)) {
            reply.code(503).send({
                error: "Service temporarily unavailable",
                code: "dependency_unavailable",
            });
            return;
        }
        request.log?.error?.(error);
        reply.code(500).send({
            error: "Internal server error",
            code: "internal_error",
        });
    });

    await registerRoutes(app, options);
    return app;
}
