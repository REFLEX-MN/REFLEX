import { afterEach, beforeEach, expect, test, vi } from "vitest";
import { connected } from "./connected";
import { placeCheckout } from "./checkout";
import type { Basket } from "./basket";

const {hosts, send} = vi.hoisted(() => ({hosts:new Set<HTMLElement>(), send:vi.fn()}));
vi.mock("firebase/app", () => ({initializeApp: () => ({})}));
vi.mock("firebase/auth", () => ({
  RecaptchaVerifier: class {
    constructor(_auth:unknown, element:HTMLElement) {
      if (hosts.has(element)) throw Error("widget already rendered");
      hosts.add(element);
    }
    clear() {}
  },
  signInWithPhoneNumber: send,
  getAuth: () => ({currentUser:{uid:"owner",getIdToken: async () => "test-token"}}),
}));
vi.mock("firebase/app-check", () => ({
  initializeAppCheck: () => ({}), ReCaptchaV3Provider: class {},
  getToken: async () => { throw Error("unavailable"); },
}));

afterEach(() => {
  vi.unstubAllGlobals();
  vi.unstubAllEnvs();
});

beforeEach(() => {
  for (const key of ["API_BASE","FIREBASE_API_KEY","FIREBASE_AUTH_DOMAIN","FIREBASE_PROJECT_ID","FIREBASE_APP_ID"]) {
    vi.stubEnv("VITE_"+key, "https://example.invalid");
  }
  vi.stubEnv("VITE_APP_CHECK_SITE_KEY", "");
});

test("SMS retries and resends use new reCAPTCHA hosts even after a failed send", async () => {
  const children = new Set<object>();
  vi.stubGlobal("document", {createElement:() => ({
    appendChild(child:HTMLElement) { children.add(child); },
    remove() { children.delete(this); },
  })});
  const element = document.createElement("div");
  const api = connected();
  const confirm = vi.fn();
  send.mockRejectedValueOnce(Error("offline")).mockResolvedValue({confirm});
  await expect(api.sendCode("99112233",element)).rejects.toThrow("offline");
  await api.sendCode("99112233",element);
  const verify = await api.sendCode("99112233",element);
  await verify("123456");
  expect(confirm).toHaveBeenCalledWith("123456");
  expect(hosts.size).toBe(3);
  expect(children.size).toBe(0);
});

test("a failed App Check token leaves public browsing available and blocks protected requests", async () => {
  vi.stubEnv("VITE_APP_CHECK_SITE_KEY","site");
  const fetch = vi.fn(async (url:string) => Response.json(url.endsWith("/home") ? {
    campaigns:[],featuredProducts:[],newArrivals:[],saleProducts:[],categories:[],homeSettings:{},
  } : []));
  vi.stubGlobal("fetch",fetch);
  const api = connected();
  expect((await api.catalog()).products).toEqual([]);
  await expect(api.orders(false)).rejects.toThrow("unavailable");
  expect(fetch).toHaveBeenCalledTimes(2);
});

test("a fresh rejection allows edits but a lost response requires the original key", async () => {
  vi.stubGlobal("navigator",{locks:{request:(_key:string,_options:unknown,run:(lock:object) => unknown) => run({})}});
  const keys:string[] = [];
  const fetch = vi.fn(async (_url:string,init:RequestInit) => {
    if (init.method === "GET") return Response.json([]);
    keys.push(new Headers(init.headers).get("Idempotency-Key")!);
    if (keys.length === 2) throw Error("Lost response");
    return Response.json({code:"product_out_of_stock"},{status:400});
  });
  vi.stubGlobal("fetch",fetch);
  const items = [{productId:"jacket",size:"S",quantity:1}];
  let basket:Basket = {cart:items,favorites:[]};
  const api = connected();
  const buy = (notes:string) => placeCheckout({
    api,uid:"owner",storageKey:"test",active:() => true,remember:vi.fn(),checkPrice:vi.fn(),
    edit:async update => basket = update(basket),
  },{items,deliveryOption:"pickup",notes},false);
  await expect(buy("first")).rejects.toMatchObject({code:"product_out_of_stock"});
  expect(basket.submitting).toBeUndefined();
  await expect(buy("changed")).rejects.toThrow("Lost response");
  await expect(buy("changed")).rejects.toMatchObject({code:"product_out_of_stock"});
  await expect(buy("new")).rejects.toMatchObject({code:"basket_order_unresolved"});
  expect(keys).toHaveLength(3);
  expect(keys[1]).not.toBe(keys[0]);
  expect(keys[2]).toBe(keys[1]);
});

test("connected checkout sends the same retry key and preserves a previously paid order", async () => {
  const fetch = vi.fn(async (_url: string, _init: RequestInit) =>
    Response.json({code:"earlier_order_paid",details:{orderId:"earlier"}},{status:409}));
  vi.stubGlobal("fetch", fetch);
  const api = connected();
  const body = {items:[{productId:"jacket", size:"S", quantity:1}], deliveryOption:"pickup"} as const;
  for (let attempt = 0; attempt < 2; attempt++) {
    await expect(api.checkout({...body, items:[...body.items]}, "same-key", "owner")).rejects.toMatchObject({
      code:"earlier_order_paid", orderId:"earlier",
    });
  }
  expect(fetch).toHaveBeenCalledTimes(2);
  for (const [url, init] of fetch.mock.calls) {
    expect(url).toBe("https://example.invalid/v1/orders/checkout/qpay");
    const headers = new Headers(init.headers);
    expect(headers.get("Idempotency-Key")).toBe("same-key");
    expect(headers.get("Authorization")).toBe("Bearer test-token");
    expect(init.body).toBe(JSON.stringify(body));
  }
});

test("cancelling a dismissed challenge releases its host and preserves the earlier confirmation", async () => {
  const remove = vi.fn();
  vi.stubGlobal("document",{createElement:() => ({appendChild:vi.fn(),remove})});
  const element = document.createElement("div");
  const api = connected();
  const confirm = vi.fn();
  send.mockResolvedValueOnce({confirm}).mockReturnValueOnce(new Promise(() => {}));
  const verify = await api.sendCode("99112233",element);
  const attempt = new AbortController();
  const resend = api.sendCode("99112233",element,attempt.signal);
  attempt.abort();
  await expect(resend).rejects.toMatchObject({name:"AbortError"});
  expect(remove).toHaveBeenCalledTimes(2);
  await verify("123456");
  expect(confirm).toHaveBeenCalledWith("123456");
});

test("an account switch during checkout cannot authorize the first shopper's order", async () => {
  const fetch = vi.fn();
  vi.stubGlobal("fetch",fetch);
  const api = connected();
  await expect(api.checkout({
    items:[{productId:"jacket",size:"M",quantity:1}],deliveryOption:"pickup",notes:"private",
  }, "key", "previous-shopper")).rejects.toThrow("Нэвтрэлт өөрчлөгдсөн");
  await expect(api.addresses([], "previous-shopper",[])).rejects.toThrow("Нэвтрэлт өөрчлөгдсөн");
  expect(fetch).not.toHaveBeenCalled();
});

test("identical orders from another checkout cannot match, even when clocks differ",async () => {
  const {checkoutHash,referencedCheckout,matchesAttempt} = await import("./basket");
  const api = connected();
  const items = [{productId:"jacket",size:"M",quantity:1}];
  const data = {items,deliveryOption:"pickup" as const,notes:"leave at desk"};
  const body = await referencedCheckout(data,"basket-key");
  const other = await referencedCheckout(data,"another-key");
  expect(body.notes).toMatch(/^leave at desk\n\[WEB-[0-9A-F]{20}\]$/);
  expect(body.notes).not.toEqual(other.notes);
  expect(await referencedCheckout(data,"basket-key")).toEqual(body);
  const hash = await checkoutHash(body);
  const fields:Record<string,string|null|undefined> = {userId:"owner",notes:body.notes,checkoutRequestHash:hash};
  vi.doMock("firebase/firestore/lite",() => ({
    getFirestore:vi.fn(),doc:vi.fn(),getDoc:async () => ({get:(key:string) => fields[key]}),
  }));
  try {
    const order = {id:"one",userId:"owner",notes:body.notes,createdAt:"2001-01-01T00:00:00Z"} as import("@reflex/contracts").Order;
    const attempt = {items,token:"basket-key",hash};
    expect(await matchesAttempt(api,"owner",order,attempt)).toBe(true);
    expect(await matchesAttempt(api,"owner",order,{...attempt,token:"another-key"})).toBe(false);
    expect(await matchesAttempt(api,"owner",order,{...attempt,hash:"wrong"})).toBe(false);
    fields.userId = "other";
    expect(await matchesAttempt(api,"owner",order,attempt)).toBe(false);
  } finally { vi.doUnmock("firebase/firestore/lite"); }
});
