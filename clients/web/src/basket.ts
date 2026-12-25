import { openDB, type IDBPObjectStore } from "idb";
import { CheckoutItemRequestSchema, QPayCheckoutRequestSchema, type Order } from "@reflex/contracts";
import { z } from "zod";
import type { Checkout, Line, StoreApi } from "./types";

const receipt = z.object({id:z.string(), items:CheckoutItemRequestSchema.array(), createdAt:z.string()});
const tracking = z.object({token:z.string(),items:CheckoutItemRequestSchema.array()});
// Basket edits shrink the cleanup quantities. Keep the original lines and
// coupon IDs separately for resuming an order without a new quote.
const originalLines = QPayCheckoutRequestSchema.pick({items:true,couponIds:true});
export const retryRecord = z.object({token:z.string(),hash:z.string()});
const reservation = retryRecord.extend({reference:z.string(),original:originalLines});
const attempt = tracking.extend({hash:z.string().optional(),attemptedAt:z.number().optional()});
const saved = z.object({
  cart: CheckoutItemRequestSchema.array(), favorites: z.string().array(),
  preparing: tracking.optional(),
  submitting: attempt.optional(),
  interrupted: attempt.array().optional(),
  reservations: reservation.array().optional(),
  // Older storefront builds stored a single receipt.
  pending: z.union([receipt.array(),receipt.transform(value => [value])]).optional(),
});
export type Basket = z.infer<typeof saved>;

export function attempts(basket:Basket) {
  const earlier = basket.interrupted ?? [];
  return basket.submitting ? [basket.submitting,...earlier] : earlier;
}

// A browser upgrade or a clock correction must not immediately discard an
// ambiguous request. Give it a full payment window from the first check.
export function dateAttempts(basket:Basket, now:number):Basket {
  const undated = (a:z.infer<typeof attempt>) => a.attemptedAt == null || a.attemptedAt > now;
  if (!attempts(basket).some(undated)) return basket;
  const stamp = (a:z.infer<typeof attempt>) => undated(a) ? {...a,attemptedAt:now} : a;
  return {...basket,submitting:basket.submitting && stamp(basket.submitting),interrupted:basket.interrupted?.map(stamp)};
}

export function reservationFor(basket:Basket, order:Order) {
  const reference = order.notes?.split("\n").at(-1);
  return basket.reservations?.find(entry => entry.reference === reference);
}

export function forgetAttempt(basket:Basket, token:string):Basket {
  return {...basket,
    reservations:basket.reservations?.filter(entry => entry.token !== token),
    submitting:basket.submitting?.token === token ? undefined : basket.submitting,
    interrupted:basket.interrupted?.filter(entry => entry.token !== token),
  };
}

export function sameVariant(a:Line, b:Line) {
  return a.productId === b.productId && a.size === b.size && (a.color ?? null) === (b.color ?? null);
}

// Never deduct a later addition, even if the original variant was removed and re-added.
export function changeCart(basket:Basket, cart:Line[]): Basket {
  const retained = (items:Line[]) => items.flatMap(item => {
    const line = cart.find(other => sameVariant(other,item));
    return line ? [{...item,quantity:Math.min(item.quantity,line.quantity)}] : [];
  });
  const pending = basket.pending?.map(order => ({...order,items:retained(order.items)})).filter(order => order.items.length);
  const submitting = basket.submitting && {...basket.submitting,items:retained(basket.submitting.items)};
  const preparing = basket.preparing && {...basket.preparing,items:retained(basket.preparing.items)};
  const interrupted = basket.interrupted?.map(a => ({...a,items:retained(a.items)}));
  return {...basket,cart,submitting,interrupted,preparing,pending};
}

// Preserve edits to the previous attempt until we know whether this is a replay.
export function trackCheckout(basket:Basket, key:string, hash?:string): Basket {
  if (!basket.preparing) throw Error("Захиалгыг дахин шалгана уу.");
  // A lost response can precede the order becoming visible. Keep each
  // unresolved claim until reconciliation, even when there is nothing to deduct.
  const prior = attempts(basket);
  const submitting = prior.find(a => a.token === key) ?? {token:key,items:basket.preparing.items,hash};
  const interrupted = prior.filter(a => a.token !== key && a.hash);
  return {...basket,preparing:undefined,submitting:{...submitting,attemptedAt:Date.now()},interrupted};
}

export function attachReceipt(basket:Basket, order:Pick<Order,"id"|"createdAt">, token = basket.submitting?.token): Basket {
  if (!token) return basket;
  const items = attempts(basket).find(a => a.token === token)?.items;
  const next = forgetAttempt(basket,token);
  const pending = basket.pending ?? [];
  if (!items?.length || pending.some(entry => entry.id === order.id)) return next;
  return {...next,pending:[...pending,{id:order.id,createdAt:order.createdAt,items}]};
}

// QPay records money received on cancelled orders as paid while a refund is pending.
export function isPaidPurchase(order:Order) {
  return order.status !== "cancelled" && order.paymentStatus === "paid";
}

export function settleBasket(basket:Basket, id:string, paid:boolean): Basket {
  const receipt = basket.pending?.find(order => order.id === id);
  if (!receipt) return basket;
  // Two invoices may refer to the same units. Deduct them once from the cart
  // and from every overlapping claim, preserving additions after submission.
  const remaining = (lines:Line[]) => paid ? lines.flatMap(line => {
    const item = receipt.items.find(other => sameVariant(other,line));
    const quantity = line.quantity - (item?.quantity ?? 0);
    return quantity > 0 ? [{...line,quantity}] : [];
  }) : lines;
  const pending = basket.pending?.filter(order => order.id !== id)
    .map(order => ({...order,items:remaining(order.items)})).filter(order => order.items.length);
  const submitting = basket.submitting && {...basket.submitting,items:remaining(basket.submitting.items)};
  const preparing = basket.preparing && {...basket.preparing,items:remaining(basket.preparing.items)};
  const interrupted = basket.interrupted?.map(a => ({...a,items:remaining(a.items)}));
  return {...basket,cart:remaining(basket.cart),pending,submitting,interrupted,preparing};
}

export function mergeLines(cart: Line[], item: Line) {
  const same = (line: Line) => sameVariant(line,item);
  if (!cart.some(same)) return [...cart, item];
  return cart.map(line => same(line) ? {...line, quantity: Math.min(10,line.quantity+item.quantity)} : line);
}

// IndexedDB serializes read/write transactions across renderer processes.
// localStorage can still show a stale snapshot after another tab releases a lock.
let database: ReturnType<typeof openDB> | undefined;
function baskets() {
  return database ??= openDB("reflex-web-baskets",1,{
    upgrade(db) { db.createObjectStore("baskets"); },
    terminated() { database = undefined; },
  }).catch(error => { database = undefined; throw error; });
}

function decode(key:string, value:unknown): Basket {
  if (value !== undefined) return saved.parse(value);
  const legacy = localStorage.getItem(key);
  return legacy ? saved.parse(JSON.parse(legacy)) : {cart:[],favorites:[]};
}

export async function readBasket(key:string):Promise<Basket> {
  const db = await baskets();
  return decode(key,await db.get("baskets",key));
}

function committed(key:string) {
  // Only discard a legacy copy after the durable write. Notifications are
  // optional since tabs also refresh on focus.
  try { localStorage.removeItem(key); } catch { /* storage blocked */ }
  try {
    const channel = new BroadcastChannel(key);
    channel.postMessage("changed");
    channel.close();
  } catch { /* unsupported browser */ }
}

type BasketStore = IDBPObjectStore<unknown,["baskets"],"baskets","readwrite">;

async function transact<T>(operation:(store:BasketStore) => Promise<T>) {
  const tx = (await baskets()).transaction("baskets","readwrite");
  try {
    const value = await operation(tx.store);
    await tx.done;
    return value;
  } catch (error) {
    // A synchronous exception on the second write must roll back the first.
    try { tx.abort(); } catch { /* already aborted */ }
    await tx.done.catch(() => {});
    throw error;
  }
}

export const cartLimit = 50;

export async function importGuest(prefix:string, uid:string, current:()=>boolean) {
  const key = prefix + uid;
  const result = await transact(async store => {
    const [from,to] = await Promise.all([store.get(prefix),store.get(key)]);
    if (!current()) return;
    const guest = decode(prefix,from);
    if (!guest.cart.length && !guest.favorites.length) return;
    const own = decode(key,to);
    const cart = guest.cart.reduce(mergeLines, own.cart);
    const units = (lines:Line[]) => lines.reduce((n,item) => n + item.quantity,0);
    if (cart.length > cartLimit || units(cart) !== units(guest.cart) + units(own.cart)) {
      return "Сагс дүүрсэн тул зочны сагсыг тусад нь хадгаллаа.";
    }
    const favorites = [...new Set([...own.favorites, ...guest.favorites])];
    // Write an empty guest record so a legacy basket cannot be imported twice.
    await store.put({...own,cart,favorites},key);
    await store.put({cart:[],favorites:[]},prefix);
    if (!current()) throw Error("Нэвтрэлт өөрчлөгдсөн байна");
    return true;
  });
  if (result !== true) return result ?? "";
  committed(key);
  committed(prefix);
  return "";
}

// Use the API's canonical checkout body. Keep only the digest locally, never the address or notes.
export function checkoutBody(data:Checkout) {
  return QPayCheckoutRequestSchema.parse(data.couponIds?.length ? data : {...data,couponIds:undefined});
}

export async function checkoutHash(data:Checkout) {
  const canonical = JSON.stringify(checkoutBody(data),(_,value) =>
    value && typeof value === "object" && !Array.isArray(value)
      ? Object.fromEntries(Object.keys(value).sort().map(key => [key,value[key]])) : value);
  return digestText(canonical);
}

async function digestText(value:string) {
  const digest = await crypto.subtle.digest("SHA-256",new TextEncoder().encode(value));
  return Array.from(new Uint8Array(digest),n => n.toString(16).padStart(2,"0")).join("");
}

// The mobile API stores a request digest but its retry-key mapping is private.
// Include a public per-attempt reference in that digest, never the retry key.
export async function checkoutReference(key:string) {
  return "[WEB-" + (await digestText("reflex-web:" + key)).slice(0,20).toUpperCase() + "]";
}

export async function referencedCheckout(data:Checkout,key:string):Promise<Checkout> {
  const reference = await checkoutReference(key);
  return {...data,notes:data.notes ? data.notes + "\n" + reference : reference};
}

export async function matchesAttempt(api:StoreApi,uid:string,order:Order,attempt:Basket["submitting"]) {
  // Match the specific checkout, even if the device clock is wrong.
  if (!attempt?.items.length || !attempt.hash || order.userId !== uid) return false;
  if (!api.demo && order.notes?.split("\n").at(-1) !== await checkoutReference(attempt.token)) return false;
  return api.verifyCheckout(order.id,uid,attempt.token,attempt.hash);
}

export async function editBasket(key:string,active:()=>boolean,
  update:(basket:Basket)=>Basket, publish:(basket:Basket)=>void) {
  const {next,changed} = await transact(async store => {
    const value = await store.get(key);
    if (!active()) throw Error("Нэвтрэлт өөрчлөгдсөн байна");
    const current = decode(key,value);
    const next = update(current);
    if (next !== current) await store.put(next,key);
    return {next,changed:next !== current};
  });
  if (changed) committed(key);
  if (!active()) throw Error("Нэвтрэлт өөрчлөгдсөн байна");
  publish(next);
  return next;
}
