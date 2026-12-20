#!/usr/bin/env node

function env(name, fallback = "") {
    const value = process.env[name];
    return typeof value === "string" && value.trim().length > 0 ? value.trim() : fallback;
}

function buildHeaders(token, appCheckToken = "") {
    const headers = {
        Accept: "application/json",
    };

    if (token) {
        headers.Authorization = `Bearer ${token}`;
    }
    if (appCheckToken) {
        headers["x-firebase-appcheck"] = appCheckToken;
    }

    return headers;
}

async function expectJson(url, options = {}) {
    const response = await fetch(url, options);
    const body = await response.text();

    if (!response.ok) {
        throw new Error(`${options.method || "GET"} ${url} failed: ${response.status} ${body}`);
    }

    return body ? JSON.parse(body) : null;
}

async function main() {
    const baseUrl = env("BACKEND_BASE_URL").replace(/\/+$/, "");
    if (!baseUrl) {
        throw new Error("BACKEND_BASE_URL is required.");
    }

    const appCheckToken = env("SMOKE_APP_CHECK_TOKEN");
    const userToken = env("SMOKE_USER_BEARER_TOKEN");
    const adminToken = env("SMOKE_ADMIN_BEARER_TOKEN");

    await expectJson(`${baseUrl}/healthz`);

    if (appCheckToken) {
        await expectJson(`${baseUrl}/v1/delivery/metadata/boxfox`, {
            headers: buildHeaders("", appCheckToken),
        });
    }

    if (userToken) {
        await expectJson(`${baseUrl}/v1/search/config`, {
            headers: buildHeaders(userToken, appCheckToken),
        });
    }

    if (adminToken) {
        await expectJson(`${baseUrl}/v1/admin/dashboard`, {
            headers: buildHeaders(adminToken, appCheckToken),
        });
        await expectJson(`${baseUrl}/v1/admin/app-config/mobile`, {
            headers: buildHeaders(adminToken, appCheckToken),
        });
    }

    console.log(`Smoke checks passed for ${baseUrl}.`);
}

main().catch((error) => {
    console.error(error instanceof Error ? error.message : String(error));
    process.exit(1);
});
