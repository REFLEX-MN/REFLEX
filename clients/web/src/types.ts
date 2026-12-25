import type {
  Address, BoxfoxGeoMetadata, Category, Coupon, NotificationPreference,
  NotificationRecord, Order, OrderQuoteResponse, Product, ProductReview, UserProfile,
  Campaign, QPayCheckoutRequestSchema, ReviewSubmissionSchema, AppFeedbackSubmissionSchema,
} from "@reflex/contracts";
import type { z } from "zod";

export type Checkout = z.infer<typeof QPayCheckoutRequestSchema>;
export type Line = Checkout["items"][number];
export type Alert = { productId: string; size: string; status: string };
export type CatalogProduct = Product & {
  soldCount?: number | null;
  ratingAvg?: number | null;
  ratingCount?: number | null;
  brand?: string | null;
};
export type Catalog = { products: CatalogProduct[]; categories: Category[]; campaigns: Campaign[] };
export interface StoreApi {
  demo: boolean;
  staffClient?: () => StoreApi;
  admin: (uid:string) => Promise<import("./admin/api").AdminApi>;
  watchUser: (fn: (uid: string | null) => void) => () => void;
  sendCode: (phone: string, element: HTMLElement, signal?: AbortSignal) => Promise<(code: string) => Promise<void>>;
  signOut: () => Promise<void>;
  catalog: () => Promise<Catalog>;
  similar?: (id: string) => Promise<string[]>;
  profile: () => Promise<UserProfile>;
  updateProfile: (data: Pick<UserProfile,"fullName" | "email">) => Promise<UserProfile>;
  addresses: (addresses: Address[], uid:string, expected:Address[]) => Promise<Address[]>;
  geo: () => Promise<BoxfoxGeoMetadata>;
  coupons: () => Promise<Coupon[]>;
  claim: (id: string) => Promise<Coupon>;
  quote: (data: Pick<Checkout,"items"|"deliveryOption"|"couponIds">) => Promise<OrderQuoteResponse>;
  checkout: (data: Checkout, key: string, uid: string, dispatched?: () => void) => Promise<Order>;
  originalDelivery?: (id:string, uid:string, key:string, hash:string) => Promise<Pick<Checkout,"deliveryAddress"|"notes">>;
  verifyCheckout: (id:string, uid:string, key:string, hash:string) => Promise<boolean>;
  orders: (archived: boolean) => Promise<Order[]>;
  order: (id: string) => Promise<Order>;
  payment: (id: string) => Promise<Order>;
  simulatePayment?: (id: string) => Promise<Order>;
  orderAction: (id: string, action: "cancel"|"archive"|"unarchive") => Promise<Order>;
  reviews: (productId: string) => Promise<ProductReview[]>;
  review: (data: z.infer<typeof ReviewSubmissionSchema>) => Promise<ProductReview>;
  alerts: () => Promise<Alert[]>;
  alert: (productId: string, size: string, subscribe: boolean) => Promise<unknown>;
  notifications: () => Promise<NotificationRecord[]>;
  read: (id: string) => Promise<unknown>;
  preferences: () => Promise<NotificationPreference>;
  updatePreferences: (data: Pick<NotificationPreference,"orderUpdates"|"promotions"|"newArrivals">) => Promise<NotificationPreference>;
  feedback: (data: z.infer<typeof AppFeedbackSubmissionSchema>) => Promise<unknown>;
}
