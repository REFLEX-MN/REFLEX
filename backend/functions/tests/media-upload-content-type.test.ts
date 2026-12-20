import { afterAll, beforeAll, describe, expect, it } from "vitest";
import type { FastifyInstance } from "fastify";
import { buildApp } from "../src/app";

describe("media upload content type parsing", () => {
    let app: FastifyInstance;

    beforeAll(async () => {
        app = await buildApp({ skipBootstrapping: true });
        await app.ready();
    });

    afterAll(async () => {
        await app.close();
    });

    it("does not reject video uploads at parser layer", async () => {
        const response = await app.inject({
            method: "PUT",
            url: "/v1/admin/media/upload?objectPath=products/test.mp4&contentType=video/mp4",
            headers: {
                "content-type": "video/mp4",
            },
            payload: Buffer.from([0x00, 0x01, 0x02, 0x03]),
        });

        expect(response.statusCode).not.toBe(415);
        expect(response.json()).not.toMatchObject({
            code: "FST_ERR_CTP_INVALID_MEDIA_TYPE",
        });
    });
});
