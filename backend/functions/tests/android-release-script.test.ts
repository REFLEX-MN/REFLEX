import { execFile } from "node:child_process";
import { copyFile, mkdir, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { createServer } from "node:http";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { promisify } from "node:util";
import { expect, it } from "vitest";

const runFile = promisify(execFile);
const scriptPath = resolve(__dirname, "../../../scripts/build-android-release.sh");
const fingerprint = Array.from({ length: 32 }, () => "AB").join(":");

it.each([
    { route: "/valid", reachesBuild: true, expectedError: "" },
    { route: "/redirect", reachesBuild: false, expectedError: "returned 302" },
    { route: "/wrong-certificate", reachesBuild: false, expectedError: "does not match" },
    { route: "/wrong-content-type", reachesBuild: false, expectedError: "application/json" },
    { route: "/disconnect", reachesBuild: false, expectedError: "could not be fetched" },
])("checks App Links before building: $route", async ({ route, reachesBuild, expectedError }) => {
    const directory = await mkdtemp(join(tmpdir(), "reflex-release-script-"));
    const requests: Array<string | undefined> = [];
    const server = createServer((request, response) => {
        requests.push(request.url);
        if (request.url === "/disconnect") {
            request.socket.destroy();
            return;
        }
        response.writeHead(request.url === "/redirect" ? 302 : 200, {
            "content-type": request.url === "/wrong-content-type" ? "text/plain" : "application/json",
            location: "/valid",
        });
        response.end(JSON.stringify([{
            relation: ["delegate_permission/common.handle_all_urls"],
            target: {
                namespace: "android_app",
                package_name: "mn.reflex",
                sha256_cert_fingerprints: [request.url === "/wrong-certificate" ? "wrong" : fingerprint],
            },
        }]));
    });
    try {
        await mkdir(join(directory, "scripts"));
        await mkdir(join(directory, "clients/android/app"), { recursive: true });
        await copyFile(scriptPath, join(directory, "scripts/build-android-release.sh"));
        await writeFile(join(directory, "clients/android/app/google-services.json"), "{}");
        await writeFile(join(directory, "test.keystore"), "fixture, not a signing key");
        await writeFile(join(directory, ".curlrc"), "location\n");
        await writeFile(join(directory, "clients/android/gradlew"),
            '#!/bin/sh\nprintf "%s\\n" "$*" > build-request.txt\nexit 73\n', { mode: 0o700 });
        await new Promise<void>((resolve, reject) => {
            server.once("error", reject);
            server.listen(0, "127.0.0.1", resolve);
        });
        const address = server.address();
        if (!address || typeof address === "string") throw new Error("Expected a loopback HTTP listener");
        const result = await runFile("/bin/sh", [join(directory, "scripts/build-android-release.sh")], {
            env: {
                PATH: `${resolve(process.execPath, "..")}:${process.env.PATH ?? "/usr/bin:/bin"}`,
                HOME: directory,
                TMPDIR: directory,
                NO_PROXY: "127.0.0.1",
                REFLEX_UPLOAD_STORE_FILE: join(directory, "test.keystore"),
                REFLEX_UPLOAD_STORE_PASSWORD: "fixture",
                REFLEX_UPLOAD_KEY_ALIAS: "fixture",
                REFLEX_UPLOAD_KEY_PASSWORD: "fixture",
                REFLEX_RELEASE_VERSION_CODE: "1",
                REFLEX_RELEASE_VERSION_NAME: "1.0.0",
                REFLEX_BACKEND_BASE_URL: "http://127.0.0.1:1",
                REFLEX_ANDROID_APP_LINK_SHA256: fingerprint,
                REFLEX_REQUIRE_APP_LINKS: "1",
                REFLEX_ASSETLINKS_URL: `http://127.0.0.1:${address.port}${route}`,
            },
            timeout: 5000,
        }).then(
            () => ({ code: 0, stderr: "" }),
            (error: unknown) => {
                if (!(error instanceof Error) || !("code" in error) || !("stderr" in error)) throw error;
                return { code: error.code, stderr: String(error.stderr) };
            },
        );
        expect(requests).toEqual([route]);
        expect(result.code).toBe(reachesBuild ? 73 : 1);
        if (reachesBuild) {
            expect(await readFile(join(directory, "clients/android/build-request.txt"), "utf8"))
                .toBe("checkReleaseLocal\n");
        } else {
            expect(result.stderr).toContain(expectedError);
            await expect(readFile(join(directory, "clients/android/build-request.txt"))).rejects.toThrow();
        }
    } finally {
        server.closeAllConnections();
        await new Promise<void>((resolve) => server.close(() => resolve()));
        await rm(directory, { recursive: true, force: true });
    }
}, 10000);
