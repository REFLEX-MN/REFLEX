import { CheckoutItemRequestSchema, QPayCheckoutRequestSchema, type Order } from "@reflex/contracts";
import { z } from "zod";
import type { Checkout, Line, StoreApi } from "./types";

const receipt = z.object({id:z.string(), items:CheckoutItemRequestSchema.array(), createdAt:z.string()});
const tracking = z.object({token:z.string(),items:CheckoutItemRequestSchema.array()});
const saved = z.object({
  cart: CheckoutItemRequestSchema.array(), favorites: z.string().array(),
  preparing: tracking.optional(),
  submitting: tracking.extend({hash:z.string().optional(),started:z.number().optional()}).optional(),
  // Older storefront builds stored a single receipt.
  pending: z.union([receipt.array(),receipt.transform(value => [value])]).optional(),
});
export type Basket = z.infer<typeof saved>;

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
  return {...basket,cart,submitting,preparing,pending};
}

// Preserve edits to the previous attempt until we know whether this is a replay.
export function trackCheckout(basket:Basket, key:string, hash?:string): Basket {
  if (!basket.preparing) throw Error("Захиалгыг дахин шалгана уу.");
  const submitting = basket.submitting?.token === key
    ? basket.submitting : {token:key,items:basket.preparing.items,hash,started:Date.now()};
  return {...basket,preparing:undefined,submitting};
}

export function attachReceipt(basket:Basket, order:Pick<Order,"id"|"createdAt">): Basket {
  const items = basket.submitting?.items;
  const pending = basket.pending ?? [];
  if (!items?.length || pending.some(entry => entry.id === order.id)) return {...basket,submitting:undefined};
  return {...basket,submitting:undefined,pending:[...pending,{id:order.id,createdAt:order.createdAt,items}]};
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
  return {...basket,cart:remaining(basket.cart),pending,submitting,preparing};
}

export function mergeLines(cart: Line[], item: Line) {
  const same = (line: Line) => sameVariant(line,item);
  if (!cart.some(same)) return [...cart, item];
  return cart.map(line => same(line) ? {...line, quantity: Math.min(10,line.quantity+item.quantity)} : line);
}

function load(key:string): Basket {
  const value = localStorage.getItem(key);
  return value ? saved.parse(JSON.parse(value)) : {cart:[],favorites:[]};
}

export function readBasket(key: string): Basket {
  try { return load(key); }
  catch { return {cart: [], favorites: []}; }
}

export const cartLimit = 50;

export async function importGuest(prefix:string, uid:string, current:()=>boolean) {
  // Serialize both keys across tabs. Never truncate the guest basket on a partial fit.
  if (!localStorage.getItem(prefix)) return "";
  return navigator.locks.request(prefix, () => {
    if (!current()) return "";
    const guest = load(prefix);
    if (!guest.cart.length && !guest.favorites.length) return "";
    const own = load(prefix + uid);
    const cart = guest.cart.reduce(mergeLines, own.cart);
    const units = (lines:Line[]) => lines.reduce((n,item) => n + item.quantity,0);
    if (cart.length > cartLimit || units(cart) !== units(guest.cart) + units(own.cart)) {
      return "Сагс дүүрсэн тул зочны сагсыг тусад нь хадгаллаа.";
    }
    const favorites = [...new Set([...own.favorites, ...guest.favorites])];
    localStorage.setItem(prefix + uid, JSON.stringify({...own,cart,favorites}));
    localStorage.removeItem(prefix);
    return "";
  });
}

// Use the API's canonical checkout body. Keep only the digest locally, never the address or notes.
export function checkoutBody(data:Checkout) {
  return QPayCheckoutRequestSchema.parse(data.couponIds?.length ? data : {...data,couponIds:undefined});
}

export async function checkoutHash(data:Checkout) {
  const canonical = JSON.stringify(checkoutBody(data),(_,value) =>
    value && typeof value === "object" && !Array.isArray(value)
      ? Object.fromEntries(Object.keys(value).sort().map(key => [key,value[key]])) : value);
  const digest = await crypto.subtle.digest("SHA-256",new TextEncoder().encode(canonical));
  return Array.from(new Uint8Array(digest),n => n.toString(16).padStart(2,"0")).join("");
}

export async function matchesAttempt(api:StoreApi,uid:string,order:Order,attempt:Basket["submitting"]) {
  if (!attempt?.items.length || !attempt.hash || !attempt.started || order.userId !== uid) return false;
  const elapsed = Date.parse(order.createdAt) - attempt.started;
  if (!(elapsed >= 0 && elapsed <= 15 * 60_000)) return false;
  return api.verifyCheckout(order.id,uid,attempt.token,attempt.hash);
}

// Share a lock with guest import. Read and apply the operation inside it, so
// queued changes work on the newest cart, favorites and receipt history.
export async function editBasket(prefix:string,key:string,active:()=>boolean,
  update:(basket:Basket)=>Basket, publish:(basket:Basket)=>void) {
  return navigator.locks.request(prefix,() => {
    if (!active()) throw Error("Нэвтрэлт өөрчлөгдсөн байна");
    const current = load(key);
    const next = update(current);
    if (next !== current) localStorage.setItem(key,JSON.stringify(next));
    publish(next);
    return next;
  });
}
