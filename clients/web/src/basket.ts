import { CheckoutItemRequestSchema } from "@reflex/contracts";
import { z } from "zod";
import type { Line } from "./types";

const saved = z.object({ cart: CheckoutItemRequestSchema.array(), favorites: z.string().array() });
export type Basket = z.infer<typeof saved>;

export function mergeLines(cart: Line[], item: Line) {
  const same = (line: Line) => line.productId === item.productId && line.size === item.size && line.color === item.color;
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
    cart: guest.cart.reduce(mergeLines, own.cart),
    favorites: [...new Set([...own.favorites, ...guest.favorites])],
  };
  localStorage.setItem(prefix + uid, JSON.stringify(merged));
  localStorage.removeItem(prefix);
}
