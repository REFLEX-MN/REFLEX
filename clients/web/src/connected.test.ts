import { afterEach, beforeEach, expect, test, vi } from "vitest";
import { connected } from "./connected";
import { placeCheckout, resumeInvoice } from "./checkout";
import { changeCart, checkoutHash, type Basket } from "./basket";
import type { Checkout } from "./types";
import type { Order } from "@reflex/contracts";

const {hosts, send, auth} = vi.hoisted(() => ({
  hosts:new Set<HTMLElement>(), send:vi.fn(),
  auth:{currentUser:{uid:"owner",getIdToken:async () => "test-token"}},
}));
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
  getAuth: () => auth,
  inMemoryPersistence:"memory",
  initializeAuth:(_app:unknown,config:{persistence:string})=>{
    expect(config.persistence).toBe("memory");
    return {currentUser:null};
  },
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
  auth.currentUser = {uid:"owner",getIdToken:async () => "test-token"};
  vi.stubGlobal("window",{confirm:vi.fn(() => true)});
  vi.stubGlobal("navigator",{locks:{request:(_key:string,_options:unknown,run:(lock:object) => unknown) => run({})}});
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
  const token = vi.fn(async () => {
    auth.currentUser = {uid:"successor",getIdToken:async () => "other-token"};
    return "first-token";
  });
  auth.currentUser.getIdToken = token;
  await expect(api.checkout({
    items:[{productId:"jacket",size:"M",quantity:1}],deliveryOption:"pickup",notes:"private",
  }, "key", "owner")).rejects.toThrow("Нэвтрэлт өөрчлөгдсөн");
  expect(token).toHaveBeenCalledOnce();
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

function interruptedCheckout() {
  const items = [{productId:"jacket",size:"M",quantity:1}];
  let basket:Basket = {cart:items,favorites:[]};
  const api = connected();
  api.orders = async () => [];
  const context = {
    api,uid:"owner",storageKey:"test",active:() => true,remember:vi.fn(),checkPrice:vi.fn(),
    edit:async (update:(value:Basket) => Basket) => basket = update(basket),
  };
  const data:Checkout = {items,deliveryOption:"pickup",deliveryAddress:null,notes:"private-buyer-note",couponIds:["held"]};
  return {context,data,read:() => basket};
}

test("declining invoice replacement or failing to get a token leaves no fresh claim",async () => {
  const {context,data,read} = interruptedCheckout();
  const fetch = vi.fn();
  vi.stubGlobal("fetch",fetch);
  vi.mocked(window.confirm).mockReturnValueOnce(false);
  await expect(placeCheckout(context,data,false)).rejects.toMatchObject({code:"checkout_declined"});
  expect(read().submitting).toBeUndefined();
  auth.currentUser.getIdToken = async () => { throw Error("offline"); };
  await expect(placeCheckout(context,data,false)).rejects.toThrow("offline");
  expect(read().submitting).toBeUndefined();
  expect(read().reservations).toEqual([]);
  expect(fetch).not.toHaveBeenCalled();
});

test.each(["basket","replaced basket","closed tab"])("resume a reserved coupon without re-quoting after %s",async scenario => {
  const direct = scenario === "closed tab" && "original-tab";
  const {context,data,read} = interruptedCheckout();
  const {api} = context;
  const storage = {
    getItem(key:string):string | null { return Reflect.get(this,key) ?? null; },
    setItem(key:string,value:string) { Reflect.set(this,key,value); },
  };
  vi.stubGlobal("sessionStorage",storage);
  const quote = vi.fn().mockRejectedValue(Error("coupon_in_use"));
  api.quote = quote;
  const checkout = vi.fn(api.checkout);
  api.checkout = checkout;
  vi.stubGlobal("fetch",vi.fn(async () => Response.json({code:"qpay_unavailable"},{status:503})));
  await expect(placeCheckout(context,data,direct)).rejects.toMatchObject({code:"qpay_unavailable"});
  const [body,key] = checkout.mock.calls[0];
  const pending = {id:"saved",userId:"owner",paymentMethod:"qpay",paymentStatus:"pending",
    status:"pending",notes:body.notes,deliveryOption:"pickup",createdAt:"2026-01-01T00:00:00Z"} as Order;
  api.order = async () => pending;
  const hash = await checkoutHash(body);
  if (direct) {
    vi.stubGlobal("sessionStorage",{});
  } else if (scenario === "replaced basket") {
    const items = [{productId:"other",size:"S",quantity:1}];
    await context.edit(basket => changeCart(basket,items));
    vi.mocked(window.confirm).mockReturnValueOnce(false);
    await expect(placeCheckout(context,{...data,items},false)).rejects.toMatchObject({code:"checkout_declined"});
    expect(read().cart).toEqual(items);
    expect(read().reservations?.map(r => r.token)).toEqual([key]);
  }
  api.originalDelivery = vi.fn(async () => ({deliveryAddress:null,notes:body.notes}));
  vi.mocked(api.originalDelivery).mockResolvedValueOnce({deliveryAddress:null,notes:"changed"});
  await expect(resumeInvoice(context,pending.id)).rejects.toMatchObject({code:"checkout_mismatch"});
  expect(checkout).toHaveBeenCalledTimes(1);
  const resumed = {...pending,paymentStatus:"awaiting_payment" as const,
    paymentSession:{provider:"qpay",invoiceId:"invoice",status:"awaiting_payment",deepLinks:[],updatedAt:pending.createdAt} as Order["paymentSession"]};
  checkout.mockResolvedValueOnce(resumed);
  await expect(resumeInvoice(context,pending.id)).resolves.toEqual(resumed);
  expect(api.originalDelivery).toHaveBeenCalledWith(pending.id,"owner",key,hash);
  expect(quote).not.toHaveBeenCalled();
  expect(checkout).toHaveBeenCalledTimes(2);
  expect(checkout.mock.calls[1].slice(0,3)).toEqual([body,key,"owner"]);
  expect(body.couponIds).toEqual(["held"]);
  expect(JSON.stringify([storage,read()])).not.toContain("private-buyer-note");
  expect(read().reservations).toEqual([]);
  expect(read().pending?.[0]?.id).toBe(scenario === "basket" ? pending.id : undefined);
});

test("a removed reservation survives another checkout and protects its variant until reconciled",async () => {
  const {context,data,read} = interruptedCheckout();
  const {api} = context;
  const checkout = vi.fn(api.checkout);
  api.checkout = checkout;
  vi.stubGlobal("fetch",vi.fn(async () => { throw Error("Lost response"); }));
  await expect(placeCheckout(context,data,false)).rejects.toThrow("Lost response");
  const [body,key] = checkout.mock.calls[0];
  const other = [{...data.items[0],size:"S"}];
  await context.edit(b => changeCart(b,other));
  vi.mocked(fetch).mockResolvedValueOnce(Response.json({code:"product_out_of_stock"},{status:400}));
  await expect(placeCheckout(context,{...data,items:other},false)).rejects.toMatchObject({code:"product_out_of_stock"});
  await context.edit(b => changeCart(b,data.items));
  expect(read().interrupted).toMatchObject([{token:key,items:[]}]);
  const changed = {...data,notes:"new request"};
  vi.stubGlobal("sessionStorage",{getItem:() => null});
  await expect(placeCheckout(context,changed,false)).rejects.toMatchObject({code:"basket_order_unresolved"});
  await expect(placeCheckout(context,changed,"buy-now")).rejects.toMatchObject({code:"basket_order_unresolved"});

  const prior = {id:"first",userId:"owner",paymentMethod:"qpay",paymentStatus:"pending",
    status:"pending",notes:body.notes,items:body.items} as Order;
  api.orders = async archived => archived ? [] : [prior];
  api.verifyCheckout = async () => true;
  await context.edit(b => ({...b,interrupted:b.interrupted?.map(a => ({...a,attemptedAt:1}))}));
  for (const path of [false,"buy-now"] as const) {
    await expect(placeCheckout(context,changed,path)).rejects.toMatchObject({code:"earlier_order_reserved",orderId:prior.id});
  }
  expect(checkout).toHaveBeenCalledTimes(2);
  checkout.mockResolvedValueOnce({...prior,paymentStatus:"paid"});
  await placeCheckout(context,data,false);
  expect(checkout.mock.calls[2][1]).toBe(key);
  expect(read().cart).toEqual(data.items);
  expect(read().pending).toBeUndefined();
  expect(read().reservations).toEqual([]);
});

test.each(["current","legacy"])("a missing %s basket order times out only after both lists load",async version => {
  const {context,data,read} = interruptedCheckout();
  const {api} = context;
  const checkout = vi.fn(api.checkout);
  api.checkout = checkout;
  vi.stubGlobal("fetch",vi.fn(async () => { throw Error("Lost response"); }));
  const start = Date.now();
  const clock = vi.spyOn(Date,"now").mockReturnValue(start);
  try {
    await expect(placeCheckout(context,data,false)).rejects.toThrow("Lost response");
    const key = read().submitting!.token;
    const changed = {...data,notes:"change"};
    if (version === "legacy") {
      await context.edit(b => ({...b,submitting:{...b.submitting!,attemptedAt:undefined}}));
      await expect(placeCheckout(context,changed,false)).rejects.toMatchObject({code:"basket_order_unresolved"});
    }
    clock.mockReturnValue(start + 14 * 60_000);
    await expect(placeCheckout(context,data,false)).rejects.toThrow("Lost response");
    expect(checkout.mock.calls[1][1]).toBe(key);
    clock.mockReturnValue(start + 16 * 60_000);
    await expect(placeCheckout(context,changed,false)).rejects.toMatchObject({code:"basket_order_unresolved"});
    clock.mockReturnValue(start + 30 * 60_000);
    api.orders = async archived => { if (archived) throw Error("offline"); return []; };
    await expect(placeCheckout(context,changed,false)).rejects.toThrow("offline");
    expect(read().submitting?.token).toBe(key);
    api.orders = async () => [];
    await expect(placeCheckout(context,changed,false)).rejects.toThrow("Lost response");
    expect(checkout).toHaveBeenCalledTimes(3);
    expect(checkout.mock.calls[2][1]).not.toBe(key);
    expect(read().reservations?.map(r => r.token)).toEqual([checkout.mock.calls[2][1]]);
  } finally { clock.mockRestore(); }
});

test("changing an unseen Buy Now request directs the shopper back to the product",async () => {
  const {context,data} = interruptedCheckout();
  const storage = new Map<string,string>();
  vi.stubGlobal("sessionStorage",{getItem:storage.get.bind(storage),setItem:storage.set.bind(storage)});
  const fetch = vi.fn(async () => { throw Error("Lost response"); });
  vi.stubGlobal("fetch",fetch);
  await expect(placeCheckout(context,data,"page")).rejects.toThrow("Lost response");
  await expect(placeCheckout(context,{...data,notes:"changed"},"page")).rejects.toMatchObject({
    code:"direct_order_unresolved",message:expect.stringContaining("барааны хуудаснаас"),
  });
  expect(fetch).toHaveBeenCalledOnce();
});

test("admin bootstraps an allowlisted number, refreshes claims and uses the session endpoint",async ()=>{
  const getIdTokenResult = vi.fn().mockResolvedValueOnce({claims:{role:"customer"}}).mockResolvedValue({claims:{role:"staff"}});
  Object.assign(auth.currentUser,{getIdTokenResult});
  const timestamp = "2026-12-25T00:00:00Z";
  const fetch = vi.fn(async (url:string,init:RequestInit)=>{
    expect(new Headers(init.headers).get("Authorization")).toBe("Bearer test-token");
    if (url.endsWith("/bootstrap-allowlisted")) return Response.json({ok:true});
    return Response.json({profile:{id:"owner",role:"staff",createdAt:timestamp,updatedAt:timestamp}});
  });
  vi.stubGlobal("fetch",fetch);
  const admin = await connected().admin("owner");
  expect((await admin.session()).canRecordSales).toBe(false);
  expect(getIdTokenResult.mock.calls).toEqual([[true],[true]]);
  expect(fetch.mock.calls.map(([url,init])=>[url,init.method])).toEqual([
    ["https://example.invalid/v1/admin/bootstrap-allowlisted","POST"],
    ["https://example.invalid/v1/admin/session","GET"],
  ]);
});

test("admin writes use the original viewer, stock snapshot and idempotency key",async ()=>{
  const fetch = vi.fn(async (_url:string,_init:RequestInit)=>Response.json({code:"forbidden"},{status:403}));
  vi.stubGlobal("fetch",fetch);
  const admin = await connected().admin("owner");
  const product = {name:"Test",price:10,sizes:["S"],colors:[],images:[],description:"",sortOrder:0,
    status:"active" as const,featured:false,isNewArrival:false,stock:{S:3},expectedStock:{S:4}};
  await expect(admin.saveProduct("a b",product,"save")).rejects.toMatchObject({code:"forbidden"});
  const [url,init] = fetch.mock.calls[0];
  expect(url).toBe("https://example.invalid/v1/admin/products/a%20b");
  expect(init.method).toBe("PUT");
  expect(new Headers(init.headers).get("Idempotency-Key")).toBe("save");
  expect(JSON.parse(String(init.body))).toEqual(product);
  await expect(admin.status({id:"a",status:"confirmed",paymentStatus:"paid"},"processing","update")).rejects.toMatchObject({code:"forbidden"});
  expect(fetch.mock.calls[1][1]).toMatchObject({method:"PATCH",body:'{"status":"processing","expected":{"status":"confirmed","paymentStatus":"paid"}}'});
  auth.currentUser = {uid:"other",getIdToken:async ()=>"other"};
  await expect(admin.status({id:"a",status:"pending",paymentStatus:"pending"},"cancelled","cancel")).rejects.toThrow("Нэвтрэлт өөрчлөгдсөн");
  expect(fetch).toHaveBeenCalledTimes(2);
});

test("admin image upload sends raw bytes to the configured API only",async ()=>{
  const file = new File(["image"],"product.jpg",{type:"image/jpeg"});
  const fetch = vi.fn(async (url:string,_init:RequestInit)=>Response.json(url.endsWith("upload-url") ? {
    objectPath:"products/a.jpg",uploadUrl:"https://different.invalid/v1/admin/media/upload?objectPath=products%2Fa.jpg",
    publicUrl:"https://images.invalid/a.jpg",expiresAt:"2026-12-25T00:00:00Z",
  } : {ok:true}));
  vi.stubGlobal("fetch",fetch);
  const admin = await connected().admin("owner");
  expect((await admin.upload!(file)).publicUrl).toBe("https://images.invalid/a.jpg");
  const [url,init] = fetch.mock.calls[1];
  expect(url).toBe("https://example.invalid/v1/admin/media/upload?objectPath=products%2Fa.jpg");
  expect(init.method).toBe("PUT");
  expect(init.body).toBe(file);
  expect(new Headers(init.headers).get("Content-Type")).toBe("image/jpeg");
});

test("a denied admin bootstrap does not request any staff data",async ()=>{
  Object.assign(auth.currentUser,{getIdTokenResult:async()=>({claims:{}})});
  const fetch = vi.fn(async ()=>Response.json({code:"forbidden"},{status:403}));
  vi.stubGlobal("fetch",fetch);
  const admin = await connected().admin("owner");
  await expect(admin.session()).rejects.toMatchObject({code:"forbidden"});
  expect(fetch).toHaveBeenCalledTimes(1);
});

test("a remembered customer login cannot open the in-memory staff session", async ()=>{
  const fetch = vi.fn();
  vi.stubGlobal("fetch",fetch);
  const api = connected();
  const staff = api.staffClient!();
  expect(staff).toBe(api.staffClient!());
  await expect((await staff.admin("owner")).session()).rejects.toThrow("Нэвтрэлт өөрчлөгдсөн");
  expect(fetch).not.toHaveBeenCalled();
});

test("admin order reads are bounded, never cached and never follow redirects",async ()=>{
  const fetch = vi.fn(async (_url:string,_init:RequestInit)=>Response.json([]));
  vi.stubGlobal("fetch",fetch);
  await (await connected().admin("owner")).orders();
  expect(fetch.mock.calls[0][0]).toBe("https://example.invalid/v1/admin/orders?limit=200");
  expect(fetch.mock.calls[0][1]).toMatchObject({cache:"no-store",redirect:"error"});
});
