import { afterAll, beforeAll, describe, expect, it } from "vitest";
import type { FastifyInstance } from "fastify";
import { buildApp } from "../src/app";

describe("OpenAPI contract", () => {
    let app: FastifyInstance;

    beforeAll(async () => {
        app = await buildApp({ skipBootstrapping: true });
        await app.ready();
    });

    afterAll(async () => {
        await app.close();
    });

    it("exposes the required customer, admin, and webhook endpoints", () => {
        const document = (app as FastifyInstance & { swagger(): { paths?: Record<string, unknown> } }).swagger();
        const paths = document.paths || {};

        expect(paths["/v1/session/bootstrap"]).toBeDefined();
        expect(paths["/v1/admin/session"]).toBeDefined();
        expect(paths["/v1/orders/checkout/qpay"]).toBeDefined();
        expect(paths["/v1/notifications/installations"]).toBeDefined();
        expect(paths["/v1/admin/products"]).toBeDefined();
        expect(paths["/v1/admin/app-config/mobile"]).toBeDefined();
        expect(paths["/v1/admin/feedback"]).toBeDefined();
        expect(paths["/v1/admin/audit-logs"]).toBeDefined();
        expect(paths["/v1/admin/notifications/send"]).toBeDefined();
        expect(paths["/v1/admin/media"]).toBeDefined();
        expect(paths["/v1/admin/orders/{orderId}/status"] || paths["/v1/admin/orders/:orderId/status"]).toBeDefined();
        expect(paths["/v1/admin/orders/{orderId}/refund-request"] || paths["/v1/admin/orders/:orderId/refund-request"]).toBeDefined();
        expect(paths["/v1/admin/maintenance/find-duplicate-products"]).toBeDefined();
        expect(paths["/v1/admin/maintenance/delete-duplicate-products"]).toBeDefined();
        expect(paths["/v1/admin/maintenance/seed"]).toBeDefined();
        expect(paths["/v1/webhooks/qpay"]).toBeDefined();
        expect(paths["/v1/webhooks/boxfox"]).toBeDefined();
    });
});
