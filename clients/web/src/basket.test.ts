import {expect, test, vi} from "vitest";
import {attachReceipt, changeCart, checkoutHash, importGuest, settleBasket, trackCheckout} from "./basket";

test("paid quantities exclude units added later or removed and re-added", () => {
  const item = {productId:"shirt",size:"M",color:"red",quantity:2};
  const other = {...item,color:"black"};
  const cart = [item,other];
  const basket = {cart, favorites:[],pending:[{id:"order",createdAt:"2026-01-01T00:00:00Z",items:cart}]};
  const edited = changeCart(changeCart(basket,[{...item, quantity:1}]),cart);
  expect(settleBasket(edited,"order",true).cart).toEqual([{...item,quantity:1},other]);
  expect(settleBasket(edited,"order",false).cart).toEqual(cart);
});

test("removing and re-adding a variant before an invoice returns protects the new unit", () => {
  const first = {productId:"coat",size:"M",quantity:1};
  const other = {productId:"shoe",size:"42",quantity:2};
  const cart = [first,other];
  const basket = {cart,favorites:[],submitting:{token:"attempt",items:cart}};
  const edited = changeCart(changeCart(basket,[{...other,quantity:1}]),cart);
  expect(edited.submitting?.items).toEqual([{...other,quantity:1}]);
});

test("a replacement invoice retains the first receipt and cannot deduct the same units twice", () => {
  const item = {productId:"coat",size:"M",quantity:1};
  const cart = [{...item,quantity:2}];
  const createdAt = "2026-01-01T00:00:00Z";
  const basket = attachReceipt({cart,favorites:[],pending:[{id:"first",createdAt,items:[item]}],
    submitting:{token:"attempt",items:cart}}, {id:"second",createdAt});
  const edited = changeCart(basket,[{...item,quantity:3}]);
  const firstPaid = settleBasket(edited,"first",true);
  expect(firstPaid.cart[0].quantity).toBe(2);
  expect(settleBasket(firstPaid,"second",true).cart).toEqual([item]);
  expect(settleBasket(settleBasket(edited,"second",false),"first",true).cart).toEqual(firstPaid.cart);
});

test("a lost-response retry keeps prior removals, while a new key tracks the new units", () => {
  const cart = [{productId:"coat",size:"M",quantity:1}];
  const prior = {cart,favorites:[],submitting:{token:"first",items:cart}};
  const edited = changeCart(changeCart(prior,[]),cart);
  const retry = {...edited,preparing:{token:"draft",items:cart}};
  const receipt = {id:"order",createdAt:"2026-01-01T00:00:00Z"};
  const replay = attachReceipt(trackCheckout(retry,"first"),receipt);
  expect(settleBasket(replay,receipt.id,true).cart).toEqual(cart);
  const fresh = attachReceipt(trackCheckout(retry,"second"),receipt);
  expect(settleBasket(fresh,receipt.id,true).cart).toEqual([]);
});

test("checkout recovery matches the API canonical request digest", async () => {
  // Fixture from the backend's hashValue(canonicalJsonStringify(parsedBody)).
  const hash = await checkoutHash({items:[{productId:"coat",size:"M",quantity:1}],
    deliveryOption:"pickup",deliveryAddress:null,notes:null,couponIds:[]});
  expect(hash).toBe("bf6d4f80c4369c300f9baf4622ecb4243d6a4cfba7e2f21f23e14eb9f1d78970");
});

test("a superseded login leaves a queued guest import untouched", async () => {
  const storage = {getItem:vi.fn(() => '{"cart":[],"favorites":["coat"]}'),setItem:vi.fn(),removeItem:vi.fn()};
  let active = true;
  vi.stubGlobal("localStorage",storage);
  vi.stubGlobal("navigator",{locks:{request:async (_:string,action:()=>string) => {
    active = false;
    return action();
  }}});
  try {
    await importGuest("guest","old-user",() => active);
    expect(storage.setItem).not.toHaveBeenCalled();
    expect(storage.removeItem).not.toHaveBeenCalled();
  } finally { vi.unstubAllGlobals(); }
});
