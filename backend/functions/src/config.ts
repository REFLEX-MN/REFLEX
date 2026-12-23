import { defineSecret } from "firebase-functions/params";

export const REGION = "asia-east2";
export const ADMIN_IOS_APP_ID = "org.example.REFLEXAdmin";
export const CUSTOMER_IOS_APP_ID = "org.example.REFLEX";
export const DEFAULT_DELIVERY_FEE = 6000;
export const PAYMENT_EXPIRY_MINUTES = 15;
export const MAX_BOXFOX_DELIVERY_ATTEMPTS = 5;

export const functionSecrets = {
    qpayUsername: defineSecret("QPAY_USERNAME"),
    qpayPassword: defineSecret("QPAY_PASSWORD"),
    qpayInvoiceCode: defineSecret("QPAY_INVOICE_CODE"),
    boxfoxUsername: defineSecret("BOXFOX_USERNAME"),
    boxfoxPassword: defineSecret("BOXFOX_PASSWORD"),
    algoliaAppId: defineSecret("ALGOLIA_APP_ID"),
    algoliaSearchApiKey: defineSecret("ALGOLIA_SEARCH_API_KEY"),
    algoliaAdminApiKey: defineSecret("ALGOLIA_ADMIN_API_KEY"),
    qpayWebhookSecret: defineSecret("QPAY_WEBHOOK_SECRET"),
    boxfoxWebhookSecret: defineSecret("BOXFOX_WEBHOOK_SECRET"),
} as const;

function asString(value: string | undefined, fallback = ""): string {
    return value?.trim() || fallback;
}

function isSecretResourcePath(value: string): boolean {
    return /^projects\/[^/]+\/secrets\/[^/]+(?:\/versions\/[^/]+)?$/.test(value);
}

function asBoolean(value: string | undefined, fallback = false): boolean {
    if (!value) return fallback;
    const normalized = value.trim().toLowerCase();
    if (["true", "1", "yes", "on"].includes(normalized)) return true;
    if (["false", "0", "no", "off"].includes(normalized)) return false;
    return fallback;
}

function secretValue(secret: { value(): string }, fallback = "") {
    try {
        const value = asString(secret.value(), fallback);
        return isSecretResourcePath(value) ? fallback : value;
    } catch {
        return fallback;
    }
}

function envOrSecret(envKeys: string | string[], secret?: { value(): string }, fallback = "") {
    const keys = Array.isArray(envKeys) ? envKeys : [envKeys];
    for (const envKey of keys) {
        const envValue = asString(process.env[envKey], "");
        if (envValue) return envValue;
    }
    if (secret) {
        return secretValue(secret, fallback);
    }
    return fallback;
}

export function getSearchIndexName() {
    return asString(process.env.ALGOLIA_INDEX_NAME, "products");
}

export function getAppConfigDefaults() {
    return {
        algoliaAppId: envOrSecret("ALGOLIA_APP_ID", functionSecrets.algoliaAppId),
        algoliaSearchApiKey: envOrSecret(
            "ALGOLIA_SEARCH_API_KEY",
            functionSecrets.algoliaSearchApiKey,
        ),
        minimumAppVersion: asString(process.env.MINIMUM_APP_VERSION, "1.0.0"),
        latestAppVersion: asString(process.env.LATEST_APP_VERSION, "1.0.0"),
        forceUpdate: asBoolean(process.env.FORCE_UPDATE, false),
    };
}

export function getQPayConfig() {
    return {
        baseUrl: asString(process.env.QPAY_BASE_URL, "https://qpay.example.invalid/v2").replace(/\/+$/, ""),
        username: envOrSecret("QPAY_USERNAME", functionSecrets.qpayUsername),
        password: envOrSecret("QPAY_PASSWORD", functionSecrets.qpayPassword),
        invoiceCode: envOrSecret("QPAY_INVOICE_CODE", functionSecrets.qpayInvoiceCode),
    };
}

export function getBoxfoxConfig() {
    const username = envOrSecret("BOXFOX_USERNAME", functionSecrets.boxfoxUsername);
    const password = envOrSecret("BOXFOX_PASSWORD", functionSecrets.boxfoxPassword);
    const explicitEnabled = process.env.BOXFOX_ENABLED;
    return {
        enabled: explicitEnabled == null
            ? Boolean(username && password)
            : asBoolean(explicitEnabled, false),
        baseUrl: asString(process.env.BOXFOX_BASE_URL, "https://boxfox.example.invalid/api/v1").replace(/\/+$/, ""),
        useV3: process.env.BOXFOX_API_VERSION === "3",
        storeId: asString(process.env.BOXFOX_STORE_ID),
        username,
        password,
    };
}

export function getAlgoliaConfig() {
    return {
        appId: envOrSecret("ALGOLIA_APP_ID", functionSecrets.algoliaAppId),
        // Admin key must never fall back to a hard-coded value.
        adminApiKey: envOrSecret(["ALGOLIA_ADMIN_API_KEY", "ALGOLIA_ADMIN_KEY"], functionSecrets.algoliaAdminApiKey),
        searchApiKey: envOrSecret(
            "ALGOLIA_SEARCH_API_KEY",
            functionSecrets.algoliaSearchApiKey,
        ),
        indexName: getSearchIndexName(),
    };
}

export function getMediaBucket() {
    return asString(process.env.MEDIA_BUCKET);
}

export function getBootstrapAdminPhones() {
    const configured = asString(process.env.BOOTSTRAP_ADMIN_PHONES, "");
    return configured
        .split(",")
        .map((value) => value.trim())
        .filter(Boolean);
}

export function getBootstrapStaffPhones() {
    const configured = asString(process.env.BOOTSTRAP_STAFF_PHONES, "");
    return configured
        .split(",")
        .map((value) => value.trim())
        .filter(Boolean);
}

// Google Sheet the nightly sales export writes to (the id from its URL).
// Empty turns the export off. The sheet must be shared, as an editor, with
// the Cloud Functions service account.
export function getSalesSheetId() {
    return asString(process.env.SALES_SHEET_ID);
}

export function getQPayWebhookSecret() {
    return envOrSecret("QPAY_WEBHOOK_SECRET", functionSecrets.qpayWebhookSecret);
}

export function getBoxfoxWebhookSecret() {
    return envOrSecret("BOXFOX_WEBHOOK_SECRET", functionSecrets.boxfoxWebhookSecret);
}

export function isCustomerAppCheckEnforced() {
    return asBoolean(process.env.APP_CHECK_ENFORCED, process.env.NODE_ENV !== "test");
}

/**
 * Origin for public catalog photo links (Firebase Hosting, which rewrites
 * /img/** to the `img` function). Empty turns the CDN rewrite off: tests and
 * the local emulator have no Hosting in front of them.
 */
export function getImageCdnBaseUrl() {
    const configured = asString(process.env.IMAGE_CDN_BASE_URL);
    if (configured) return configured.replace(/\/+$/, "");
    if (process.env.NODE_ENV === "test" || process.env.FUNCTIONS_EMULATOR === "true") return "";
    const projectId = asString(process.env.GCLOUD_PROJECT);
    return projectId ? `https://${projectId}.web.app` : "";
}
