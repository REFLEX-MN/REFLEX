// The full shop list the apps ask for (iOS and Android both send limit=500).
export const CATALOG_WARM_PRODUCTS_PATH = "/v1/catalog/products?limit=500";

// Sent by the five-minute `warmCatalogProducts` job. `api` then waits for a
// stale product list to finish reloading inside the request, while CPU is
// still allocated, instead of answering with the old list and leaving the
// reload to stall once Cloud Run throttles CPU between requests.
// It needs no secret: waiting joins the one reload the cache already allows,
// so a caller can't use it to cause extra Firestore reads.
export const CATALOG_WARM_HEADER = "x-reflex-warm";

// Allow 30 seconds of drift between five-minute refreshes. The timer starts
// when the read finishes. Admin edits clear this instance's list immediately.
export const CATALOG_PRODUCTS_FRESH_MS = 4.5 * 60_000;
