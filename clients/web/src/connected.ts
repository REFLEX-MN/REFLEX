import { checkoutBody, checkoutReference } from "./basket";
import { mergeStoredAddresses } from "./addresses";
import { initializeApp } from "firebase/app";
import { getAuth, initializeAuth, inMemoryPersistence, onAuthStateChanged, RecaptchaVerifier, signInWithPhoneNumber, signOut } from "firebase/auth";
import { getToken, initializeAppCheck, ReCaptchaV3Provider } from "firebase/app-check";
import {
  UpdateAddressesRequestSchema, CatalogHomeResponseSchema, ProductSchema, ProductReviewSchema, CouponSchema,
  UserProfileSchema, NotificationPreferenceSchema, NotificationRecordSchema, BoxfoxGeoMetadataSchema,
  OrderQuoteResponseSchema, OrderSchema,
} from "@reflex/contracts";
import { z } from "zod";
import { RequestError } from "./requestError";
import { mobileQuote } from "./pricing";
import type { Catalog, StoreApi } from "./types";

const product = ProductSchema.extend({
  soldCount: z.number().nullish(),
  ratingAvg: z.number().nullish(),
  ratingCount: z.number().nullish(),
  brand: z.string().nullish(),
  preorder: z.object({etaMinDays:z.number(), etaMaxDays:z.number()}).nullish(),
});
const alert = z.object({ productId: z.string(), size: z.string(), status: z.string() });

export function connected(staff = false): StoreApi {
  const env = import.meta.env;
  const base = env.VITE_API_BASE?.replace(/\/$/, "");
  const options = {
    apiKey: env.VITE_FIREBASE_API_KEY, authDomain: env.VITE_FIREBASE_AUTH_DOMAIN,
    projectId: env.VITE_FIREBASE_PROJECT_ID, appId: env.VITE_FIREBASE_APP_ID,
  };
  // Hosting's public init config can predate web app registration. Auth uses
  // the project key and auth domain. App Check also requires a web app ID.
  if (!base || !options.apiKey || !options.authDomain || !options.projectId ||
    (env.VITE_APP_CHECK_SITE_KEY && !options.appId)) throw Error("Missing web configuration");
  const mobile = env.VITE_CHECKOUT_MODE === "mobile";
  let products: Catalog["products"] = [];
  // A remembered storefront login must never open the staff console on a shared device.
  const app = staff ? initializeApp(options,"reflex-admin") : initializeApp(options);
  const auth = staff ? initializeAuth(app,{persistence:inMemoryPersistence}) : getAuth(app);
  let staffClient:StoreApi|undefined;
  const check = env.VITE_APP_CHECK_SITE_KEY && initializeAppCheck(app, {
    provider: new ReCaptchaV3Provider(env.VITE_APP_CHECK_SITE_KEY), isTokenAutoRefreshEnabled: true,
  });
  const id = encodeURIComponent;

  async function request<T extends z.ZodTypeAny>(path: string, schema: T, method = "GET", data?: unknown, key?: string, expectedUid?: string, dispatched?: () => void): Promise<z.output<T>> {
    const headers = new Headers();
    const binary = data instanceof Blob;
    if (data !== undefined) headers.set("Content-Type", binary ? data.type : "application/json");
    if (key) headers.set("Idempotency-Key", key);
    const viewer = auth.currentUser;
    // Approval preceded asynchronous work. Never send that payload under a successor login.
    if (expectedUid !== undefined && viewer?.uid !== expectedUid) throw Error("Нэвтрэлт өөрчлөгдсөн байна");
    if (viewer) headers.set("Authorization", "Bearer " + await viewer.getIdToken());
    // The backend exempts public catalog and delivery metadata reads from App Check.
    const publicRead = method === "GET" && (path.startsWith("catalog/") || path.startsWith("delivery/metadata/"));
    if (check && !publicRead) headers.set("X-Firebase-AppCheck", (await getToken(check)).token);
    if (auth.currentUser !== viewer) throw Error("Нэвтрэлт өөрчлөгдсөн байна");
    const response = fetch(base + "/v1/" + path, {method, headers,
      ...(path.startsWith("admin/") ? {cache:"no-store" as const,redirect:"error" as const} : {}),
      body: binary ? data : JSON.stringify(data)});
    dispatched?.();
    const res = await response;
    if (expectedUid && auth.currentUser !== viewer) throw new RequestError("unauthorized");
    if (!res.ok) {
      const error = await res.json().catch(() => null);
      const code = path.startsWith("admin/") && [401,403].includes(res.status)
        ? (res.status === 401 ? "unauthorized" : "forbidden") : error?.code;
      throw new RequestError(code, typeof error?.details?.orderId === "string" ? error.details.orderId : undefined);
    }
    return schema.parse(await res.json());
  }

  async function verifiedOrder(orderId:string,uid:string,key:string,hash:string) {
    const owner = auth.currentUser;
    if (owner?.uid !== uid) return;
    const {getFirestore,doc,getDoc} = await import("firebase/firestore/lite");
    const reference = await checkoutReference(key);
    const snapshot = await getDoc(doc(getFirestore(app),"orders",orderId));
    if (auth.currentUser === owner && snapshot.get("userId") === uid &&
        snapshot.get("notes")?.split("\n").at(-1) === reference &&
        snapshot.get("checkoutRequestHash") === hash) return snapshot;
  }

  return {
    demo: false,
    staffClient:staff ? undefined : () => staffClient ??= connected(true),
    async admin(uid) {
      const { connectedAdmin } = await import("./admin/api");
      return connectedAdmin(
        (path, schema, method, data, key) => request("admin/" + path, schema, method, data, key, uid),
        async () => {
          const viewer = auth.currentUser;
          if (viewer?.uid !== uid) throw Error("Нэвтрэлт өөрчлөгдсөн байна");
          return (await viewer.getIdTokenResult(true)).claims.role;
        },
      );
    },
    watchUser: fn => onAuthStateChanged(auth, user => fn(user?.uid ?? null)),
    async sendCode(phone, element, signal) {
      signal?.throwIfAborted();
      // Invisible reCAPTCHA keeps its host marked as rendered even after clear().
      const host = document.createElement("div");
      element.appendChild(host);
      let verifier: RecaptchaVerifier | undefined;
      // Closing an invisible challenge can leave Firebase's promise pending indefinitely.
      let onAbort: () => void;
      const cancelled = new Promise<never>((_,reject) => {
        onAbort = () => reject(signal?.reason);
        signal?.addEventListener("abort",onAbort,{once:true});
      });
      try {
        verifier = new RecaptchaVerifier(auth, host, { size: "invisible" });
        const otp = await Promise.race([signInWithPhoneNumber(auth, "+976" + phone, verifier), cancelled]);
        return async code => { await otp.confirm(code); };
      } finally {
        signal?.removeEventListener("abort",onAbort!);
        host.remove();
        verifier?.clear();
      }
    },
    signOut: () => signOut(auth),
    async catalog() {
      const [all, home] = await Promise.all([
        request("catalog/products?limit=500", product.array()),
        request("catalog/home", CatalogHomeResponseSchema),
      ]);
      // Preserve the app's curated order, using current stock and prices from the full list.
      const picks = [...home.featuredProducts, ...home.homeSections.filter(s => s.isVisible)
        .flatMap(s => s.products), ...home.newArrivals, ...home.saleProducts];
      const byId = new Map(all.filter(p => p.status === "active").map(p => [p.id,p]));
      const ids = new Set([...picks.map(p => p.id), ...byId.keys()]);
      products = Array.from(ids).flatMap(id => byId.get(id) ?? []);
      return {products, categories:home.categories, campaigns:home.campaigns};
    },
    similar: async productId => (await request("catalog/products/" + id(productId) + "/similar",
      z.object({id:z.string()}).array())).map(p => p.id),
    profile: async () => (await request("session/bootstrap", z.object({profile: UserProfileSchema}), "POST")).profile,
    updateProfile: data => request("me", UserProfileSchema, "PUT", data),
    async addresses(addresses,uid,expected) {
      const owner = auth.currentUser;
      if (owner?.uid !== uid) throw Error("Нэвтрэлт өөрчлөгдсөн байна");
      const next = UpdateAddressesRequestSchema.parse({addresses}).addresses;
      const {getFirestore,doc,runTransaction,serverTimestamp} = await import("firebase/firestore/lite");
      const db = getFirestore(app);
      const ref = doc(db,"users",uid);
      await runTransaction(db,async transaction => {
        const snapshot = await transaction.get(ref);
        if (auth.currentUser !== owner) throw Error("Нэвтрэлт өөрчлөгдсөн байна");
        const merged = mergeStoredAddresses(snapshot.get("addresses"),expected,next);
        transaction.update(ref,{addresses:merged,updatedAt:serverTimestamp()});
      });
      return next;
    },
    geo: () => request("delivery/metadata/boxfox", BoxfoxGeoMetadataSchema),
    coupons: async () => mobile ? [] : request("coupons", CouponSchema.array()),
    claim: coupon => request("coupons/" + id(coupon) + "/claim", CouponSchema, "POST"),
    quote: async data => mobile ? mobileQuote(products, data)
      : request("orders/quote", OrderQuoteResponseSchema, "POST", data),
    checkout: (data, key, uid, dispatched) => {
      const body = checkoutBody(data);
      return request("orders/checkout/qpay", OrderSchema, "POST", body, key, uid, dispatched);
    },
    async verifyCheckout(orderId,uid,key,hash) {
      return !!await verifiedOrder(orderId,uid,key,hash);
    },
    async originalDelivery(orderId,uid,key,hash) {
      const snapshot = await verifiedOrder(orderId,uid,key,hash);
      if (!snapshot) throw new RequestError("checkout_mismatch");
      // The API may reformat a delivery address for display. Only the exact
      // values saved with the order can reproduce its original request hash.
      return {deliveryAddress:snapshot.get("deliveryAddress"),notes:snapshot.get("notes")};
    },
    orders: archived => request("orders" + (archived ? "?archived=true" : ""), OrderSchema.array()),
    order: order => request("orders/" + id(order), OrderSchema),
    payment: order => request("orders/" + id(order) + "/payment-status", OrderSchema),
    async orderAction(order, action) {
      const path = "orders/" + id(order);
      if (action === "cancel") return request(path + "/cancel", OrderSchema, "POST", undefined, crypto.randomUUID());
      await request(path + "/" + action, z.unknown(), "POST");
      return request(path, OrderSchema);
    },
    reviews: product => request("reviews?productId=" + id(product), ProductReviewSchema.array()),
    review: data => request("reviews", ProductReviewSchema, "POST", data),
    alerts: () => request("stock-alerts", alert.array()),
    alert: (productId, size, subscribe) => request("stock-alerts", z.unknown(), subscribe ? "POST" : "DELETE", {productId, size}),
    notifications: () => request("notifications", NotificationRecordSchema.array()),
    read: item => request("notifications/" + id(item) + "/read", z.unknown(), "POST"),
    preferences: () => request("notifications/preferences", NotificationPreferenceSchema),
    updatePreferences: data => request("notifications/preferences", NotificationPreferenceSchema, "PATCH", data),
    feedback: data => request("feedback", z.unknown(), "POST", data),
  };
}
