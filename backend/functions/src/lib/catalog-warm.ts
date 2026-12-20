// The full shop list the apps ask for (iOS and Android both send limit=500).
export const CATALOG_WARM_PRODUCTS_PATH = "/v1/catalog/products?limit=500";

// Sent by the every-minute `warmCatalogProducts` job. `api` then waits for a
// stale product list to finish reloading inside the request, while CPU is
// still allocated, instead of answering with the old list and leaving the
// reload to stall once Cloud Run throttles CPU between requests.
// It needs no secret: waiting joins the one reload the cache already allows,
// so a caller can't use it to cause extra Firestore reads.
export const CATALOG_WARM_HEADER = "x-reflex-warm";

// How long the product list counts as fresh. The warmer pings every minute,
// so 4 pings in 5 are memory hits and the 5th reloads the list (one read per
// product). A bit under 5 minutes, because freshness starts when a slow load
// finishes. Admin product edits clear the cache on the instance that handled
// them.
export const CATALOG_PRODUCTS_FRESH_MS = 4.5 * 60_000;
