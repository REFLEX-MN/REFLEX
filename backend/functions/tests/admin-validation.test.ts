import { afterAll, beforeAll, describe, expect, it } from "vitest";
import type { FastifyInstance } from "fastify";
import { buildApp } from "../src/app";

describe("admin route validation", () => {
    let app: FastifyInstance;

    beforeAll(async () => {
        app = await buildApp({ skipBootstrapping: true });
        await app.ready();
    });

    afterAll(async () => {
        await app.close();
    });

    it("authenticates admin feedback requests before validating query limits", async () => {
        const response = await app.inject({
            method: "GET",
            url: "/v1/admin/feedback?limit=500",
        });

        expect(response.statusCode).toBe(401);
        expect(response.json()).toMatchObject({
            code: "unauthorized",
        });
    });

    it("authenticates protected routes before parsing unsupported request bodies", async () => {
        const response = await app.inject({
            method: "POST",
            url: "/v1/orders/order_1/archive",
            headers: {
                "content-type": "text/plain",
            },
            payload: "not-json",
        });

        expect(response.statusCode).toBe(401);
        expect(response.json()).toMatchObject({
            code: "unauthorized",
        });
    });
});
