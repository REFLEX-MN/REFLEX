import { createContext, useContext } from "react";
import type { StoreApi, Line, Catalog } from "./types";
import type { Address, Order, UserProfile, Coupon } from "@reflex/contracts";

export interface Store extends Catalog {
  api: StoreApi;
  phone: boolean;
  searchKey: string;
  user: UserProfile | null;
  coupons: Coupon[];
  cart: Line[];
  setCart: (items: Line[]) => void;
  saveAddresses: (addresses: Address[]) => Promise<void>;
  beginCheckout: (items:Line[] | null) => Promise<((order:Order) => void) | undefined>;
  recoverCart: (order:Order) => (() => void) | undefined;
  add: (line: Line) => boolean;
  favorites: string[];
  toggle: (productId: string) => void;
  notify: (message: string) => void;
  refresh: () => Promise<void>;
  login: () => void;
  loginForCoupon: (id: string) => void;
}
export const StoreContext = createContext<Store | null>(null);
export function useStore() {
  const store = useContext(StoreContext);
  if (!store) throw Error("Store missing");
  return store;
}
