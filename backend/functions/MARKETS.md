# REFLEX direct marketplace catalog

This catalog works with seller snapshots for Taobao, Tmall, 1688, Pinduoduo, Alibaba.com, JD, Douyin and AliExpress. REFLEX owns the index, comparisons, translations and refresh jobs. No marketplace developer accounts, aggregator tokens or purchasing balance are needed for a seller-provided file.

## Staff workflow

1. In an isolated deployment set `DIRECT_CATALOG_ENABLED=true` for function discovery and runtime. The backend needs its existing Firestore, media bucket, authentication, App Check, Khan Bank rates and public catalog search configuration. Keep the existing default-deny Firestore rules for `marketLeads`, `marketOffers` and `marketSources`.
2. In REFLEX Admin for iOS, open a new product, switch on **Нийлүүлэгчээс оруулах**. An administrator can load a seller JSON file. Staff can search, compare and create drafts. Search with a blank query for recent changes. Select the photo icon to search indexed images.
3. Pick an available single-unit listing, enter cargo and markup per unit in MNT, and enter the preorder delivery window. Check the translated text, color photos, SKU sizes, category, rights and selling price before publishing. A listing becomes one draft per color. The first opens in the editor and the rest appear in the product list.
4. Customers see the usual REFLEX product and preorder estimate. Only approved REFLEX fields and rehosted images are published. Supplier purchasing remains manual.
5. Keep supplying new observations. New observations refresh published products and the 15-minute rotation provides a fallback. Stock expires an hour after the source observation. Replaying a file does not extend that window. A manual file alone cannot sustain unattended stock updates.

## Public search for four marketplaces

To enable the four tested public sources on an isolated backend, set the following values at function discovery and runtime. Leave signed API switches off unless you have separate provider approval.

```dotenv
DIRECT_CATALOG_ENABLED=true
MARKET_PUBLIC_SEARCH=true
MARKET_PUBLIC_SOURCES=taobao,tmall,alibaba,aliexpress
```

In the iOS Admin catalog, select **Бүгд**, turn on **Нээлттэй сайтаас давхар хайх** and search for `малгайтай цамц`. Expand each source to review and save links. Turn off live search to look them up again. The optional comma-separated list limits outbound public lookups, including pasted links. Omitting the list retains the previous all-market behavior. An empty list disables public lookups. Signed APIs and the local seller index are independent.

- Taobao and Tmall share one [Taobao World results page](https://world.taobao.com/product/hoodie.htm) for supported keywords. Up to eight distinct item pages are checked in pairs within a shared 10-second deadline. Only products with matching page and listing IDs, explicit marketplace type and no area restriction qualify. Some searches can return only one market or no matches.
- Alibaba.com uses its [public wholesale directory](https://www.alibaba.com/wholesale/hoodie.html) for simple English keywords. AliExpress uses public wholesale search. The collector limits each to 20 results. Unusual keywords may require the original search site in a browser.
- Public pages can change, require login or restrict access. A result is a private lead. Verified seller data is required for inventory and publication. Public discovery does not require affiliate enrollment and does not confer API permissions.

Concurrent searches for the same Taobao World page share one request sequence per backend process. After a verification, login, access denial or rate limit response, that process pauses World keyword lookups for both markets for five minutes. Other instances have independent timers. Saved links remain searchable. Alibaba and AliExpress cards must match all localized query words in their titles, which can exclude relevant items with incomplete titles.

## Bulk discovery and private search

Staff can save up to 200 reviewed listing links per file without creating inventory. In Chrome, load the unpacked extension from `clients/market-capture/build` after running `clients/market-capture/build.sh`. Open a marketplace results page, wait until product cards appear, and click the extension. It reads rendered links on that tab only. Scroll to load more results before opening capture. Listings represented solely by script actions without a product URL are skipped.

1. Check the titles, use **View** to inspect a product, select the links to keep and click **Save selected links**. Stored links accumulate across pages and markets. Repeated listings are matched by market and ID. When the batch fills, export and clear it before starting another.
2. Use **Export saved links** to download `reflex-links.json`. Import that file from the REFLEX catalog section of the iOS Admin product form. Staff and admins can import discovery files. Seller snapshots that set price and stock still require the admin role.
3. Alternatively, enable the public search toggle in REFLEX Admin, open a marketplace section and tap **Бүх холбоосыг хадгалах** to save that section. Only selected batches are persisted. Public lookups have a limit of 20 listings per market per query.
4. Leave the public toggle off and search again, or clear the query to see recently saved links under **Хадгалсан холбоосууд**. The app still requires a connection to the REFLEX backend. A saved lead can be opened on its original site. It cannot be published or used to set prices or inventory. A verified seller snapshot for the same market and ID supersedes the saved link.

The public collector follows at most two HTTPS redirects on known search paths, including Tmall to Taobao. Product pages, photo downloads and signed feed requests reject redirects. The collector reports verification, login, rate limits, blocked redirects and pages requiring a browser separately. It never forwards cookies. The live probe retries network failures, ordinary empty results and HTTP errors once and stops at sign-in or verification prompts.

The private index retains selected links, titles and optional approved image URLs. Protect exported files like supplier data. Seller, stock, price, rating, trend and photo filters apply only to offers. Discovery records support keyword, market and canonical URL search.

## Making a file from a product page

Run `clients/market-capture/build.sh` at the repository root after installing workspace dependencies. Load the resulting `clients/market-capture/build` folder as an unpacked Chromium extension. It reads only the selected tab when invoked and does not request cookies or background access. Open a supported full desktop product URL, or the supported Pinduoduo or Douyin mobile product URL. Check the detected title and photo URLs. Remove unrelated photos. Enter the actual seller, currency, minimum units and each verified variant. Price in the form is expressed in major units. Save and export the JSON for the Admin file importer. Clear saved data after transfer.

The extension stores the reviewed batch locally until cleared. It does not log in, solve verification challenges, or manufacture stock from page metadata. When a page omits inventory, request a feed from the seller. Only use approved data and media.

## Seller snapshot format

Use one full record per listing in each batch, up to 50 records and 900,000 bytes. Use the seller's observation time in Unix milliseconds. This example has placeholder data and a deliberately historical timestamp.

```json
{
  "offers": [{
    "link": "https://item.taobao.com/item.htm?id=123456",
    "title": "黑色连帽卫衣",
    "seller": "demo-shop",
    "currency": "CNY",
    "minimum": 1,
    "observedAt": 1760000000000,
    "images": ["https://img.alicdn.com/example.jpg"],
    "variants": [
      { "skuId": "9007199254740999", "label": "黑色 / M", "priceMinor": 3500, "stock": 8 }
    ]
  }]
}
```

- Give every SKU one supported size. Separate the color and size with a slash, such as `Black/M` or `黑色 / ONE`. Use `ONE` for a one-size item.
- Use string IDs and integer minor units in the file. For example, 3500 represents ¥35.00 or US$35.00 depending on currency. Use either CNY or USD and the actual single-unit price for a single-unit offer. Optional fields include description, category, cumulative sold units and a rating out of five.
- A market and product ID identify one listing. Seller and currency are fixed for that identity. Older and equal timestamps are ignored. Missing or renamed SKUs and a change to bulk-only quantities stop the affected stock. Omitted listings age out, so send explicit zeroes for immediate withdrawals.
- REFLEX uses the highest approved variant price per color, multiplies by the relevant Khan Bank selling rate, rounds up to whole MNT and adds the configured amounts. Public search prices never determine retail prices.
- For scheduled delivery, configure the Secret Manager secret `MARKET_FEEDS_JSON` as an array of up to 16 objects with `market`, `seller`, and `url`. Use a trusted operator-configured HTTPS URL per seller and market, with no redirects. Each endpoint returns the JSON format above. Enable `MARKET_FEEDS_ENABLED=true` at discovery and runtime. Polls retry a failed request once, isolate failures, and reject cross-seller or cross-market batches.
- `MARKET_PUBLIC_SEARCH=true` permits the optional staff toggle to send a keyword or fetch a canonical link on the selected public sites. Photos stay in REFLEX. The collector accepts server-rendered structured product data or matching links. Many sites return empty JavaScript shells, redirects or sign-in pages. Public leads are separate from seller records and cannot establish stock.

## Approved keyword APIs

These optional adapters run in the authenticated staff search route. They are disabled by default. Their request signatures and response handling have local fixture coverage. Each provider still needs an approved application and a successful signed live check. A working login or an HTTP 200 alone cannot establish access.

Store each credential as a separate JSON object in Secret Manager. Use string values for all fields. Every object contains `appKey` and `appSecret`. For Pinduoduo these correspond to the client ID and client secret. Keep credentials and signed URLs out of logs, source files and client apps.

| Market | Secret | Additional fields and access |
| --- | --- | --- |
| `aliexpress` | `ALIEXPRESS_AFFILIATE_JSON` | [Affiliate product query](https://developer.alibaba.com/docs/api.htm?apiId=45803), optional `trackingId` |
| `taobao`, `tmall` | `TAOBAO_AFFILIATE_JSON` | [Taobao Alliance material search](https://developer.alibaba.com/docs/api.htm?apiId=64759), required `adzoneId` from the approved placement |
| `1688` | `ALI1688_SEARCH_JSON` | [1688 Open Platform](https://open.1688.com/) cross-border keyword search, authorized `accessToken` |
| `pinduoduo` | `PDD_SEARCH_JSON` | [DDK goods search](https://open.pinduoduo.com/#/apidocument/port?id=27), optional `pid` and `accessToken` depending on the grant |
| `alibaba` | `ALIBABA_SELLER_JSON` | [International seller product list](https://developer.alibaba.com/docs/api.htm?apiId=25438), `accessToken` is the authorizing seller's TOP session. Results are limited to that seller. |
| `jd` | `JD_UNION_JSON` | [JD Union](https://jos.jd.com/jdunion) goods query permission |
| `douyin` | `DOUYIN_SEARCH_JSON` | [Douyin selected alliance](https://op.jinritemai.com/docs/api-docs/61/1725?from=list), `accessToken` from an authorized partner |

1. Inject the corresponding secrets into the local process. Run the following from the repo root with Node 22. Limit the list to approved sources when testing individual accounts.

   ```sh
   MARKET_API_SOURCES=aliexpress,taobao,tmall,1688,pinduoduo,alibaba,jd,douyin \
     node_modules/.bin/tsx backend/functions/scripts/probe-market-apis.ts hoodie
   ```

2. The probe requests one page per selected market, retries a transport or HTTP error once and writes no records. It returns a nonzero exit code if any market fails to produce a usable lead. Check the credential fields for `configuration_required`, grants and expiry for `api_rejected`, and the response contract for `invalid_response`. Replace expired tokens manually. Provider-only identifiers without a usable listing link can yield `no_usable_links`. Never substitute a tracking token for a product ID.
3. Enable `DIRECT_CATALOG_ENABLED=true` and set `MARKET_API_SOURCES` to the comma-separated markets that passed, at discovery and runtime. Only the API function binds those secrets. A staff keyword search with `live: true` uses that source ahead of TaoWorld and public pages. A failed request does not switch providers. Pasted links use the independent public-page setting. Keep the APIs off for deployments lacking permission to use the data.

Results contain a canonical link, title and optional approved image. No affiliate pricing, stock, payout data or provider tokens are carried into the saved lead. Seller snapshots remain necessary for import and stock refresh. No adapter creates orders or requests payment.

## Taobao Global catalog access

The [company profile](https://open.taobao.global/profile) needs verification before applying for the TaoWorld cross-border supply category in the [App Console](https://open.taobao.global/app/index.htm#/app/create). Request the User Traffic Service permissions for [keyword search](https://open.taobao.global/doc/api.htm#/api?cid=21&path=/traffic/item/search&methodType=GET/POST) and [item details](https://open.taobao.global/doc/api.htm#/api?cid=21&path=/traffic/item/get&methodType=GET/POST). Obtain authorization from an eligible TaoWorld account. [TaoWorld's access rules](https://open.taobao.global/announcement/index.htm#/announcement/detail?id=137) tie activation to a paid order and limit the catalog and quota by procurement volume. This integration never creates or pays for orders.

Store one server-side Secret Manager value named `TAOBAO_GLOBAL_JSON` with string fields `appKey`, `appSecret` and `accessToken`. Keep it out of source files, clients and logs. Replace the token on expiry. With the same secret injected into the local environment, run `node_modules/.bin/tsx backend/functions/scripts/probe-taobao.ts hoodie` from the repository root. It searches once, then checks one matching product using the returned `mi_id` per the [ID changes](https://open.taobao.global/announcement/index.htm#/announcement/detail?id=150). Empty results cannot verify detail access. The probe writes no records.

After the probe succeeds, enable `DIRECT_CATALOG_ENABLED=true` and `TAOBAO_GLOBAL_ENABLED=true` at function discovery and runtime. Staff keyword searches with `live: true` and Taobao selected use the signed API. The HTTP function alone receives the secret. `MARKET_PUBLIC_SEARCH` remains an independent opt-in for public pages, including pasted links. A rejected API request never falls back to scraping. Only the title, canonical listing link and approved photo can become leads. Seller feeds still control inventory and pricing.

## API and limits

All routes use POST under `/v1/admin/markets/` with Firebase authentication and the application's App Check policy. Writes require an Idempotency-Key. Feed upload and image indexing require the admin role.

| Path | Body and result |
| --- | --- |
| leads | A leads array of 1–200 objects with link, title and optional image. Requires an Idempotency-Key. Returns updated and skipped counts. |
| feed | The snapshot batch returns updated and skipped counts |
| search | Optional q, markets, seller, live, image (base64), minRating, readyOnly, maxMinimum, currency, maxPriceMinor and sort. Sort by recent, new, sales, trend, rating or price. Price comparisons require a currency. |
| detail | A full link returns the seller snapshot, variants and up to 168 price, inventory and sales observations |
| index-images | An empty object starts a batch of up to 20 pending images. The scheduler also runs this job. |
| import | link, cargoMnt, markupMnt, preorder with etaMinDays and etaMaxDays, optional translate. Returns the first draft. |

The local glossary handles common Mongolian, Chinese and English apparel terms and preserves unfamiliar text. Category suggestions are for staff. Image search compares perceptual hashes with a banded index. It finds similar photos and cannot authenticate a brand or guarantee an identical product. Search evaluates up to 250 candidates and returns up to 50 results. A truncated flag signals when to narrow the query. Sales change uses the oldest and newest retained observations. It does not establish seller reliability. The fallback sync checks 40 published color records per rotation. Load-test before expanding catalog volume.

## Local checks

Before rolling out the backend, deploy the catalog indexes in `infra/firestore.indexes.json` and wait until they are ready. The emulator checks query results but does not enforce production composite indexes. Market filters run before the 250-candidate limit. Narrow broad searches when results are truncated.

From the repository root with Node 22, Firebase CLI and Java 21 available, run:

```sh
npm run lint --workspace @reflex/backend-functions
npm run build --workspace @reflex/backend-functions
npm run test --workspace @reflex/backend-functions
firebase emulators:exec --only firestore --config firebase.qa.json --project demo-reflex-markets \
  'GCLOUD_PROJECT=demo-reflex-markets npm run test --workspace @reflex/backend-functions -- tests/markets-emulator.test.ts tests/markets.test.ts tests/market-apis.test.ts tests/taobao-global.test.ts'
firebase emulators:exec --only firestore --config firebase.qa.json --project demo-reflex-markets \
  'GCLOUD_PROJECT=demo-reflex-markets node_modules/.bin/tsx backend/functions/scripts/test-market-load.ts'
clients/market-capture/build.sh
node clients/market-capture/test.mjs
node clients/market-capture/test-bulk.mjs
```

The load test uses 2,200 synthetic records and checks overlapping imports, out-of-order updates and multilingual searches across eight markets. For a separate read-only live sample, run `node_modules/.bin/tsx backend/functions/scripts/probe-market-quality.ts` once. It checks public links, title matches, sample photos and a nonsense query. It stops sampling blocked sources and exits with a failure if any source is blocked or never matches. Avoid repeating it while access is restricted.

The emulator test uses real local Firestore and simulated seller feeds, auth, rates, images, storage and storefront indexing. It exercises targeted and fallback refresh directly. The popup test uses a clean Chrome process with a simulated extension host. To probe public metadata without writing any records, run `node_modules/.bin/tsx backend/functions/scripts/probe-markets.ts` with a keyword or full product link. The bulk test runs the actual card extraction function against rendered fixtures for all eight markets. For a live check of all four public sources, deduplication, private Mongolian search and direct link lookup, run the following command with a fresh emulator. The test requires matches from every source. An optional output path after the script name writes an Admin-compatible JSON file and refuses to overwrite an existing file. The test never writes to production.

```sh
firebase emulators:exec --only firestore --config firebase.qa.json --project demo-reflex-markets \
  'GCLOUD_PROJECT=demo-reflex-markets node_modules/.bin/tsx backend/functions/scripts/test-market-discovery.ts'
```
