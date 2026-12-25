# REFLEX web

Use Node 22 and npm at the repository root.

```sh
npm ci
npm run web
```

An unconfigured checkout runs in demo mode. An existing `clients/web/.env.local` can connect the website to a real store. To force demo mode, use `VITE_STORE_MODE=demo npm run web`.

The demo uses eight sample products. Try a category or search for `Shell`, choose a size and check out. Sign in with a fictional eight-digit phone number and code `123456`. Choose pickup or enter a sample Ulaanbaatar address. **Туршилтаар төлөх** simulates payment. Open the order again to see its status advance over three minutes.

Demo data stays in browser storage. Anyone with access to that browser and the sample number can open a demo account. Use fictional information only. Clear site data to reset. Demo sign-in sends no SMS and checkout never calls a payment provider or courier.

## Admin web

Open `/admin` on the same web host. Existing staff and admin profiles also have a **Удирдлага** link in **Профайл**. Sign in with a permitted phone number. The app uses Firebase Auth, the allowlist bootstrap when the role claim is missing, and the backend admin session. Connected admin sign-in is held in memory separately from the storefront. Reloading or leaving the console requires another sign-in. The console locks after 15 minutes of inactivity.

- Orders open first. Search the latest 200 orders by number, phone or product. Use the refund filter to review paid cancellations. The next action depends on payment, pickup and preorder status. Only confirm **УБ-д хүлээж авсан** after the goods physically arrive. Cancelling a paid order does not settle its refund.
- Staff and admins can manage products, stock by size, categories and campaign banners. The first active banner in sort order linked to a product or category appears on the website. File selection uploads the image immediately in connected mode.
- Admins and staff granted sales access can record manual sales and see the latest 200. Only admins can void sales and open the dashboard. Its totals cover paid app and web orders. An unresolved sale stays in this tab’s session storage under the store and staff ID, including the note. Keep personal data out of notes. Use the retry action in the same tab before entering another sale.
- Deploy the matching API before enabling connected mode so the server checks order and catalog versions. Configure any additional exact browser origins in `ADMIN_WEB_ORIGINS` and Firebase Auth. Connected mode writes to the configured store. The host must serve the SPA for `/admin/*` and the API must accept authorized GET, POST, PUT and PATCH requests with the idempotency and App Check headers.

For a local walkthrough, run `VITE_STORE_MODE=demo npm run web` at the repository root and open `/admin`. Use `00000001` for admin or `00000002` for staff and enter `123456`. Other demo numbers have no admin access. Demo admin data is isolated by account in local storage, separate from the demo storefront. Use image links in demo mode. No real orders, stock, SMS or uploads are involved.

## Phone layout

At 600 CSS pixels and below the storefront uses the app’s five tabs. Category tabs filter Home in place. The first ten category photos open the corresponding Shop collections. The Shop search icon opens the full catalog, while the Search tab starts with recent searches and featured products. Search history stays in this browser and is scoped to the store and viewer.

Buy now and direct pickup check out only the selected variant. They leave the basket untouched. The selection travels in browser history, so sharing a direct checkout URL requires the recipient to choose their own variant. Wider screens retain the A3 layout.

## Verification

```sh
npm run build --workspace @reflex/web
npm test --workspace @reflex/web
PW_CHANNEL=chrome npm run e2e --workspace @reflex/web
```

The browser tests build a separate demo and use port 5199 on loopback. With Playwright Chromium installed, omit PW_CHANNEL. The browser journeys cover pickup and delivery, guest cart transfer, filters, coupons, invoice reload, payment confirmation, cancellation and sign-out.

## Connecting a store

Copy `clients/web/.env.example` to `clients/web/.env.local`. Set the mode to `connected` and provide the Firebase web app settings and API base URL **before building**. The client appends `/v1` to the base. For a same-origin proxy use a prefix such as `/api`. For a separate origin, allow the website origin in the API CORS configuration. Configure Firebase phone authentication and approved domains. Set the reCAPTCHA v3 site key if App Check is enforced. All VITE variables are public. Keep service credentials and QPay secrets on the backend.

Firebase Hosting exposes the public project settings in `/__/firebase/init.json`. Set the API key, auth domain and project ID. App Check also needs the registered web app ID.

Address edits use an owner-authenticated Firestore transaction on the same user document as Android. The web client preserves mobile-only recipient fields and rejects stale edits. The Firebase project must match the API and allow the owner reads and updates defined in the repository's Firestore rules.

Basket edits, favorites and guest transfers use IndexedDB transactions across tabs. The first successful write migrates an older localStorage basket. Other tabs refresh on a broadcast or when they regain focus.

If checkout loses its response, open Orders before submitting again. If the order is paid, use its receipt and do not submit again. Pay or cancel an open invoice there. If the order was saved without an invoice, open it and choose **Анхны дүн, купоноор үргэлжлүүлэх** to resume with its original coupons. The store verifies the saved request against the owner’s order before retrying. If no order is visible yet, retry the original checkout with the same items, address, notes and coupons.

- For a basket purchase, retry in the same browser profile. While the original order is unresolved, the store blocks a changed checkout that includes its remaining items. Once payment is confirmed, the receipt offers basket cleanup if the account, web reference and server request fingerprint match the saved attempt.
- For Buy Now and direct pickup, retry on the original checkout page in the original tab. Starting Buy Now again is a new purchase. The retry key lives in that tab’s session storage. If the tab is gone, open Orders in the same browser profile. Starting a new checkout in another tab can create a separate purchase.

Connected purchases append a public reference to order notes, which can also appear in courier memos. This distinguishes identical purchases without exposing the retry key or depending on the device clock. Orders keeps a separate recovery record in this browser’s IndexedDB for each unfinished web purchase, scoped to the store and account. Removing basket items or closing the original tab leaves it intact. If you clear site data or use another browser, you can still open an existing invoice or receipt. An order without an invoice requires the original browser record to resume, otherwise you may need to wait for the reservation to expire. The recovery record contains the retry key, public reference, request digest, original items and coupon IDs. The address and notes stay out of browser retry storage.

A pending QPay order without an invoice blocks a new checkout for the same product, size and color, even after removing and re-adding the item. Other variants remain available. If a basket request never reached the server, a changed checkout can proceed after 15 minutes from the last attempt once both current and archived orders load without a match. An older browser record with no timestamp starts that wait at the first check. A visible pending order stays protected regardless of age. If the saved delivery area is no longer eligible, the API cannot change the original request or cancel an order without an invoice. Wait for automatic cancellation after the displayed expiry, then update the address and reorder. The backend releases stock and coupons during reconciliation.

The store checks for open invoices before submitting. The shared API may cancel an unpaid invoice created on another device after this check, even if the new invoice fails. Connected checkout asks the shopper to accept this possibility before proceeding.

Choose the checkout mode to match the API deployment.

- `VITE_CHECKOUT_MODE=quote` uses server quotes and coupons. If a quote fails, the phone cart can still show a local subtotal and delivery estimate alongside the error. A new checkout requires a successful quote.
- `VITE_CHECKOUT_MODE=mobile` matches mobile deployments that predate those endpoints. The cart estimates delivery at 6,000₮ and pickup at zero. The server prices the QPay invoice.

Connected mode uses Firebase SMS sign-in and real QPay invoices. It contains no simulated payment action. Use a test environment to verify SMS, App Check, bank app links, webhook confirmation and delivery before launch. Search and filters operate on up to 500 catalog items returned by the API. Cart and favorites are local to each browser. Notifications appear in the account inbox. The mobile installation endpoint supports iOS and Android only.

The web build is in `clients/web/dist`. Deploy over HTTPS because checkout uses the Web Locks API (`navigator.locks`), which requires a secure context. Localhost works for local testing. A static host must serve `index.html` for client routes such as `/orders/:id` and keep API routes separate.

## Sample photos

The demo uses these Unsplash photos. Sample names, stock levels and prices are illustrative.

[30.webp](https://unsplash.com/photos/man-in-black-zip-up-jacket-lqtnZsmz63U)

[8.webp](https://unsplash.com/photos/a-woman-in-a-black-puffer-jacket-and-heels-sits-uFLz_uvcGx8)

[14.webp](https://unsplash.com/photos/two-men-in-black-t-shirts-and-baggy-jeans-stand-bXqrMmDnHlc)

[18.webp](https://unsplash.com/photos/man-wearing-a-beanie-and-hoodie-looking-up-b12AhN3AQyg)

[6.webp](https://unsplash.com/photos/woman-in-puffer-jacket-and-scarf-wc-fTCUbG2U)

[17.webp](https://unsplash.com/photos/person-wearing-light-colored-pants-and-dark-sneakers-E2rWkd0I1-0)

[12.webp](https://unsplash.com/photos/young-man-posing-against-graffiti-wall-wearing-baggy-jeans-gVmG0RYoaOc)

[26.webp](https://unsplash.com/photos/a-woman-in-a-leather-jacket-and-sunglasses-BnwWwz_kuDo)
