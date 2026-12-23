import { afterEach, beforeEach, expect, test, vi } from "vitest";
import type { Catalog, Checkout, StoreApi } from "./types";
import { createDemoApi } from "./demo";

const catalog: Catalog = {
  products: [{
    id: "jacket", name: "Хүрэм", description: "", price: 180000, salePrice: 150000,
    sizes: ["M"], colors: ["Хар", "Цагаан"], stock: { M: 2 }, images: [],
    status: "active", sortOrder: 0, featured: false, isNewArrival: true,
    createdAt: "2025-01-01T00:00:00Z", updatedAt: "2025-01-01T00:00:00Z",
  }],
  categories: [], campaigns: [],
};
const line = { productId: "jacket", color: "Хар", size: "M", quantity: 2 };
const cart: Checkout = { items: [line], deliveryOption: "pickup" };
const api = createDemoApi(catalog);

async function login(store: StoreApi, phone: string) {
  const confirm = await store.sendCode(phone, {} as HTMLElement);
  await confirm("123456");
}

beforeEach(async () => {
  const data = new Map<string, string>();
  vi.stubGlobal("localStorage", {
    getItem: (key: string) => data.get(key) ?? null,
    setItem: (key: string, value: string) => data.set(key, value),
    removeItem: (key: string) => data.delete(key),
  });
  vi.useFakeTimers();
  await login(api, "99112233");
});

afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

test("quote and checkout agree, retries and simulated payment settle coupons only once", async () => {
  await api.claim("welcome");
  await api.claim("shipping");
  const delivery: Checkout = {
    ...cart, deliveryOption: "delivery", deliveryAddress: {
      id: "1", city: "Улаанбаатар", district: "Баянзүрх", districtId: 1, khoroo: "1",
      horooId: 101, building: "2", apartment: "3", isDefault: true,
    },
  };
  const quote = await api.quote(delivery);
  expect(quote).toMatchObject({ subtotal: 300000, total: 285000, deliveryFee: 0, discount: 15000 });
  const request = { ...delivery, couponIds: quote.appliedCoupons.map(c => c.couponId) };
  const order = await api.checkout(request, "key", "demo-99112233");
  expect(order).toMatchObject(quote);
  expect(await api.checkout(request, "key", "demo-99112233")).toEqual(order);
  await expect(api.checkout(cart, "key", "demo-99112233")).rejects.toThrow();
  await api.simulatePayment!(order.id);
  await api.simulatePayment!(order.id);
  expect(await api.notifications()).toHaveLength(1);
  expect(await api.orders(false)).toHaveLength(1);
  expect((await api.quote(delivery)).total).toBe(306000);
  await expect(api.orderAction(order.id, "cancel")).rejects.toThrow();
  vi.advanceTimersByTime(3 * 60_000);
  await api.orderAction(order.id, "archive");
  expect(await api.orders(false)).toHaveLength(0);
  expect((await api.orders(true))[0].status).toBe("delivered");
});

test("replacement invoices and expiry prevent stale payment without consuming coupons", async () => {
  await api.claim("welcome");
  const request = { ...cart, couponIds: ["welcome"] };
  const original = await api.checkout(request, "one", "demo-99112233");
  const replacement = await api.checkout(request, "two", "demo-99112233");
  await expect(api.simulatePayment!(original.id)).rejects.toThrow();
  vi.advanceTimersByTime(15 * 60_000);
  expect((await api.payment(replacement.id)).paymentStatus).toBe("expired");
  await expect(api.simulatePayment!(replacement.id)).rejects.toThrow();
  expect((await api.quote(request)).discount).toBe(15000);
  vi.advanceTimersByTime(30 * 24 * 60 * 60_000);
  await expect(api.quote(request)).rejects.toThrow();
});

test("stock is shared across colors and a rejected cart leaves no order", async () => {
  await expect(api.checkout({ ...cart, items: [line, { ...line, color: "Цагаан" }] }, "key", "demo-99112233")).rejects.toThrow();
  expect(await api.orders(false)).toEqual([]);
});

test("a second account cannot read previous orders and original account survives reload", async () => {
  const original = await api.checkout(cart, "key", "demo-99112233");
  await api.signOut();
  await login(api, "88112233");
  await expect(api.order(original.id)).rejects.toThrow();
  const reloaded = createDemoApi(catalog);
  await login(reloaded, "99112233");
  expect(await reloaded.orders(false)).toEqual([original]);
});
