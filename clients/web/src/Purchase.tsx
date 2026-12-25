import { useState } from "react";
import { Link, useNavigate, useParams, useSearchParams, useLocation } from "react-router-dom";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { ChevronRight, Minus, Plus, ShoppingBag, Trash2 } from "lucide-react";
import { QRCodeSVG } from "qrcode.react";
import { CheckoutItemRequestSchema, type Address, type Product, type Order, type OrderQuoteResponse } from "@reflex/contracts";
import { AddressForm } from "./AddressForm";
import { RequestError } from "./requestError";
import { isPaidPurchase } from "./basket";
import { bankName } from "./purchaseBank";
import { deliveryFeeMnt, money, price, stock, preorder } from "./pricing";
import { useStore } from "./store";
import type { Checkout, Line } from "./types";
import "./purchase.css";

function EmptyCart() {
  const {phone} = useStore();
  if (phone) return <section className="phone-cart">
    <h1>Сагс</h1>
    <Link className="phone-empty" to="/shop">
      <ShoppingBag size={60}/><strong>Сагс хоосон байна</strong>
      <span>Бүтээгдэхүүн нэмэхийн тулд дэлгүүр хэсгээс сонгоно уу</span>
    </Link>
  </section>;
  return <section className="purchase"><h1>Сагс хоосон байна</h1>
    <Link className="primary" to="/shop">Дэлгүүр</Link></section>;
}

function Summary({ quote }: { quote: OrderQuoteResponse }) {
  return <div className="purchase-totals">
    <div>Барааны дүн <span>{money(quote.subtotal)}</span></div>
    <div>Хүргэлт <span>{money(quote.deliveryFee)}</span></div>
    {quote.appliedCoupons.map(c => <div key={c.couponId}>{c.title}
      <span>{c.type === "free_delivery" ? "Үнэгүй" : "−" + money(c.amount)}</span></div>)}
    <div><b>Нийт</b><b>{money(quote.total)}</b></div>
  </div>;
}

function CartLines({ editable = false, items }: { editable?: boolean; items?:Line[] }) {
  const { cart:basket, products, changeLine } = useStore();
  const cart = items ?? basket;
  return <div>{cart.map(item => {
    const { productId, size, color, quantity } = item;
    const product = products.find(p => p.id === productId);
    const image = product?.images.find(i => !i.isVideo && i.color === color)
      ?? product?.images.find(i => !i.isVideo);
    const eta = product && preorder(product);
    const count = cart.reduce((sum, i) => sum + (i.productId === productId && i.size === size ? i.quantity : 0), 0);
    const available = product ? stock(product, size) : 0;
    return <div key={JSON.stringify([productId, size, color])} className="purchase-line">
      {image && <img src={image.thumbnailUrl || image.url} alt="" />}
      <div>
        <Link state={{fromGrid:true}} to={'/product/' + encodeURIComponent(productId)}>{product?.name ?? "Бараа олдсонгүй"}</Link>
        <p className="muted">{[color, size].filter(Boolean).join(" · ")}{!editable && ' × ' + quantity}</p>
        {eta && <p>Урьдчилсан захиалга · {eta.etaMinDays}–{eta.etaMaxDays} хоног</p>}
        {available < count && <p className="error">Үлдэгдэл хүрэлцэхгүй байна</p>}
        {editable && <div className="purchase-stepper">
          <button aria-label="Хасах" disabled={quantity === 1} onClick={() => changeLine(item,-1)}><Minus size={15}/></button>
          <span>{quantity}</span>
          <button aria-label="Нэмэх" disabled={quantity >= 10 || count >= available} onClick={() => changeLine(item,1)}><Plus size={15}/></button>
          <button aria-label="Устгах" onClick={() => changeLine(item,0)}><Trash2 size={16}/></button>
        </div>}
      </div>
      {product && <strong>{money(price(product) * quantity)}</strong>}
    </div>;
  })}</div>;
}

// Include live unit prices so the shell's sale-expiry render starts a new quote.
function cartPrices(products:Product[], items:Line[]) {
  return items.map(item => {
    const product = products.find(p => p.id === item.productId);
    return product && price(product);
  });
}

function PhoneCart({subtotal}: {subtotal:number}) {
  const {cart,user,api,products} = useStore();
  const [params,setParams] = useSearchParams();
  const deliveryOption = params.get("delivery") === "pickup" ? "pickup" : "delivery";
  const request = {items:cart, deliveryOption} satisfies Pick<Checkout,"items"|"deliveryOption">;
  const quote = useQuery({
    queryKey:["quote",user?.id,request,cartPrices(products,cart)], queryFn:() => api.quote(request), enabled:!!user, retry:false,
  });
  const fee = quote.data?.deliveryFee ?? (deliveryOption === "delivery" ? deliveryFeeMnt : 0);
  return <section className="phone-cart">
    <h1>Сагс <span>{cart.reduce((n,line) => n + line.quantity,0)} бараа</span></h1>
    <CartLines editable/>
    <div className="purchase-totals">
      <div>Барааны дүн <span>{money(quote.data?.subtotal ?? subtotal)}</span></div>
      <div>
        <select aria-label="Хүлээн авах" value={deliveryOption}
          onChange={e => setParams(e.target.value === "pickup" ? {delivery:"pickup"} : {}, {replace:true})}>
          <option value="delivery">Хүргэлт</option><option value="pickup">Дэлгүүрээс авах</option>
        </select>
        <span>{money(fee)}</span>
      </div>
      {quote.data?.appliedCoupons.map(c => <div key={c.couponId} className="red">{c.title}
        <span>{c.type === "free_delivery" ? "Үнэгүй" : "−" + money(c.amount)}</span></div>)}
      <div><b>Нийт</b><b>{money(quote.data?.total ?? subtotal + fee)}</b></div>
    </div>
    {quote.isError && <p className="error" role="alert">{quote.error.message}</p>}
    <Link className="primary" to={deliveryOption === "pickup" ? "/checkout?delivery=pickup" : "/checkout"}>Худалдан авах</Link>
  </section>;
}

export function Cart() {
  const { cart, products, phone } = useStore();
  if (!cart.length) return <EmptyCart/>;
  const subtotal = cart.reduce((total, item) => {
    const product = products.find(p => p.id === item.productId);
    return total + (product ? price(product) * item.quantity : 0);
  }, 0);
  if (phone) return <PhoneCart subtotal={subtotal}/>;
  return <section className="purchase">
    <h1>Сагс</h1>
    <div className="purchase-columns">
      <CartLines editable/>
      <div className="purchase-summary">
        <div className="purchase-totals"><div>Барааны дүн <b>{money(subtotal)}</b></div></div>
        <p className="muted">Хүргэлт, купоныг дараагийн алхамд тооцно.</p>
        <Link className="primary" to="/checkout">Худалдан авах</Link>
        <Link to="/shop">Дэлгүүр рүү буцах</Link>
      </div>
    </div>
  </section>;
}

function addressText(a: Address) {
  return a.formatted || [a.city, a.district, a.khoroo, a.building, a.apartment].join(", ");
}

export function CheckoutPage() {
  const { user, cart:basket, api, coupons, refresh, checkout, products, saveAddresses } = useStore();
  const {state,key:entry} = useLocation();
  const navigate = useNavigate();
  const [params] = useSearchParams();
  // A direct purchase only quotes the selected variant. Never fall back to
  // ordering the entire saved basket if browser history lost the selection.
  const direct = params.has("direct");
  const selectedItem = CheckoutItemRequestSchema.safeParse(state?.item);
  const cart = direct ? selectedItem.success ? [selectedItem.data] : [] : basket;
  const [deliveryOption, setOption] = useState<Checkout["deliveryOption"]>(params.get("delivery") === "pickup" ? "pickup" : "delivery");
  const [selected, setSelected] = useState<string>();
  const [editing, setEditing] = useState<Address | "new">();
  const [notes, setNotes] = useState("");
  const [couponIds, setCoupons] = useState<string[]>();
  const addresses = user?.addresses ?? [];
  const address = addresses.find(a => a.id === selected) ?? addresses.find(a => a.isDefault) ?? addresses[0];
  const delivery = deliveryOption === "delivery";
  const save = useMutation({
    mutationFn: async ({entry,next}: {entry:Address,next:Address[]}) => {
      if (!editing) setEditing("new");
      await saveAddresses(next);
      setSelected(entry.id);
      setEditing(undefined);
    },
  });
  const request = { items: cart, deliveryOption, couponIds };
  const prices = cartPrices(products,cart);
  const quote = useQuery({
    queryKey: ["quote", user?.id, request, prices],
    queryFn: () => api.quote(request),
    enabled: !!user && cart.length > 0,
    retry: false,
  });
  const order = useMutation({
    mutationFn: (data: Checkout) => checkout(data,direct && entry,() => {
      if (cartPrices(products,data.items).some((amount,i) => amount !== prices[i])) {
        void refresh();
        throw Error("Үнэ өөрчлөгдлөө. Захиалгын дүнг дахин шалгана уу.");
      }
    }),
    onSuccess: () => { void refresh(); },
  });
  if (direct && !cart.length) return <p role="alert">Бараагаа дахин сонгоно уу. <Link to="/shop">Дэлгүүр</Link></p>;
  if (order.error instanceof RequestError && order.error.code === "earlier_order_paid" && order.error.orderId) {
    return <section className="purchase">
      <p role="alert">{order.error.message}</p>
      <Link className="primary" to={"/orders/" + encodeURIComponent(order.error.orderId)}>Өмнөх захиалгыг харах</Link>
    </section>;
  }
  if (!cart.length) return <EmptyCart/>;
  const applied = quote.data?.appliedCoupons.map(c => c.couponId) ?? [];
  const active = couponIds ?? applied;
  const claimed = coupons.filter(c => c.claimStatus === "claimed" && (delivery || c.type !== "free_delivery"));
  return <section className="purchase">
    <h1>Хүргэлт ба төлбөр</h1>
    <div className="purchase-columns">
      <fieldset disabled={order.isPending || save.isPending} className="purchase-stack">
        <div className="purchase-tabs">
          <button aria-pressed={delivery} onClick={() => { setOption("delivery"); setCoupons(undefined); }}>Хүргэлт</button>
          <button aria-pressed={!delivery} onClick={() => { setOption("pickup"); setCoupons(undefined); }}>Дэлгүүрээс авах</button>
        </div>
        <b>{user?.phone}</b>
        {delivery && (editing || !addresses.length ? <>
          <AddressForm initial={editing === "new" ? undefined : editing} onCancel={() => addresses.length ? setEditing(undefined) : direct ? navigate(-1) : navigate("/cart")} onSave={(entry,next) => save.mutate({entry,next})}/>
          {save.error && <p className="error">{save.error.message}</p>}
        </> : <>
          {addresses.map(a => <label className="purchase-choice" key={a.id}>
            <input type="radio" name="address" checked={a.id === address?.id} onChange={() => setSelected(a.id)}/>
            {addressText(a)}
          </label>)}
          {address && (!address.districtId || !address.horooId) &&
            <p className="error" role="alert">Хаягаа засаж дүүрэг, хороогоо сонгоно уу.</p>}
          <button className="secondary" onClick={() => setEditing(address)}>Хаяг засах</button>
          {addresses.length < 10 && <button className="secondary" onClick={() => setEditing("new")}>Хаяг нэмэх</button>}
        </>)}
        <label>Захиалгын тайлбар
          <textarea rows={2} value={notes} maxLength={500} onChange={e => setNotes(e.target.value)} />
        </label>
        {claimed.length > 0 && <h2>Купон</h2>}
        {claimed.map(c => <label className="purchase-choice" key={c.id}>
          <input type="checkbox" checked={active.includes(c.id)} onChange={e => {
            const others = active.filter(id => coupons.find(item => item.id === id)?.type !== c.type);
            setCoupons(e.target.checked ? [...others, c.id] : others);
          }}/>
          {c.title} · {money(c.minSubtotal)}-с дээш
        </label>)}
      </fieldset>
      <div className="purchase-summary">
        {!direct && <Link to={delivery ? "/cart" : "/cart?delivery=pickup"}>Сагс засах</Link>}
        <CartLines items={cart}/>
        {quote.data && <Summary quote={quote.data}/>}
        {quote.isPending && <p>Дүнг тооцоолж байна…</p>}
        {quote.error && <><p className="error">{quote.error.message}</p>
          <button className="secondary" onClick={() => { setCoupons(undefined); void quote.refetch(); }}>Дахин тооцоолох</button></>}
        {order.error && <p className="error" role="alert">{order.error.message}</p>}
        {(order.error || quote.error) && !(order.error instanceof RequestError && order.error.orderId) &&
          <Link className="secondary" to="/orders">Захиалгуудыг харах</Link>}
        {order.error instanceof RequestError && order.error.orderId &&
          <Link className="secondary" to={"/orders/" + encodeURIComponent(order.error.orderId)}>Өмнөх захиалгыг харах</Link>}
        <button className="primary" disabled={(order.error instanceof RequestError && order.error.code === "earlier_order_paid") || !quote.data || quote.isError || quote.isFetching || order.isPending || save.isPending || (delivery && (!address?.districtId || !address.horooId || !!editing))}
          onClick={() => order.mutate({ ...request, deliveryAddress: delivery ? address : null, couponIds: applied, notes: notes.trim() || null }, {
            // Per-call callbacks run only while this checkout is still mounted.
            onSuccess: result => navigate("/orders/" + encodeURIComponent(result.id), {replace:true}),
          })}>
          {order.isPending ? "Захиалга үүсгэж байна…" : "QPay-аар төлөх"}
        </button>
        {api.demo ? <p className="muted">Туршилтын захиалга. Мөнгө шилжихгүй.</p>
          : <p className="muted">Захиалгын тайлбарт вэб захиалгын дугаар нэмэгдэнэ. Захиалга үүсэхэд QPay нэхэмжлэх гарна. Төлөхөөс өмнө эцсийн дүнг шалгана уу.</p>}
      </div>
    </div>
  </section>;
}

const states = {
  pending: "Хүлээгдэж байна", confirmed: "Баталгаажсан", processing: "Бэлтгэж байна",
  shipped: "Хүргэлтэд гарсан", delivered: "Хүлээлгэн өгсөн", cancelled: "Цуцлагдсан",
};
const payments = {
  pending: "Төлбөр хүлээж байна", awaiting_payment: "Төлбөр хүлээж байна", paid: "Төлсөн",
  failed: "Төлбөр амжилтгүй", expired: "Хугацаа дууссан", refunded: "Буцаан олгосон",
};

export function paymentSummary(order: Order) {
  if (order.status === "cancelled" && order.refundRequest) {
    const refund = order.refundRequest;
    const label = refund.status === "requested" ? "Буцаан олгох хүсэлт илгээсэн" : payments.refunded;
    return {label, amount:refund.amount ?? order.paymentSession?.paidAmount ?? order.total};
  }
  return {label:payments[order.paymentStatus], amount:order.total};
}

export function status(order: Order) {
  return order.deliveryOption === "pickup" && order.status === "shipped" ? "Авахад бэлэн" : states[order.status];
}

function date(value: string) {
  return new Date(value).toLocaleString("mn-MN", { dateStyle: "medium", timeStyle: "short" });
}

export function Orders() {
  const { api, user } = useStore();
  const [archived, setArchived] = useState(false);
  const [search, setSearch] = useState("");
  const orders = useQuery({ queryKey: ["orders", user?.id, archived], queryFn: () => api.orders(archived) });
  const items = orders.data?.filter(o => o.id.toLowerCase().includes(search.trim().replace(/^#/, "").toLowerCase()));
  return <section className="purchase">
    <h1>Захиалгууд</h1>
    <div className="purchase-tabs">
      <button aria-pressed={!archived} onClick={() => setArchived(false)}>Миний захиалга</button>
      <button aria-pressed={archived} onClick={() => setArchived(true)}>Архив</button>
    </div>
    <input aria-label="Захиалгын дугаар" placeholder="Захиалгын дугаараар хайх" value={search} onChange={e => setSearch(e.target.value)}/>
    {orders.isPending && <p>Уншиж байна…</p>}
    {orders.error && <p className="error">{orders.error.message}</p>}
    {items?.length === 0 && <p>Захиалга олдсонгүй</p>}
    {items?.map(o => <Link key={o.id} className="purchase-row" to={"/orders/" + encodeURIComponent(o.id)}>
      <span><b>#{o.id.slice(0, 8)}</b><small>{date(o.createdAt)}</small></span>
      <span>{status(o)}<small>{paymentSummary(o).label}</small></span>
      <b>{money(paymentSummary(o).amount)}</b><ChevronRight size={18}/>
    </Link>)}
  </section>;
}

function awaiting(order: Order) {
  return order.status !== "cancelled" && order.paymentMethod === "qpay"
    && (order.paymentStatus === "awaiting_payment" || order.paymentStatus === "pending");
}

function PaymentLinks({ order }: { order: Order }) {
  const session = order.paymentSession;
  if (!session) return null;
  const links = session.deepLinks.flatMap(({ link }) => {
    const name = bankName(link);
    return name ? [{ link, name }] : [];
  });
  return <>
    {session.qrText ? <QRCodeSVG value={session.qrText} size={232} marginSize={4} title="QPay QR"/> :
      session.qrImage && <img width={232} alt="QPay QR" src={session.qrImage}/>}
    {links.length > 0 && <div className="purchase-banks">
      {links.map(({ name, link }) => <a key={link} href={link} className="secondary" rel="noreferrer">{name}</a>)}
    </div>}
  </>;
}

export function OrderDetail() {
  const { api, user, refresh, recoveryKey, canRecover, recover, canResumeInvoice, resumeInvoice } = useStore();
  const { id = "" } = useParams();
  const client = useQueryClient();
  const key = ["order", user?.id, id];
  const action = useMutation({
    mutationFn: async (type: "cancel" | "archive" | "unarchive" | "pay" | "resume") => {
      if (type === "resume") return resumeInvoice(id);
      if (type !== "pay") return api.orderAction(id, type);
      if (!api.demo || !api.simulatePayment) throw new Error("Туршилтын горим идэвхгүй байна");
      return api.simulatePayment(id);
    },
    onSuccess: async (order: Order) => {
      await client.cancelQueries({ queryKey: key });
      client.setQueryData(key, order);
      void refresh();
    },
    onError: () => { void client.invalidateQueries({ queryKey: key }); },
  });
  const query = useQuery({
    queryKey: key,
    queryFn: async () => {
      const previous = client.getQueryData<Order>(key);
      if (previous && awaiting(previous) && previous.paymentSession?.invoiceId) return api.payment(id);
      return api.order(id);
    },
    refetchInterval: ({ state: { data } }) => {
      if (!data || action.isPending || ["delivered", "cancelled"].includes(data.status)) return false;
      if (awaiting(data)) return 7000;
      return data.paymentStatus === "paid" ? 30000 : false;
    },
    retry: false,
  });
  const o = query.data;
  const paid = !!o && isPaidPurchase(o);
  const match = useQuery({
    queryKey:["recover",user?.id,id,recoveryKey],
    enabled:!!recoveryKey && paid,
    queryFn:() => canRecover(o!),retry:false,
  });
  const recovery = useMutation({mutationFn:recover});
  if (!o) return <section className="purchase">
    {query.error ? <><p className="error">{query.error.message}</p>
      <button className="secondary" onClick={() => void query.refetch()}>Дахин оролдох</button></> : "Уншиж байна…"}
    <Link to="/orders">Захиалгууд</Link>
  </section>;
  const waiting = awaiting(o);
  const payment = paymentSummary(o);
  const archive = o.customerArchivedAt ? "unarchive" : "archive";
  const expires = o.paymentSession?.expiresAt;
  const addressRejected = action.variables === "resume" && action.error instanceof RequestError &&
    action.error.code.startsWith("delivery_address_");
  const busy = action.isPending || query.isFetching;
  return <section className="purchase">
    <Link to="/orders">← Захиалгууд</Link>
    <h1>{waiting ? "QPay төлбөр" : status(o)}</h1>
    <div className="purchase-columns">
      <div className="purchase-stack">
        <div>Захиалгын дугаар <b>#{o.id}</b><p className="muted">{date(o.createdAt)}</p></div>
        <div role="status">{payment.label} · <b>{money(payment.amount)}</b></div>
        {paid && recoveryKey && match.isError && <>
          <p className="error" role="alert">Сагсны захиалгыг шалгаж чадсангүй.</p>
          <button className="secondary" disabled={match.isFetching} onClick={() => void match.refetch()}>
            Сагсыг дахин шалгах
          </button>
        </>}
        {paid && recoveryKey && match.isSuccess && match.data && <>
          <button className="secondary" disabled={recovery.isPending} onClick={() => recovery.mutate(o)}>
            Төлсөн барааг сагснаас хасах
          </button>
          {recovery.error && <p role="alert">{recovery.error.message}</p>}
        </>}
        {waiting && !o.paymentSession?.invoiceId && !api.demo ? <>
          <p>Нэхэмжлэх үүсээгүй байна.</p>
          {expires && <p className="muted">Захиалгын хугацаа · {date(expires)}</p>}
          {addressRejected && <p className="error" role="alert">
            Энэ хаягаар хүргэх боломжгүй байна. Нэхэмжлэх үүсээгүй захиалгыг засах, цуцлах боломжгүй.
            Хугацаа дуусаж, захиалга автоматаар цуцлагдсаны дараа бараа, купон чөлөөлөгдөнө.
            Тэгээд хаягаа шинэчилж дахин захиална уу.
          </p>}
          {canResumeInvoice(o)
            ? <button className="primary" disabled={busy} onClick={() => action.mutate("resume")}>Анхны дүн, купоноор үргэлжлүүлэх</button>
            : <p>Захиалга хийсэн хөтчөөсөө үргэлжлүүлнэ үү. Бүртгэл нь устсан бол захиалгын хугацаа дуусахыг хүлээнэ үү.</p>}
          <button className="secondary" disabled={busy} onClick={() => void query.refetch()}>Шинэчлэх</button>
        </> : waiting && <>
          {expires && <p className="muted">Төлөх хугацаа · {date(expires)}</p>}
          {api.demo ? <>
            <p>Туршилтын төлбөр. Мөнгө шилжихгүй.</p>
            <button className="primary" disabled={busy} onClick={() => action.mutate("pay")}>Туршилтаар төлөх</button>
          </> : <PaymentLinks order={o}/>}
          <button className="secondary" disabled={busy} onClick={() => void query.refetch()}>Төлбөр шалгах</button>
          <button disabled={busy} onClick={() => {
            if (window.confirm("Захиалгаа цуцлах уу?")) action.mutate("cancel");
          }}>Захиалга цуцлах</button>
        </>}
        {paid && <>
          <h2>Захиалгын явц</h2>
          <ol className="purchase-progress">
            {(["confirmed", "processing", "shipped", "delivered"] as const).map(step =>
              <li key={step} aria-current={o.status === step ? "step" : undefined}>{status({...o, status:step})}</li>)}
          </ol>
          <p className="muted">Шинэчилсэн · {date(o.updatedAt)}</p>
        </>}
        {!waiting && <button className="secondary" disabled={busy} onClick={() => void query.refetch()}>Шинэчлэх</button>}
        {o.status === "delivered" && <button disabled={busy} onClick={() => action.mutate(archive)}>
          {o.customerArchivedAt ? "Архиваас сэргээх" : "Архивлах"}</button>}
        {action.error instanceof RequestError && action.error.orderId &&
          <Link to={"/orders/" + encodeURIComponent(action.error.orderId)}>Өмнөх захиалгыг харах</Link>}
        {(query.error || (action.error && !addressRejected)) && <p className="error">{query.error?.message ?? action.error?.message}</p>}
        <h2>{o.deliveryOption === "pickup" ? "Дэлгүүрээс авах" : "Хүргэлтийн хаяг"}</h2>
        {o.deliveryAddress && <p>{addressText(o.deliveryAddress)}</p>}
        <p>{o.deliveryAddress?.phone || o.phone}</p>
        {o.notes && <p>{o.notes}</p>}
      </div>
      <div className="purchase-summary">
        {o.items.map((item, index) => <div className="purchase-line" key={index}>
          {item.productImageUrl && <img alt="" src={item.productImageUrl}/>}
          <div>{item.productName}<p className="muted">{[item.color, item.size].filter(Boolean).join(" · ")} × {item.quantity}</p></div>
          <b>{money(item.unitPrice * item.quantity)}</b>
        </div>)}
        <Summary quote={o}/>
        <Link to={waiting || paid ? "/shop" : "/cart"}>
          {waiting || paid ? "Дэлгүүр рүү буцах" : "Сагс руу буцах"}
        </Link>
      </div>
    </div>
  </section>;
}
