import { checkAddresses } from "./addresses";
import type {
  Coupon, NotificationPreference, NotificationRecord, Order, OrderItem,
  OrderQuoteResponse, ProductReview, UserProfile,
} from "@reflex/contracts";
import { price, stock } from "./pricing";
import type { Alert, Catalog, Checkout, StoreApi } from "./types";

const sessionKey = "reflex.demo.v1";
const minute = 60_000;
const timestamp = (delay = 0) => new Date(Date.now() + delay).toISOString();
const districts = ["Баянзүрх", "Баянгол", "Сүхбаатар", "Хан-Уул", "Сонгинохайрхан", "Чингэлтэй"]
  .map((name, i) => ({ name, id: i + 1, code: String(i + 1) }));

interface Account {
  profile: UserProfile;
  preferences: NotificationPreference;
  orders: Order[];
  attempts: { key: string; id: string; request: string }[];
  coupons: Coupon[];
  alerts: Alert[];
  notifications: NotificationRecord[];
  reviews: ProductReview[];
  feedback: Parameters<StoreApi["feedback"]>[0][];
}

function offers(): Coupon[] {
  const dates = { startsAt: timestamp(), endsAt: timestamp(30 * 24 * 60 * minute) };
  return [
    { ...dates, id: "welcome", title: "15,000₮ хөнгөлөлт", minSubtotal: 150000,
      type: "amount_off", amount: 15000, claimStatus: "none", soldOut: false },
    { ...dates, id: "shipping", title: "Үнэгүй хүргэлт", minSubtotal: 250000,
      type: "free_delivery", amount: 0, claimStatus: "none", soldOut: false },
  ];
}

function findOrder(account: Account, id: string) {
  const order = account.orders.find(o => o.id === id);
  if (!order) throw Error("Захиалга олдсонгүй.");
  return order;
}

function cancel(order: Order) {
  order.status = "cancelled";
  order.paymentStatus = "expired";
  order.updatedAt = timestamp();
  if (order.paymentSession) order.paymentSession.status = "expired";
}

// Advance demo fulfillment on read, with no background timers or network traffic.
function advance(order: Order) {
  const session = order.paymentSession;
  if (!session || order.status === "cancelled") return;
  if (session.status === "awaiting_payment" && session.expiresAt && Date.parse(session.expiresAt) <= Date.now()) {
    cancel(order);
  }
  if (session.status === "paid") {
    const elapsed = (Date.now() - Date.parse(session.updatedAt)) / minute;
    if (elapsed >= 1) order.status = elapsed >= 3 ? "delivered" : elapsed >= 2 ? "shipped" : "processing";
  }
}

function calculate(catalog: Catalog, account: Account, request: Checkout) {
  if (!request.items.length || request.items.length > 50) throw Error("Сагсаа шалгана уу.");
  const quantities = new Map<string, number>();
  const items: OrderItem[] = request.items.map(line => {
    const product = catalog.products.find(p => p.id === line.productId && p.status === "active");
    if (!product || !product.sizes.includes(line.size) ||
        (product.colors.length && !product.colors.includes(line.color ?? ""))) {
      throw Error("Барааны хэмжээ, өнгийг шалгана уу.");
    }
    // Different colors share the same size-level inventory.
    const key = JSON.stringify([line.productId, line.size]);
    const units = (quantities.get(key) ?? 0) + line.quantity;
    if (!Number.isInteger(line.quantity) || line.quantity < 1 || line.quantity > 10 ||
        units > stock(product, line.size)) throw Error("Барааны үлдэгдэл хүрэлцэхгүй байна.");
    quantities.set(key, units);
    return {
      ...line, productName: product.name, productImageUrl: product.images[0]?.url, unitPrice: price(product),
    };
  });
  const subtotal = items.reduce((sum, item) => sum + item.quantity * item.unitPrice, 0);
  const eligible = account.coupons.filter(c => c.claimStatus === "claimed" &&
    subtotal >= c.minSubtotal && (c.type === "amount_off" || request.deliveryOption === "delivery"));
  const coupons = eligible.filter(c => !request.couponIds || request.couponIds.includes(c.id));
  if (request.couponIds && coupons.length !== request.couponIds.length) throw Error("Купон ашиглах боломжгүй байна.");
  let discount = 0;
  let deliveryFee = request.deliveryOption === "delivery" ? 6000 : 0;
  const appliedCoupons = coupons.map(({ id, type, title, amount }) => {
    if (type === "amount_off") discount = Math.min(amount, subtotal);
    else {
      amount = deliveryFee;
      deliveryFee = 0;
    }
    return { couponId: id, type, title, amount };
  });
  const quote: OrderQuoteResponse = {
    subtotal, discount, deliveryFee, total: subtotal - discount + deliveryFee, appliedCoupons,
  };
  return { quote, items };
}

export function createDemoApi(catalog: Catalog): StoreApi {
  const watchers = new Set<(uid: string | null) => void>();
  function uid() {
    try { return localStorage.getItem(sessionKey); }
    catch { return null; }
  }
  const broadcast = () => watchers.forEach(fn => fn(uid()));
  const save = (account: Account) =>
    localStorage.setItem(sessionKey + "." + account.profile.id, JSON.stringify(account));

  function load(): Account {
    const id = uid();
    const raw = id && localStorage.getItem(sessionKey + "." + id);
    if (!raw) throw Error("Нэвтэрнэ үү.");
    const account: Account = JSON.parse(raw);
    account.orders.forEach(advance);
    account.coupons = account.coupons.filter(c => Date.parse(c.endsAt) > Date.now());
    return account;
  }

  function change<T>(update: (account: Account) => T): T {
    const account = load();
    const result = update(account);
    save(account);
    return result;
  }

  return {
    demo: true,
    async admin(id) {
      const { demoAdmin } = await import("./admin/demo");
      return demoAdmin(id, uid, catalog);
    },
    watchUser(fn) {
      watchers.add(fn);
      fn(uid());
      const sync = (event: StorageEvent) => { if (event.key === sessionKey) fn(uid()); };
      window.addEventListener("storage", sync);
      return () => {
        watchers.delete(fn);
        window.removeEventListener("storage", sync);
      };
    },
    async sendCode(phone) {
      if (!/^\d{8}$/.test(phone)) throw Error("Утасны дугаараа шалгана уу.");
      return async code => {
        if (code !== "123456") throw Error("Код буруу байна.");
        const id = "demo-" + phone;
        if (!localStorage.getItem(sessionKey + "." + id)) {
          save({
            profile: { id, phone, role: "customer", addresses: [], createdAt: timestamp(), updatedAt: timestamp() },
            preferences: { userId: id, orderUpdates: true, promotions: true, newArrivals: false, updatedAt: timestamp() },
            coupons: offers(), alerts: [], notifications: [], feedback: [], reviews: [], orders: [], attempts: [],
          });
        }
        localStorage.setItem(sessionKey, id);
        broadcast();
      };
    },
    async signOut() {
      localStorage.removeItem(sessionKey);
      broadcast();
    },
    catalog: async () => catalog,
    profile: async () => load().profile,
    updateProfile: async data => change(a => Object.assign(a.profile, data, { updatedAt: timestamp() })),
    addresses: async (addresses,owner,expected) => change(a => {
      if (a.profile.id !== owner) throw Error("Нэвтрэлт өөрчлөгдсөн байна");
      checkAddresses(a.profile.addresses,expected);
      if (addresses.length > 10) throw Error("10 хүртэл хаяг хадгалах боломжтой.");
      a.profile.addresses = addresses;
      a.profile.updatedAt = timestamp();
      return addresses;
    }),
    geo: async () => ({
      duuregList: districts,
      horooList: districts.flatMap(district => Array.from({ length: 20 }, (_, i) => ({
        duuregId: district.id, code: String(i + 1), name: String(i + 1), id: district.id * 100 + i + 1,
      }))),
    }),
    coupons: async () => uid() ? load().coupons : offers(),
    claim: async id => change(a => {
      const coupon = a.coupons.find(c => c.id === id);
      if (!coupon || coupon.claimStatus === "used") throw Error("Купон авах боломжгүй байна.");
      coupon.claimStatus = "claimed";
      return coupon;
    }),
    quote: async request => calculate(catalog, load(), request).quote,
    checkout: async (request, key, owner, dispatched) => change(a => {
      dispatched?.();
      if (a.profile.id !== owner) throw Error("Нэвтрэлт өөрчлөгдсөн байна");
      const previous = a.attempts.find(attempt => attempt.key === key);
      if (previous) {
        if (previous.request !== JSON.stringify(request)) throw Error("Захиалгын мэдээлэл өөрчлөгдсөн байна.");
        return findOrder(a, previous.id);
      }
      if (request.deliveryOption === "delivery" && !request.deliveryAddress) throw Error("Хүргэлтийн хаяг оруулна уу.");
      const { quote, items } = calculate(catalog, a, { ...request, couponIds: request.couponIds ?? [] });
      for (const order of a.orders) {
        if (order.paymentStatus === "awaiting_payment") cancel(order);
      }
      const id = crypto.randomUUID();
      const order: Order = {
        ...quote, id, userId: a.profile.id, phone: a.profile.phone!, items, status: "pending",
        deliveryOption: request.deliveryOption, deliveryAddress: request.deliveryAddress, notes: request.notes,
        paymentMethod: "qpay", paymentStatus: "awaiting_payment", createdAt: timestamp(), updatedAt: timestamp(),
        paymentSession: { provider: "qpay", status: "awaiting_payment", invoiceId: id, deepLinks: [],
          expiresAt: timestamp(15 * minute), updatedAt: timestamp() },
      };
      a.orders.unshift(order);
      a.attempts.push({ key, id, request: JSON.stringify(request) });
      return order;
    }),
    verifyCheckout: async (id,owner,key) => uid() === owner &&
      load().attempts.some(attempt => attempt.id === id && attempt.key === key),
    orders: async archived => load().orders.filter(order => Boolean(order.customerArchivedAt) === archived),
    order: async id => findOrder(load(), id),
    payment: async id => findOrder(load(), id),
    simulatePayment: async id => change(a => {
      const order = findOrder(a, id);
      if (order.paymentStatus === "paid") return order;
      if (order.paymentStatus !== "awaiting_payment" || !order.paymentSession) throw Error("Нэхэмжлэх хүчингүй байна.");
      order.status = "confirmed";
      order.paymentStatus = "paid";
      order.updatedAt = timestamp();
      Object.assign(order.paymentSession, { status: "paid", paidAmount: order.total, updatedAt: order.updatedAt });
      for (const c of a.coupons) {
        if (order.appliedCoupons.some(item => item.couponId === c.id)) c.claimStatus = "used";
      }
      if (a.preferences.orderUpdates) a.notifications.unshift({
        id: crypto.randomUUID(), userId: a.profile.id, type: "order_update", title: "Захиалга баталгаажлаа",
        body: "Туршилтын төлбөр амжилттай.", payload: { orderId: id }, isRead: false, createdAt: timestamp(),
      });
      return order;
    }),
    orderAction: async (id, action) => change(a => {
      const order = findOrder(a, id);
      if (action === "cancel") {
        if (order.paymentStatus === "paid") throw Error("Төлсөн захиалгыг цуцлах боломжгүй.");
        cancel(order);
      } else {
        if (order.status !== "delivered") throw Error("Хүргэгдсэн захиалгыг архивлах боломжтой.");
        order.customerArchivedAt = action === "archive" ? timestamp() : null;
      }
      return order;
    }),
    reviews: async id => uid() ? load().reviews.filter(r => r.productId === id && r.status === "approved") : [],
    review: async data => change(a => {
      if (a.reviews.some(r => r.productId === data.productId)) throw Error("Та сэтгэгдлээ илгээсэн байна.");
      const review: ProductReview = {
        ...data, id: crypto.randomUUID(), userId: a.profile.id, createdAt: timestamp(), updatedAt: timestamp(),
        status: "pending", isVerifiedPurchase: a.orders.some(order => order.status === "delivered" &&
          order.items.some(item => item.productId === data.productId)),
      };
      a.reviews.push(review);
      return review;
    }),
    alerts: async () => load().alerts,
    alert: async (productId, size, subscribe) => change(a => {
      a.alerts = a.alerts.filter(alert => alert.productId !== productId || alert.size !== size);
      if (subscribe) a.alerts.push({ productId, size, status: "active" });
    }),
    notifications: async () => load().notifications,
    read: async id => change(a => {
      const notice = a.notifications.find(n => n.id === id);
      if (notice) notice.isRead = true;
    }),
    preferences: async () => load().preferences,
    updatePreferences: async data => change(a => Object.assign(a.preferences, data, { updatedAt: timestamp() })),
    feedback: async data => change(a => { a.feedback.push(data); }),
  };
}
