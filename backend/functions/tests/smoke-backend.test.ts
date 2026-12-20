import { execFile } from "node:child_process";
import { createServer } from "node:http";
import { resolve } from "node:path";
import { promisify } from "node:util";
import { expect, it } from "vitest";

const runFile = promisify(execFile);
const scriptPath = resolve(__dirname, "../../../scripts/smoke-backend.mjs");

it.each(["local-app-check", ""])("preserves smoke credentials with App Check token %j", async (appCheckToken) => {
    const requests: Array<{
        path: string | undefined;
        authorization: string | undefined;
        appCheck: string | string[] | undefined;
    }> = [];
    const server = createServer((request, response) => {
        requests.push({
            path: request.url,
            authorization: request.headers.authorization,
            appCheck: request.headers["x-firebase-appcheck"],
        });
        const rejected = appCheckToken && request.url?.startsWith("/v1/")
            && request.headers["x-firebase-appcheck"] !== appCheckToken;
        response.writeHead(rejected ? 401 : 200, { "content-type": "application/json" });
        response.end(JSON.stringify(rejected ? { error: "app_check_required" } : { ok: true }));
    });
    await new Promise<void>((resolve, reject) => {
        server.once("error", reject);
        server.listen(0, "127.0.0.1", resolve);
    });
    try {
        const address = server.address();
        if (!address || typeof address === "string") throw new Error("Expected a loopback HTTP listener");
        await runFile(process.execPath, [scriptPath], {
            env: {
                ...process.env,
                BACKEND_BASE_URL: `http://127.0.0.1:${address.port}`,
                SMOKE_APP_CHECK_TOKEN: appCheckToken,
                SMOKE_USER_BEARER_TOKEN: "local-user",
                SMOKE_ADMIN_BEARER_TOKEN: "local-admin",
            },
            timeout: 5000,
            maxBuffer: 128 * 1024,
        });
        expect(requests).toEqual([
            { path: "/healthz", authorization: undefined, appCheck: undefined },
            ...(appCheckToken ? [{ path: "/v1/delivery/metadata/boxfox", authorization: undefined, appCheck: appCheckToken }] : []),
            { path: "/v1/search/config", authorization: "Bearer local-user", appCheck: appCheckToken || undefined },
            { path: "/v1/admin/dashboard", authorization: "Bearer local-admin", appCheck: appCheckToken || undefined },
            { path: "/v1/admin/app-config/mobile", authorization: "Bearer local-admin", appCheck: appCheckToken || undefined },
        ]);
    } finally {
        server.closeAllConnections();
        await new Promise<void>((resolve, reject) => server.close((error) => error ? reject(error) : resolve()));
    }
}, 10000);
