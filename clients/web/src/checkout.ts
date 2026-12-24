import type { Order } from "@reflex/contracts";
import type { Checkout, StoreApi } from "./types";
import { attachReceipt, attempts, checkoutHash, checkoutReference, forgetAttempt, isPaidPurchase, referencedCheckout, trackCheckout, type Basket } from "./basket";
import { RequestError } from "./requestError";

type Context = {
  api: StoreApi;
  uid: string;
  storageKey: string;
  edit: (update:(basket:Basket) => Basket) => Promise<Basket>;
  active: () => boolean;
  remember: (order:Order) => void;
  checkPrice: () => void;
};

function open(order:Order) {
  return order.status !== "cancelled" && ["pending","awaiting_payment"].includes(order.paymentStatus);
}

// QPay may persist a pending order before an invoice exists. That order can
// resume on an exact retry, but there is nothing to pay or cancel yet.
function hasOpenInvoice(order:Order) {
  return order.paymentMethod === "qpay" && order.paymentSession?.invoiceId &&
    order.status !== "delivered" && open(order);
}

async function findAttempt(api:StoreApi,uid:string,orders:Order[],key:string,hash:string) {
  const reference = api.demo ? undefined : await checkoutReference(key);
  for (const order of orders) {
    if (order.userId !== uid || (reference && order.notes?.split("\n").at(-1) !== reference)) continue;
    if (await api.verifyCheckout(order.id,uid,key,hash)) return order;
  }
}

export function commitAttempt(latest:Basket, snapshot:Basket, key:string, hash:string) {
  if (!latest.preparing || latest.preparing.token !== snapshot.preparing?.token ||
      attempts(latest).map(a => a.token).join() !== attempts(snapshot).map(a => a.token).join() ||
      latest.pending?.some(receipt => !snapshot.pending?.some(old => old.id === receipt.id))) {
    throw Error("Захиалгыг дахин шалгана уу.");
  }
  return trackCheckout(latest,key,hash);
}

// Keep ownership through the network call and receipt attachment. Cart edits
// use short IndexedDB transactions and remain available during checkout.
export function placeCheckout(context:Context,data:Checkout,direct:boolean) {
  return navigator.locks.request(context.storageKey + ":checkout",{ifAvailable:true},async lock => {
    if (!lock) throw new RequestError("checkout_in_progress");
    const {api,uid,edit,active,remember,checkPrice} = context;
    if (!active()) throw Error("Нэвтрэлт өөрчлөгдсөн байна");
    const token = crypto.randomUUID();
    const snapshot = direct ? undefined : await edit(basket => {
      if (JSON.stringify(basket.cart) !== JSON.stringify(data.items)) throw Error("Сагс өөрчлөгдсөн байна. Дахин шалгана уу.");
      return {...basket,preparing:{token,items:data.items}};
    });
    // The QPay endpoint closes earlier invoices account-wide, even for Buy
    // Now. Only the verified retry of the very same invoice may bypass this.
    const slot = direct ? context.storageKey + ":direct:" + await checkoutHash(data) : undefined;
    const directKey = slot && sessionStorage.getItem(slot);
    const claims = snapshot ? attempts(snapshot) : [];
    // Only delivered orders can be archived. Check those only for retries.
    const orders = claims.length || directKey
      ? (await Promise.all([api.orders(false),api.orders(true)])).flat()
      : await api.orders(false);
    const bodyFor = async (key:string) => api.demo ? data : referencedCheckout(data,key);
    let key:string = token;
    let retryOrder:string | undefined;
    const closed = new Set<string>();
    if (slot && directKey) {
      const hash = await checkoutHash(await bodyFor(directKey));
      const prior = await findAttempt(api,uid,orders,directKey,hash);
      if (prior && !open(prior)) sessionStorage.removeItem(slot);
      else {
        key = directKey;
        retryOrder = prior?.id;
      }
    }

    for (const receipt of snapshot?.pending ?? []) {
      const prior = orders.find(o => o.id === receipt.id) ?? await api.order(receipt.id);
      if (prior.userId !== uid) throw Error("Нэвтрэлт өөрчлөгдсөн байна");
      remember(prior);
      if (isPaidPurchase(prior)) throw new RequestError("earlier_order_paid",prior.id);
      if (hasOpenInvoice(prior)) throw new RequestError("earlier_order_open",prior.id);
    }
    for (const claim of claims) {
      if (!claim.hash) continue;
      const prior = await findAttempt(api,uid,orders,claim.token,claim.hash);
      if (prior && !open(prior)) {
        if (claim.items.length && isPaidPurchase(prior)) {
          remember(prior);
          throw new RequestError("earlier_order_paid",prior.id);
        }
        closed.add(claim.token);
      } else if (!retryOrder && (prior || key === token) &&
          await checkoutHash(await bodyFor(claim.token)) === claim.hash) {
        key = claim.token;
        retryOrder = prior?.id;
      }
    }

    const unpaid = orders.find(o => o.userId === uid && o.id !== retryOrder && hasOpenInvoice(o));
    if (unpaid) {
      remember(unpaid);
      throw new RequestError("earlier_order_open",unpaid.id);
    }

    // Orders can lag a lost checkout response. An exact retry is idempotent,
    // but another key could invoice the same units after the first order is paid.
    if (claims.some(a => a.hash && a.items.length && a.token !== key && !closed.has(a.token))) {
      throw new RequestError("basket_order_unresolved");
    }

    const body = await bodyFor(key);
    if (snapshot) {
      const hash = await checkoutHash(body);
      await edit(latest => {
        let next = commitAttempt(latest,snapshot,key,hash);
        for (const old of closed) next = forgetAttempt(next,old);
        return next;
      });
    }
    if (!active()) throw Error("Нэвтрэлт өөрчлөгдсөн байна");
    let submitted = false;
    try {
      checkPrice();
      if (slot) sessionStorage.setItem(slot,key);
      submitted = true;
      const order = await api.checkout(body,key,uid);
      if (!active() || order.userId !== uid) throw Error("Нэвтрэлт өөрчлөгдсөн байна");
      if (slot) sessionStorage.removeItem(slot);
      else await edit(latest => attachReceipt(latest,order,key));
      return order;
    } catch (error) {
      // Validation can reject a fresh request before an order exists. A
      // rejection on a retry cannot rule out an earlier lost response.
      const rejected = error instanceof RequestError && (
        /^(delivery_address_|coupon_|product_)/.test(error.code) ||
        ["rate_limited","unauthorized","phone_required","earlier_order_unresolved"].includes(error.code)
      );
      if ((key === token && (!submitted || rejected)) ||
          (error instanceof RequestError && ["checkout_recovery_required","earlier_order_paid"].includes(error.code))) {
        if (slot) sessionStorage.removeItem(slot);
        else await edit(latest => forgetAttempt(latest,key));
      }
      throw error;
    }
  });
}
