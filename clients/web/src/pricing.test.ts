import { expect, test } from "vitest";
import { ProductSchema } from "@reflex/contracts";
import { mobileQuote } from "./pricing";

const item = ProductSchema.parse({
  id:"shirt", name:"Цамц", status:"active", price:100000, salePrice:80000,
  sizes:["M"], stock:{M:2}, colors:["Хар","Цагаан"],
  createdAt:"2026-01-01T00:00:00Z", updatedAt:"2026-01-01T00:00:00Z",
});
const line = {productId:item.id, quantity:1, size:"M", color:"Хар"};

test("mobile checkout prices delivery and pickup using the current sale", () => {
  const items = [line,{...line,color:"Цагаан"}];
  expect(mobileQuote([item],{items,deliveryOption:"delivery"})).toMatchObject({
    subtotal:160000,deliveryFee:6000,total:166000,
  });
  const expired = {...item, saleEndsAt:"2026-01-01T00:00:00Z"};
  expect(mobileQuote([expired],{items,deliveryOption:"pickup"})).toMatchObject({
    subtotal:200000,deliveryFee:0,total:200000,
  });
});

test("mobile estimates allow retrying reserved stock but reject invalid variants and coupons", () => {
  const items = [line,{...line,color:"Цагаан",quantity:2}];
  expect(mobileQuote([{...item,stock:{M:0}}],{items,deliveryOption:"delivery"}).total).toBe(246000);
  expect(() => mobileQuote([item],{items:[{...line,size:"S"}],deliveryOption:"delivery"})).toThrow(/үлдэгдэл/);
  expect(() => mobileQuote([item],{items:[line],deliveryOption:"pickup",couponIds:["promo"]})).toThrow(/Купон/);
});

test("a zero sale price uses the regular checkout price", () => {
  expect(mobileQuote([{...item,salePrice:0}],{items:[line],deliveryOption:"pickup"}).total).toBe(100000);
});
