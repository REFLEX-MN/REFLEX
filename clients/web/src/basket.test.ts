import {expect, test} from "vitest";
import {changeCart, settleBasket} from "./basket";

test("paid quantities exclude units added later or removed and re-added", () => {
  const item = {productId:"shirt",size:"M",color:"red",quantity:2};
  const other = {...item,color:"black"};
  const cart = [item,other];
  const basket = {cart, favorites:[],pending:{id:"order",createdAt:"2026-01-01T00:00:00Z",items:cart}};
  const edited = changeCart(changeCart(basket,[{...item, quantity:1}]),cart);
  expect(settleBasket(edited,true).cart).toEqual([{...item,quantity:1},other]);
  expect(settleBasket(edited,false).cart).toEqual(cart);
});

test("removing and re-adding a variant before an invoice returns protects the new unit", () => {
  const first = {productId:"coat",size:"M",quantity:1};
  const other = {productId:"shoe",size:"42",quantity:2};
  const cart = [first,other];
  const basket = {cart,favorites:[],submitting:{token:"attempt",started:1,items:cart,original:cart}};
  const edited = changeCart(changeCart(basket,[{...other,quantity:1}]),cart);
  expect(edited.submitting?.items).toEqual([{...other,quantity:1}]);
});
