import { CheckoutItemRequestSchema, type Order } from "@reflex/contracts";
import { z } from "zod";
import type { Line } from "./types";

const saved = z.object({
  cart: CheckoutItemRequestSchema.array(), favorites: z.string().array(),
  submitting: z.object({token:z.string(), started:z.number(), original:CheckoutItemRequestSchema.array(), items:CheckoutItemRequestSchema.array()}).optional(),
  pending: z.object({id:z.string(), items:CheckoutItemRequestSchema.array(), createdAt:z.string()}).optional(),
});
export type Basket = z.infer<typeof saved>;

function sameVariant(a:Line, b:Line) {
  return a.productId === b.productId && a.size === b.size && (a.color ?? null) === (b.color ?? null);
}

// Never deduct a later addition, even if the original variant was removed and re-added.
export function changeCart(basket:Basket, cart:Line[]): Basket {
  const retained = (items:Line[]) => items.flatMap(item => {
    const line = cart.find(other => sameVariant(other,item));
    return line ? [{...item,quantity:Math.min(item.quantity,line.quantity)}] : [];
  });
  const items = basket.pending && retained(basket.pending.items);
  const submitting = basket.submitting && {...basket.submitting,items:retained(basket.submitting.items)};
  const pending = items?.length && basket.pending ? {...basket.pending,items} : undefined;
  return {...basket,cart,submitting,pending};
}

// A lost response leaves no server order ID. Never infer consent to deduct
// from matching products alone. Only offer explicit cleanup on a matching receipt.
export function matchesSubmission(basket:Basket, order:Order) {
  const attempt = basket.submitting;
  if (!attempt || basket.pending || !attempt.items.length || order.paymentStatus !== "paid") return false;
  const elapsed = Date.parse(order.createdAt) - attempt.started;
  return elapsed >= -60000 && elapsed <= 15 * 60000 && attempt.original.length === order.items.length &&
    attempt.original.every(line => order.items.some(item => sameVariant(line,item) && item.quantity === line.quantity));
}

export function attachReceipt(basket:Basket, order:Order): Basket {
  const items = basket.submitting?.items;
  return {...basket,submitting:undefined,pending:items?.length ? {id:order.id,createdAt:order.createdAt,items} : undefined};
}

export function settleBasket(basket:Basket, paid:boolean): Basket {
  const cart = paid ? basket.cart.flatMap(line => {
    const item = basket.pending?.items.find(other => sameVariant(other,line));
    const quantity = line.quantity - (item?.quantity ?? 0);
    return quantity > 0 ? [{...line,quantity}] : [];
  }) : basket.cart;
  return changeCart({...basket,pending:undefined},cart);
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

export async function importGuest(prefix:string, uid:string) {
  // Serialize both keys across tabs. Never truncate the guest basket on a partial fit.
  if (!localStorage.getItem(prefix)) return "";
  return navigator.locks.request(prefix, () => {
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
