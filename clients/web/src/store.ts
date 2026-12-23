import { createContext, useContext } from "react";
import type { StoreApi, Line, Catalog } from "./types";
import type { UserProfile, Coupon } from "@reflex/contracts";

export interface Store extends Catalog {
  api: StoreApi;
  phone: boolean;
  searchKey: string;
  user: UserProfile | null;
  coupons: Coupon[];
  cart: Line[];
  setCart: (items: Line[]) => void;
  trackCheckout: (id:string, createdAt:string, items:Line[]) => void;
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
