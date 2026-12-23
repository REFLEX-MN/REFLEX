import { useCallback, useEffect, useLayoutEffect, useRef, useState } from "react";
import { Link, Outlet, Route, Routes, useLocation, useNavigate, useSearchParams } from "react-router-dom";
import { QueryClient, QueryClientProvider, useQueries, useQuery, useQueryClient } from "@tanstack/react-query";
import { Heart, Search, ShoppingBag, UserRound } from "lucide-react";
import { StoreContext, useStore, type Store } from "./store";
import { AddressConflict } from "./addresses";
import type { StoreApi } from "./types";
import { Account, LoginForm } from "./Account";
import { Cart, CheckoutPage, Orders, OrderDetail } from "./Purchase";
import { Coupons, Favorites, Home, Shop } from "./Catalog";
import { ProductDetail } from "./ProductDetail";
import { RequestError } from "./requestError";
import { attachReceipt, cartLimit, changeCart, importGuest, mergeLines, readBasket, settleBasket, trackCheckout } from "./basket";
import { MobileHome, MobileShop, MobileSearch, MobileTabs, MobileHeader, usePhone } from "./Mobile";
import { stock } from "./pricing";

function Header() {
  const {api, categories, cart} = useStore();
  const [params] = useSearchParams();
  const {pathname} = useLocation();
  const navigate = useNavigate();
  const current = pathname === "/" ? "" : pathname === "/shop" ? params.get("category") ?? "" : null;
  const tabs = [{id:"",name:"Бүгд"}, {id:"new",name:"Шинэ ирсэн"},
    ...categories.filter(c => !["all","sale","new","new_arrivals","new-arrivals"].includes(c.id)).sort((a,b) => a.sortOrder - b.sortOrder),
    {id:"sale",name:"Хямдрал"}];
  const count = cart.reduce((sum,line) => sum + line.quantity,0);
  return <header className="container">
    <div className="mast">
      <Link className="brand" to="/">REFLEX</Link>
      <form role="search" key={pathname + params.get("q")} onSubmit={e => {
        e.preventDefault();
        const text = String(new FormData(e.currentTarget).get("q")).trim();
        navigate(text ? "/shop?q=" + encodeURIComponent(text) : "/shop");
      }}>
        <button aria-label="Хайх"><Search/></button>
        <input type="search" name="q" maxLength={100} placeholder="Бараа, брэнд хайх" aria-label="Бараа, брэнд хайх" defaultValue={params.get("q") || ""}/>
      </form>
      <div className="tools">
        {api.demo && <small>Демо</small>}
        <Link to="/favorites" aria-label="Хадгалсан"><Heart/></Link>
        <Link to="/account" aria-label="Профайл"><UserRound/></Link>
        <Link to="/cart" aria-label={"Сагс ("+count+")"}><ShoppingBag/> {count || ""}</Link>
      </div>
    </div>
    <nav aria-label="Ангилал" className="tabs">
      {tabs.map(tab => <Link key={tab.id} className={tab.id === "sale" ? "red" : ""}
        aria-current={current === tab.id ? "page" : undefined}
        to={tab.id ? "/shop?category=" + encodeURIComponent(tab.id) : "/shop"}>{tab.name}</Link>)}
    </nav>
  </header>;
}

function Authorized() {
  const {user} = useStore();
  const navigate = useNavigate();
  return user ? <Outlet/> : <div className="signin"><LoginForm /><button onClick={() => navigate("/")}>Нүүр рүү буцах</button></div>;
}

type SessionProps = {
  api: StoreApi;
  uid: string | null;
  storageKey: string;
  migrationWarning: string;
  pendingCoupon: React.RefObject<string | null>;
};

function Shell({api, uid, storageKey, migrationWarning, pendingCoupon}: SessionProps) {
  const phone = usePhone();
  const client = useQueryClient();
  const [basket, setBasket] = useState(() => readBasket(storageKey));
  const latestBasket = useRef(basket);
  const active = useRef(true);
  useLayoutEffect(() => {
    active.current = true;
    return () => { active.current = false; };
  }, []);
  const [signIn, showSignIn] = useState(false);
  const [message, notify] = useState("");
  const {pathname} = useLocation();
  const save = useCallback((next: typeof basket) => {
    if (!active.current) return;
    latestBasket.current = next;
    setBasket(next);
    try { localStorage.setItem(storageKey, JSON.stringify(next)); }
    catch { notify("Браузерт хадгалах боломжгүй байна."); }
  }, [storageKey]);
  // A second checkout can finish while the first receipt is still refreshing.
  // Observe both until each settles, including after a reload.
  const receipts = useQueries({queries:(basket.pending ?? []).map(order => ({
    queryKey:["order",uid,order.id],
    queryFn:() => api.order(order.id),
    enabled:!!uid && pathname !== "/orders/" + encodeURIComponent(order.id),
    refetchInterval:():number|false => Date.now() - Date.parse(order.createdAt) < 15 * 60_000 ? 30_000 : false,
    retry:false,
  }))});
  const settled = receipts.find(({data}) => data && data.userId === uid &&
    (data.status === "cancelled" || !["pending","awaiting_payment"].includes(data.paymentStatus)))?.data;
  useEffect(() => {
    if (!settled) return;
    const latest = latestBasket.current;
    const paid = settled.paymentStatus === "paid";
    const next = settleBasket(latest,settled.id,paid);
    if (next === latest) return;
    save(next);
    if (paid) notify("Захиалга амжилттай!");
  }, [settled,basket,save]);
  const catalog = useQuery({queryKey:["catalog"], queryFn:api.catalog, staleTime:60000});
  const profile = useQuery({queryKey:["profile",uid], queryFn:api.profile, enabled:!!uid});
  const coupons = useQuery({queryKey:["coupons",uid], queryFn:api.coupons});
  useEffect(() => {
    const coupon = pendingCoupon.current;
    if (!uid || !coupon || !profile.data) return;
    pendingCoupon.current = null;
    void api.claim(coupon).then(() => {
      notify("Купон авлаа");
      return client.invalidateQueries({queryKey:["coupons",uid]});
    }).catch(() => notify("Купон авах боломжгүй байна"));
  }, [uid, pendingCoupon, api, profile.data, client]);
  const [time, setTime] = useState(Date.now);
  useEffect(() => {
    const now = Date.now();
    const ends = catalog.data?.products.map(p => Date.parse(p.saleEndsAt ?? "")).filter(t => t > now) ?? [];
    if (!ends.length) return;
    const timer = setTimeout(() => setTime(Date.now()), Math.min(2147483647, Math.min(...ends)-now+5));
    return () => clearTimeout(timer);
  }, [catalog.data,time]);
  useEffect(() => { if (!phone) window.scrollTo(0,0); }, [pathname,phone]);
  useEffect(() => {
    if (!message) return;
    const timer = setTimeout(() => notify(""), 3000);
    return () => clearTimeout(timer);
  }, [message]);
  useEffect(() => {
    const sync = (event: StorageEvent) => {
      if (event.key !== storageKey) return;
      latestBasket.current = readBasket(storageKey);
      setBasket(latestBasket.current);
    };
    window.addEventListener("storage",sync);
    return () => window.removeEventListener("storage",sync);
  }, [storageKey]);
  if ((!catalog.data && catalog.isError) || (uid && !profile.data && profile.isError)) {
    return <div className="signin"><p>Мэдээлэл ачаалж чадсангүй.</p>
      <button className="secondary" onClick={() => void client.invalidateQueries()}>Дахин оролдох</button>
      {uid && <button onClick={() => void api.signOut()}>Гарах</button>}</div>;
  }
  if (!catalog.data || (uid && !profile.data)) return <p className="container">Уншиж байна…</p>;
  const store: Store = {
    api, phone, searchKey:storageKey + ":search", ...catalog.data, user:profile.data ?? null, coupons:coupons.data ?? [], ...basket,
    login:() => showSignIn(true), loginForCoupon:id => { pendingCoupon.current = id; showSignIn(true); }, notify, refresh:() => client.invalidateQueries(),
    saveAddresses:async addresses => {
      if (!uid || !profile.data) throw Error("Нэвтэрнэ үү.");
      const key = ["profile",uid];
      const original = profile.data;
      const write = () => api.addresses(addresses,uid,original.addresses);
      try {
        const saved = api.demo ? await navigator.locks.request(storageKey + ":addresses",write) : await write();
        await client.cancelQueries({queryKey:key});
        client.setQueryData(key,{...original,addresses:saved});
      } catch (error) {
        if (error instanceof AddressConflict) await client.invalidateQueries({queryKey:key});
        throw error;
      }
      void client.invalidateQueries({queryKey:key});
    },
    setCart:cart => save(changeCart(basket,cart)),
    beginCheckout:async (data,direct) => {
      const items = direct ? null : data.items;
      const current = latestBasket.current;
      const token = crypto.randomUUID();
      // Follow edits during preflight without resetting a previous retry key.
      if (items) save({...current,preparing:{token,items}});
      const checkEarlier = async (replacementId?:string) => {
        for (const receipt of current.pending ?? []) {
          if (receipt.id === replacementId) continue;
          const earlier = await api.order(receipt.id);
          if (earlier.userId !== uid) throw Error("Нэвтрэлт өөрчлөгдсөн байна");
          client.setQueryData(["order",uid,earlier.id],earlier);
          if (earlier.paymentStatus === "paid") throw new RequestError("earlier_order_paid",earlier.id);
        }
      };
      if (items) await checkEarlier();
      // Only the active session may store a retry key. Never persist the address or notes.
      const bytes = new TextEncoder().encode(JSON.stringify([uid,data,direct]));
      const signature = Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",bytes))).join(".");
      if (!active.current) throw Error("Нэвтрэлт өөрчлөгдсөн байна");
      const latest = latestBasket.current;
      if (items && latest.preparing?.token !== token) throw Error("Захиалгыг дахин шалгана уу.");
      const previous = sessionStorage.getItem("checkout-key");
      const key = previous && sessionStorage.getItem("checkout-signature") === signature ? previous : token;
      sessionStorage.setItem("checkout-key",key);
      sessionStorage.setItem("checkout-signature",signature);
      if (items) save(trackCheckout(latest,key));
      return {key,complete:async order => {
        const latest = latestBasket.current;
        if (!active.current || order.userId !== uid) throw Error("Нэвтрэлт өөрчлөгдсөн байна");
        if (!items || latest.submitting?.token !== key) return;
        save(attachReceipt(latest,order));
        // If payment arrived between preflight and invoice creation, do not
        // send the shopper straight to another payment screen.
        await checkEarlier(order.id);
      }};
    },
    toggle:id => {
      const f = basket.favorites;
      save({...basket, favorites:f.includes(id) ? f.filter(i => i !== id) : [...f,id]});
    },
    add:item => {
      const product = store.products.find(p => p.id === item.productId);
      const quantity = basket.cart.reduce((sum,line) => sum + (line.productId === item.productId && line.size === item.size ? line.quantity : 0),item.quantity);
      if (!product || quantity > Math.min(stock(product,item.size),10)) {
        notify("Боломжит тоо ширхэгээс хэтэрсэн байна.");
        return false;
      }
      const cart = mergeLines(basket.cart,item);
      if (cart.length > cartLimit) { notify("Сагс дүүрсэн байна."); return false; }
      store.setCart(cart);
      notify("Сагсанд нэмэгдлээ");
      return true;
    },
  };
  // The challenge iframe is attached to document.body, outside a modal's interactive layer.
  if (signIn) return <StoreContext.Provider value={store}>
    <main className="signin">
      <LoginForm/>
      <button onClick={() => { pendingCoupon.current = null; showSignIn(false); }}>Буцах</button>
    </main>
  </StoreContext.Provider>;
  return <StoreContext.Provider value={store}>
    {phone ? <MobileHeader/> : <Header/>}
    <main className="container">
      {migrationWarning && <p role="alert" className="error">{migrationWarning}</p>}
      <Routes>
        <Route path="/" element={phone ? <MobileHome/> : <Home/>}/>
        <Route path="/shop" element={phone ? <MobileShop/> : <Shop/>}/>
        <Route path="/search" element={phone ? <MobileSearch/> : <Shop/>}/>
        <Route path="/product/:id" element={<ProductDetail/>}/>
        <Route path="/favorites" element={<Favorites/>}/>
        <Route path="/cart" element={<Cart/>}/>
        <Route path="/coupons" element={<Coupons/>}/>
        {phone && <Route path="/account" element={<Account/>}/>}
        <Route element={<Authorized/>}>
          {!phone && <Route path="/account" element={<Account/>}/>}
          <Route path="/checkout" element={<CheckoutPage/>}/>
          <Route path="/orders" element={<Orders/>}/>
          <Route path="/orders/:id" element={<OrderDetail/>}/>
        </Route>
        <Route path="*" element={<p><Link className="secondary" to="/">Нүүр рүү буцах</Link></p>}/>
      </Routes>
    </main>
    {phone ? <MobileTabs/> : <footer className="container">
      <Link to="/shop">Дэлгүүр</Link><Link to="/coupons">Купон</Link>
      <Link to="/orders">Захиалгууд</Link><Link to="/account?tab=help">Тусламж</Link>
    </footer>}
    {message && <div role="status" className="toast">{message}</div>}
  </StoreContext.Provider>;
}

function Session(props: SessionProps) {
  const [client] = useState(() => new QueryClient({defaultOptions:{queries:{retry:1, staleTime:15000}}}));
  return <QueryClientProvider client={client}><Shell {...props}/></QueryClientProvider>;
}

export function App({api}: {api:StoreApi}) {
  const pendingCoupon = useRef<string|null>(null);
  const [uid,setUid] = useState<string|null>();
  const prefix = "reflex:" + (api.demo ? "demo" : import.meta.env.VITE_FIREBASE_PROJECT_ID) + ":basket:";
  const [warning, setWarning] = useState("");
  useEffect(() => {
    let version = 0;
    const stop = api.watchUser(async id => {
      const attempt = ++version;
      setUid(undefined);
      let message = "";
      try {
        if (id) message = await importGuest(prefix,id);
      } catch {
        message = "Зочны сагсыг нэгтгэж чадсангүй. Дахин нэвтрэхэд оролдоно.";
      }
      if (attempt !== version) return;
      setWarning(message);
      setUid(id);
    });
    return () => { version++; stop(); };
  },[api,prefix]);
  if (uid === undefined) return null;
  // A new query cache per viewer keeps private orders and addresses isolated.
  return <Session migrationWarning={warning} pendingCoupon={pendingCoupon} key={uid} uid={uid} api={api} storageKey={prefix+(uid ?? "")}/>;
}
