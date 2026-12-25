import type { Order } from "@reflex/contracts";
import type { Checkout, StoreApi } from "./types";
import { attachReceipt, attempts, checkoutBody, checkoutHash, checkoutReference, dateAttempts, forgetAttempt, isPaidPurchase, referencedCheckout, reservationFor, retryRecord, sameVariant, trackCheckout, type Basket } from "./basket";
import { RequestError } from "./requestError";

// Match the shared QPay hold. Age alone never releases an existing order.
const paymentWindow = 15 * 60_000;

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
    const checkedAt = Date.now();
    const basket = await edit(current => {
      const basket = dateAttempts(current,checkedAt);
      if (direct) return basket;
      if (JSON.stringify(basket.cart) !== JSON.stringify(data.items)) throw Error("Сагс өөрчлөгдсөн байна. Дахин шалгана уу.");
      return {...basket,preparing:{token,items:data.items}};
    });
    // A new Buy Now navigation is a new purchase, even for the same item.
    // Refreshing or retrying the original history entry keeps its identity.
    const slot = direct ? context.storageKey + ":direct:v2:" + direct : undefined;
    const saved = slot ? readDirect(slot) : undefined;
    const snapshot = direct ? undefined : basket;
    const overlaps = (lines:Checkout["items"]) => lines.some(line => data.items.some(item => sameVariant(item,line)));
    // Demo and legacy claims may have only a hash after removal. Still test
    // exact basket retries, even when there are no remaining lines to compare.
    const claims = attempts(basket).map(a => {
      const original = basket.reservations?.find(r => r.token === a.token)?.original;
      return {...a,overlap:overlaps(original?.items ?? a.items)};
    });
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
          throw new RequestError(prior ? "earlier_order_reserved" : "direct_order_unresolved",prior?.id);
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
      if (!claim.hash || (direct && !claim.overlap)) continue;
      const prior = await findAttempt(api,uid,orders,claim.token,claim.hash);
      if (!prior && claim.attemptedAt != null && checkedAt - claim.attemptedAt >= paymentWindow) {
        // Both order lists succeeded and still show no matching purchase.
        closed.add(claim.token);
      } else if (prior && !open(prior)) {
        if (claim.items.length && isPaidPurchase(prior)) {
          remember(prior);
          throw new RequestError("earlier_order_paid",prior.id);
        }
        closed.add(claim.token);
      } else if (!direct && !retryOrder && (prior || key === token) &&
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

    // An invoice-less reservation is still payable later from Orders. Protect
    // its original variants even after a cart edit removes all cleanup units.
    const reserved = orders.find(o => o.userId === uid && o.id !== retryOrder &&
      o.paymentMethod === "qpay" && open(o) && overlaps(o.items));
    if (reserved) {
      remember(reserved);
      throw new RequestError("earlier_order_reserved",reserved.id);
    }

    // Orders can lag a lost response. Allow an exact retry or unrelated items.
    if (claims.some(a => a.hash && a.overlap && a.token !== key && !closed.has(a.token))) {
      throw new RequestError("basket_order_unresolved");
    }

    const body = await bodyFor(key);
    const hash = await checkoutHash(body);
    // Both paths need a durable retry record before dispatch. Its lifetime
    // follows the order, independent of cart edits and the initiating tab.
    const reservation = api.demo ? undefined : {
      token:key,hash,reference:await checkoutReference(key),
      original:{items:body.items,couponIds:body.couponIds},
    };
    // Start the retry window after consent, even if the dialog stayed open.
    if (!active()) throw Error("Нэвтрэлт өөрчлөгдсөн байна");
    authorizeReplacement(api);
    if (snapshot || reservation) {
      await edit(latest => {
        let next = snapshot ? commitAttempt(latest,snapshot,key,hash) : latest;
        for (const old of closed) next = forgetAttempt(next,old);
        if (!reservation || next.reservations?.some(r => r.token === key)) return next;
        return {...next,reservations:[...(next.reservations ?? []),reservation]};
      });
    }
    if (!active()) throw Error("Нэвтрэлт өөрчлөгдсөн байна");
    let submitted = false;
    try {
      checkPrice();
      if (slot) sessionStorage.setItem(slot,JSON.stringify({token:key,hash}));
      const order = await api.checkout(body,key,uid,() => { submitted = true; });
      if (!active() || order.userId !== uid) throw Error("Нэвтрэлт өөрчлөгдсөн байна");
      if (!open(order) || hasOpenInvoice(order)) {
        await edit(latest => attachReceipt(latest,order,key));
      }
      return order;
    } catch (error) {
      // Validation can reject a fresh request before an order exists. A
      // rejection on a retry cannot rule out an earlier lost response.
      const rejected = error instanceof RequestError && (
        /^(delivery_address_|coupon_|product_)/.test(error.code) ||
        ["rate_limited","unauthorized","phone_required","earlier_order_unresolved","earlier_order_paid"].includes(error.code)
      );
      if ((key === token && (!submitted || rejected)) ||
          (error instanceof RequestError && error.code === "checkout_recovery_required")) {
        await edit(latest => forgetAttempt(latest,key));
        if (slot) sessionStorage.removeItem(slot);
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
    const saved = reservationFor(await edit(current => current),order);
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
    if (!open(result) || hasOpenInvoice(result)) {
      await edit(latest => attachReceipt(latest,result,token));
    }
    return result;
  });
}
