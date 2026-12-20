import { onRequest } from "firebase-functions/v2/https";
import { onSchedule } from "firebase-functions/v2/scheduler";
import * as logger from "firebase-functions/logger";
import { functionSecrets, getSalesSheetId, REGION } from "./config";
import { buildApp } from "./app";
import { storage } from "./firebase";
import { CATALOG_WARM_HEADER, CATALOG_WARM_PRODUCTS_PATH } from "./lib/catalog-warm";
import { IMAGE_CDN_CACHE_CONTROL, parseImageCdnPath, renderImageCdnVariant } from "./lib/image-cdn";
import { maybeCompressResponse, normalizeHeaders, requestPayload } from "./http-proxy";
import { withJobLease } from "./lib/job-lock";
import { syncSalesSheet } from "./lib/sales-sheet";
import {
    reconcilePendingPayments,
    endExpiredSales,
    refreshCatalogHomeSnapshot,
    retryFailedBoxfoxDeliveries,
    syncBoxfoxDeliveryStatuses,
    syncBoxfoxMetadataJob,
} from "./routes";

const secrets = Object.values(functionSecrets);
let appPromise: ReturnType<typeof buildApp> | null = null;

function projectId() {
    if (process.env.GCLOUD_PROJECT) return process.env.GCLOUD_PROJECT;
    if (process.env.GCP_PROJECT) return process.env.GCP_PROJECT;
    try {
        const config = JSON.parse(process.env.FIREBASE_CONFIG || "{}") as { projectId?: string };
        if (config.projectId) return config.projectId;
    } catch {
        // Ignore malformed runtime config and fall back below.
    }
    return "demo-reflex-release-qa";
}

function getAppPromise() {
    if (!appPromise) {
        appPromise = buildApp();
    }
    return appPromise;
}

export const api = onRequest({
    region: REGION,
    cors: true,
    secrets,
    // Bumped from the default 256MiB: the catalog endpoints fan out across all
    // products, load each one's image metadata from Cloud Storage, and pull in
    // sharp for image processing. The default OOM-killed the function under
    // real catalog sizes.
    memory: "1GiB",
    timeoutSeconds: 60,
    concurrency: 40,
    // No always-on instance: it was the biggest line on the bill ($14.46 of
    // $33.50 in Oct 2026). The every-minute `warmCatalogProducts` ping keeps
    // an instance warm instead, so home / shop screens still skip the 3-5s
    // cold start. Set explicitly so a deploy resets the old value of 1.
    minInstances: 0,
    maxInstances: 10,
}, async (request, response) => {
    const app = await getAppPromise();
    await app.ready();
    const result = await (app.inject({
        method: request.method as never,
        url: request.originalUrl || request.url,
        headers: normalizeHeaders(
            request.headers as Record<string, unknown>,
            request.originalUrl || request.url,
            request.protocol,
        ),
        payload: requestPayload({
            method: request.method,
            rawBody: request.rawBody,
            body: request.body,
            headers: request.headers as Record<string, unknown>,
        }),
        remoteAddress: request.ip,
    }) as Promise<{
        statusCode: number;
        headers: Record<string, string | string[] | undefined>;
        body: string;
    }>);

    const { body, headers } = await maybeCompressResponse({
        acceptEncoding: request.headers["accept-encoding"],
        headers: result.headers,
        body: result.body,
    });

    response.status(result.statusCode);
    for (const [key, value] of Object.entries(headers)) {
        if (value == null) continue;
        response.setHeader(key, value as string | string[]);
    }
    response.send(body);
});

// Backup for missed QPay webhooks: the webhook and the app's own status
// polling (which asks QPay) mark most payments. Every 5 minutes (was 1) to
// cut its CPU bill.
export const reconcileQPayPayments = onSchedule(
    {
        region: REGION,
        schedule: "every 5 minutes",
        timeZone: "Asia/Ulaanbaatar",
        secrets,
    },
    async () => {
        await withJobLease("reconcile_qpay_payments", 4 * 60_000, reconcilePendingPayments);
    },
);

export const syncBoxfoxGeoMetadata = onSchedule(
    {
        region: REGION,
        schedule: "every day 03:00",
        timeZone: "Asia/Ulaanbaatar",
        secrets,
    },
    async () => {
        await withJobLease("sync_boxfox_geo_metadata", 10 * 60_000, syncBoxfoxMetadataJob);
    },
);

export const syncBoxfoxStatuses = onSchedule(
    {
        region: REGION,
        schedule: "every 10 minutes",
        timeZone: "Asia/Ulaanbaatar",
        secrets,
    },
    async () => {
        await withJobLease("sync_boxfox_statuses", 9 * 60_000, syncBoxfoxDeliveryStatuses);
    },
);

// Every 5 minutes (was 1): a failed delivery request waits a few minutes
// longer before its retry, which saves most of this job's CPU bill.
export const retryBoxfoxDeliveries = onSchedule(
    {
        region: REGION,
        schedule: "every 5 minutes",
        timeZone: "Asia/Ulaanbaatar",
        secrets,
    },
    async () => {
        await withJobLease("retry_boxfox_deliveries", 4 * 60_000, retryFailedBoxfoxDeliveries);
    },
);

// Also ends timed sales first (secrets: it writes the Algolia records), so
// the refreshed home snapshot already drops them.
export const warmCatalogHome = onSchedule(
    {
        region: REGION,
        schedule: "every 5 minutes",
        timeZone: "Asia/Ulaanbaatar",
        secrets,
    },
    async () => {
        await withJobLease("warm_catalog_home", 4 * 60_000, async () => {
            await endExpiredSales().catch((error) => logger.error("catalog.sale_end.failed", { error }));
            await refreshCatalogHomeSnapshot();
        });
    },
);

// Nightly sales export to Google Sheets (lib/sales-sheet.ts). Off until
// SALES_SHEET_ID is set. No secrets: it signs in as the function's own
// service account.
export const syncSalesSheetNightly = onSchedule(
    {
        region: REGION,
        schedule: "every day 04:00",
        timeZone: "Asia/Ulaanbaatar",
    },
    async () => {
        const spreadsheetId = getSalesSheetId();
        if (!spreadsheetId) {
            logger.info("sales_sheet.skipped_not_configured");
            return;
        }
        await withJobLease("sync_sales_sheet", 9 * 60_000, async () => {
            const result = await syncSalesSheet(spreadsheetId);
            logger.info("sales_sheet.synced", result);
        });
    },
);

export const warmCatalogProducts = onSchedule(
    {
        region: REGION,
        schedule: "every 1 minutes",
        timeZone: "Asia/Ulaanbaatar",
    },
    async () => {
        const url = `https://${REGION}-${projectId()}.cloudfunctions.net/api${CATALOG_WARM_PRODUCTS_PATH}`;
        const response = await fetch(url, {
            headers: {
                "User-Agent": "reflex-catalog-products-warmer",
                [CATALOG_WARM_HEADER]: "1",
            },
        });
        if (!response.ok) {
            logger.warn("catalog.products.warm_failed", {
                status: response.status,
            });
        }
        await response.arrayBuffer();
    },
);

// Photo CDN origin. Firebase Hosting rewrites /img/** here and keeps each
// response at the edge for a year, so this runs about once per photo size per
// CDN location. Misses get a short cache so a later upload can still appear.
export const img = onRequest({
    region: REGION,
    memory: "1GiB",
    timeoutSeconds: 30,
    // Decoding a 20 MP original takes ~80 MB, so keep a few renders per
    // instance. The CDN answers repeats, so this runs rarely.
    concurrency: 4,
    maxInstances: 5,
}, async (request, response) => {
    const target = request.method === "GET" || request.method === "HEAD"
        ? parseImageCdnPath(request.path)
        : null;
    if (!target) {
        response.set("Cache-Control", "public, max-age=300, s-maxage=300");
        response.status(404).send("Not found");
        return;
    }

    let source: Buffer;
    try {
        [source] = await storage.bucket().file(target.objectPath).download();
    } catch (error) {
        const missing = (error as { code?: unknown }).code === 404;
        if (!missing) {
            logger.error("image_cdn.download_failed", { objectPath: target.objectPath, error });
        }
        response.set("Cache-Control", missing ? "public, max-age=300, s-maxage=300" : "no-store");
        response.status(missing ? 404 : 502).send(missing ? "Not found" : "Upstream error");
        return;
    }

    let body: Buffer;
    try {
        body = await renderImageCdnVariant(source, target.width);
    } catch (error) {
        logger.warn("image_cdn.render_failed", { objectPath: target.objectPath, error });
        response.set("Cache-Control", "public, max-age=300, s-maxage=300");
        response.status(415).send("Unsupported image");
        return;
    }

    response.set("Content-Type", "image/webp");
    response.set("Cache-Control", IMAGE_CDN_CACHE_CONTROL);
    response.send(body);
});
