import type { OrderQuoteResponse, Product } from "@reflex/contracts";
import type { Checkout } from "./types";

export const deliveryFeeMnt = 6000;
export const money = (amount: number) => amount.toLocaleString("en-US") + "₮";
export function price(product: Product, now = Date.now()) {
  const { salePrice, saleEndsAt } = product;
  return salePrice != null && salePrice < product.price && (!saleEndsAt || Date.parse(saleEndsAt) > now)
    ? salePrice : product.price;
}
export function stock(product: Product, size: string) {
  return product.stock[size] ?? 0;
}

export function preorder(product: Product) {
  const value = "preorder" in product && product.preorder;
  if (value && typeof value === "object" && "etaMinDays" in value && "etaMaxDays" in value
    && typeof value.etaMinDays === "number" && typeof value.etaMaxDays === "number") {
    return { etaMinDays: value.etaMinDays, etaMaxDays: value.etaMaxDays };
  }
  return null;
}

// Older mobile API deployments price the cart locally until QPay returns the
// actual invoice. Never use this path as a fallback for a rejected server quote.
export function mobileQuote(products: Product[], data: Checkout): OrderQuoteResponse {
  if (data.couponIds?.length) throw Error("Купон ашиглах боломжгүй байна.");
  const quantities = new Map<string,number>();
  let subtotal = 0;
  for (const line of data.items) {
    const product = products.find(p => p.id === line.productId);
    const key = JSON.stringify([line.productId, line.size]);
    const total = (quantities.get(key) ?? 0) + line.quantity;
    if (!product || !product.sizes.includes(line.size) || total > stock(product,line.size)) {
      throw Error("Барааны үлдэгдэл хүрэлцэхгүй байна. Сагсаа шалгана уу.");
    }
    quantities.set(key,total);
    subtotal += price(product) * line.quantity;
  }
  const deliveryFee = data.deliveryOption === "delivery" ? deliveryFeeMnt : 0;
  return {subtotal, deliveryFee, total: subtotal + deliveryFee, appliedCoupons: [], discount: 0};
}
