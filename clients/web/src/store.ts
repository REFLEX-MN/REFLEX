import { createContext, useContext } from "react";
import type { StoreApi, Line, Catalog, Checkout } from "./types";
import type { Address, Order, UserProfile, Coupon } from "@reflex/contracts";

export interface Store extends Catalog {
  api: StoreApi;
  phone: boolean;
  searchKey: string;
  tabPath: (path:string) => string;
  user: UserProfile | null;
  coupons: Coupon[];
  cart: Line[];
  changeLine: (item:Line, delta:-1|0|1) => void;
  recoveryKey?: string;
  canRecover: (order:Order) => Promise<boolean>;
  recover: (order:Order) => Promise<void>;
  saveAddresses: (addresses: Address[]) => Promise<void>;
  canResumeInvoice: (order:Order) => boolean;
  resumeInvoice: (id:string) => Promise<Order>;
  checkout: (data:Checkout, direct:string|false, checkPrice:()=>void) => Promise<Order>;
  add: (line: Line) => Promise<boolean>;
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
