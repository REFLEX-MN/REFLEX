import { CheckoutItemRequestSchema } from "@reflex/contracts";
import { z } from "zod";
import type { Line } from "./types";

const saved = z.object({
  cart: CheckoutItemRequestSchema.array(), favorites: z.string().array(),
  pending: z.object({id:z.string(), items:CheckoutItemRequestSchema.array(), createdAt:z.string()}).optional(),
});
export type Basket = z.infer<typeof saved>;

function sameVariant(a:Line, b:Line) {
  return a.productId === b.productId && a.size === b.size && a.color === b.color;
}

// Never deduct a later addition, even if the original variant was removed and re-added.
export function changeCart(basket:Basket, cart:Line[]): Basket {
  if (!basket.pending) return {...basket,cart};
  const items = basket.pending.items.flatMap(item => {
    const line = cart.find(other => sameVariant(other,item));
    return line ? [{...item,quantity:Math.min(item.quantity,line.quantity)}] : [];
  });
  return {...basket,cart,pending:items.length ? {...basket.pending,items} : undefined};
}

export function settleBasket(basket:Basket, paid:boolean): Basket {
  const cart = paid ? basket.cart.flatMap(line => {
    const item = basket.pending?.items.find(other => sameVariant(other,line));
    const quantity = line.quantity - (item?.quantity ?? 0);
    return quantity > 0 ? [{...line,quantity}] : [];
  }) : basket.cart;
  return {...basket,cart,pending:undefined};
}

export function mergeLines(cart: Line[], item: Line) {
  const same = (line: Line) => sameVariant(line,item);
  if (!cart.some(same)) return [...cart, item];
  return cart.map(line => same(line) ? {...line, quantity: Math.min(10,line.quantity+item.quantity)} : line);
}

export function readBasket(key: string): Basket {
  try {
    return saved.parse(JSON.parse(localStorage.getItem(key) ?? "null"));
  } catch {
    return {cart: [], favorites: []};
  }
}

export function importGuest(prefix:string, uid:string) {
  const guest = readBasket(prefix);
  if (!guest.cart.length && !guest.favorites.length) return;
  const own = readBasket(prefix + uid);
  const merged = {
    ...own,
    cart: guest.cart.reduce(mergeLines, own.cart),
    favorites: [...new Set([...own.favorites, ...guest.favorites])],
  };
  localStorage.setItem(prefix + uid, JSON.stringify(merged));
  localStorage.removeItem(prefix);
}
