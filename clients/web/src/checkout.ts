import type { Order } from "@reflex/contracts";
import type { Checkout, StoreApi } from "./types";
import { attachReceipt, checkoutHash, checkoutReference, referencedCheckout, trackCheckout, type Basket } from "./basket";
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

async function findAttempt(api:StoreApi,uid:string,key:string,hash:string) {
  const reference = api.demo ? undefined : await checkoutReference(key);
  for (const archived of [false,true]) {
    for (const order of await api.orders(archived)) {
      if (order.userId !== uid || (reference && order.notes?.split("\n").at(-1) !== reference)) continue;
      if (await api.verifyCheckout(order.id,uid,key,hash)) return order;
    }
  }
}

export function commitAttempt(latest:Basket, snapshot:Basket, key:string, hash:string) {
  if (!latest.preparing || latest.preparing.token !== snapshot.preparing?.token ||
      latest.submitting?.token !== snapshot.submitting?.token ||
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
    for (const receipt of snapshot?.pending ?? []) {
      const earlier = await api.order(receipt.id);
      if (earlier.userId !== uid) throw Error("Нэвтрэлт өөрчлөгдсөн байна");
      remember(earlier);
      if (earlier.paymentStatus === "paid") throw new RequestError("earlier_order_paid",earlier.id);
      if (open(earlier)) throw new RequestError("earlier_order_open",earlier.id);
    }

    // Direct purchases have a separate retry key and never edit the basket.
    const slot = direct ? context.storageKey + ":direct:" + await checkoutHash(data) : undefined;
    const attempt = snapshot?.submitting;
    const priorKey = slot ? sessionStorage.getItem(slot) : attempt?.token;
    const bodyFor = async (key:string) => api.demo ? data : referencedCheckout(data,key);
    let key:string = token;
    if (priorKey) {
      const candidateHash = await checkoutHash(await bodyFor(priorKey));
      const priorHash = slot ? candidateHash : attempt?.hash;
      if (priorHash) {
        const earlier = await findAttempt(api,uid,priorKey,priorHash);
        if (slot) {
          if (earlier && !open(earlier)) sessionStorage.removeItem(slot);
          else key = priorKey;
        } else if (candidateHash === priorHash && (!earlier || open(earlier))) {
          // The order may exist before its invoice is ready. Resume with the
          // original key so the API can finish it without replacing the order.
          key = priorKey;
        } else if (earlier && (open(earlier) || (attempt?.items.length && earlier.paymentStatus === "paid"))) {
          remember(earlier);
          throw new RequestError(open(earlier) ? "earlier_order_open" : "earlier_order_paid",earlier.id);
        }
      }
    }

    const body = await bodyFor(key);
    if (snapshot) {
      const hash = await checkoutHash(body);
      await edit(latest => commitAttempt(latest,snapshot,key,hash));
    }
    if (!active()) throw Error("Нэвтрэлт өөрчлөгдсөн байна");
    checkPrice();
    if (slot) sessionStorage.setItem(slot,key);
    try {
      const order = await api.checkout(body,key,uid);
      if (!active() || order.userId !== uid) throw Error("Нэвтрэлт өөрчлөгдсөн байна");
      if (slot) sessionStorage.removeItem(slot);
      else await edit(latest => latest.submitting?.token === key ? attachReceipt(latest,order) : latest);
      return order;
    } catch (error) {
      if (error instanceof RequestError && ["checkout_recovery_required","earlier_order_paid"].includes(error.code)) {
        if (slot) sessionStorage.removeItem(slot);
        else await edit(latest => latest.submitting?.token === key ? {...latest,submitting:undefined} : latest);
      }
      throw error;
    }
  });
}
