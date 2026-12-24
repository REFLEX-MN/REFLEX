import type { Order } from "@reflex/contracts";
import type { Checkout, StoreApi } from "./types";
import { attachReceipt, attempts, checkoutBody, checkoutHash, checkoutReference, forgetAttempt, isPaidPurchase, referencedCheckout, retryRecord, trackCheckout, type Basket } from "./basket";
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

export function commitAttempt(latest:Basket, snapshot:Basket, key:string, hash:string, original?:Pick<Checkout,"items"|"couponIds">) {
  if (!latest.preparing || latest.preparing.token !== snapshot.preparing?.token ||
      attempts(latest).map(a => a.token).join() !== attempts(snapshot).map(a => a.token).join() ||
      latest.pending?.some(receipt => !snapshot.pending?.some(old => old.id === receipt.id))) {
    throw Error("Захиалгыг дахин шалгана уу.");
  }
  return trackCheckout(latest,key,hash,original);
}

function readDirect(slot:string) {
  const value = sessionStorage.getItem(slot);
  return value ? retryRecord.parse(JSON.parse(value)) : undefined;
}

// The mobile endpoint may close invoices that became payable on a different
// device after we checked Orders, even if creating the new invoice then fails.
function authorizeReplacement(api:StoreApi) {
  if (!api.demo && !window.confirm("Өөр төхөөрөмж дээр сая үүссэн төлөгдөөгүй QPay нэхэмжлэх байвал цуцлагдана. Шинэ нэхэмжлэх үүсэхгүй байсан ч өмнөхийг сэргээх боломжгүй. Үргэлжлүүлэх үү?")) {
    throw new RequestError("checkout_declined");
  }
}

// Keep ownership through the network call and receipt attachment. Cart edits
// use short IndexedDB transactions and remain available during checkout.
export async function placeCheckout(context:Context,data:Checkout,direct:string|false) {
  return navigator.locks.request(context.storageKey + ":checkout",{ifAvailable:true},async lock => {
    if (!lock) throw new RequestError("checkout_in_progress");
    const {api,uid,edit,active,remember,checkPrice} = context;
    if (!active()) throw Error("Нэвтрэлт өөрчлөгдсөн байна");
    const token = crypto.randomUUID();
    const snapshot = direct ? undefined : await edit(basket => {
      if (JSON.stringify(basket.cart) !== JSON.stringify(data.items)) throw Error("Сагс өөрчлөгдсөн байна. Дахин шалгана уу.");
      return {...basket,preparing:{token,items:data.items}};
    });
    // A new Buy Now navigation is a new purchase, even for the same item.
    // Refreshing or retrying the original history entry keeps its identity.
    const slot = direct ? context.storageKey + ":direct:v2:" + direct : undefined;
    const saved = slot ? readDirect(slot) : undefined;
    const claims = snapshot ? attempts(snapshot) : [];
    // Only delivered orders can be archived. Check those only for retries.
    const orders = claims.length || saved
      ? (await Promise.all([api.orders(false),api.orders(true)])).flat()
      : await api.orders(false);
    const bodyFor = async (key:string) => api.demo ? data : referencedCheckout(data,key);
    let key:string = token;
    let retryOrder:string | undefined;
    const closed = new Set<string>();
    if (slot && saved) {
      const prior = await findAttempt(api,uid,orders,saved.token,saved.hash);
      if (!active()) throw Error("Нэвтрэлт өөрчлөгдсөн байна");
      if (prior && (isPaidPurchase(prior) || hasOpenInvoice(prior))) {
        remember(prior);
        return prior;
      }
      if (prior && !open(prior)) sessionStorage.removeItem(slot);
      else {
        if (await checkoutHash(await bodyFor(saved.token)) !== saved.hash) {
          throw new RequestError("basket_order_unresolved",prior?.id);
        }
        key = saved.token;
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

    // Only a verified retry may bypass the account-wide open invoice check.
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
    const hash = await checkoutHash(body);
    const original = {items:body.items,couponIds:body.couponIds};
    if (snapshot) {
      await edit(latest => {
        let next = commitAttempt(latest,snapshot,key,hash,original);
        for (const old of closed) next = forgetAttempt(next,old);
        return next;
      });
    }
    if (!active()) throw Error("Нэвтрэлт өөрчлөгдсөн байна");
    let submitted = false;
    try {
      authorizeReplacement(api);
      checkPrice();
      if (slot) sessionStorage.setItem(slot,JSON.stringify({token:key,hash,original}));
      const order = await api.checkout(body,key,uid,() => { submitted = true; });
      if (!active() || order.userId !== uid) throw Error("Нэвтрэлт өөрчлөгдсөн байна");
      if (!slot) await edit(latest => attachReceipt(latest,order,key));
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

// Resume a server-side reservation from Orders. Re-quoting it would lose any
// coupons already held by this order. Never fall back to a fresh purchase.
export async function resumeInvoice(context:Omit<Context,"checkPrice">,id:string) {
  const {api,uid,storageKey,active,edit,remember} = context;
  return navigator.locks.request(storageKey + ":checkout",{ifAvailable:true},async lock => {
    if (!lock) throw new RequestError("checkout_in_progress");
    if (!active() || !api.originalDelivery) throw new RequestError("checkout_mismatch");
    const order = await api.order(id);
    if (order.id !== id || order.userId !== uid || !active()) throw new RequestError("checkout_mismatch");
    if (order.paymentMethod !== "qpay" || !open(order) || hasOpenInvoice(order)) return order;
    const matches = async (token:string) => order.notes?.split("\n").at(-1) === await checkoutReference(token);
    const basket = await edit(current => current);
    let saved:ReturnType<typeof readDirect>;
    for (const attempt of attempts(basket)) {
      if (await matches(attempt.token)) { saved = retryRecord.safeParse(attempt).data; break; }
    }
    const fromBasket = !!saved;
    if (!saved) {
      for (const slot of Object.keys(sessionStorage)) {
        if (!slot.startsWith(storageKey + ":direct:v2:")) continue;
        const direct = readDirect(slot);
        if (direct && await matches(direct.token)) { saved = direct; break; }
      }
    }
    if (!saved) throw new RequestError("checkout_mismatch");
    const {token,hash,original} = saved;
    const delivery = await api.originalDelivery(id,uid,token,hash);
    const body = checkoutBody({...original,...delivery,deliveryOption:order.deliveryOption});
    if (await checkoutHash(body) !== hash) throw new RequestError("checkout_mismatch");
    const other = (await api.orders(false)).find(o => o.userId === uid && o.id !== id && hasOpenInvoice(o));
    if (other) {
      remember(other);
      throw new RequestError("earlier_order_open",other.id);
    }
    if (!active()) throw Error("Нэвтрэлт өөрчлөгдсөн байна");
    authorizeReplacement(api);
    const result = await api.checkout(body,token,uid);
    if (!active() || result.userId !== uid || result.id !== id) throw new RequestError("checkout_mismatch");
    if (fromBasket) await edit(latest => attachReceipt(latest,result,token));
    return result;
  });
}
