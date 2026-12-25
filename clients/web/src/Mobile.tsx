import { useLayoutEffect, useRef, useState, useSyncExternalStore } from "react";
import { Link, useLocation, useNavigate, useSearchParams, useMatch } from "react-router-dom";
import { useQuery } from "@tanstack/react-query";
import { ChevronLeft, ChevronRight, Heart, Search, X } from "lucide-react";
import { Countdown, Offer, Shop } from "./Catalog";
import { Grid } from "./Grid";
import { status as orderStatus } from "./Purchase";
import { deliveryFeeMnt, money, price } from "./pricing";
import { useStore } from "./store";
import type { Category, Order } from "@reflex/contracts";

const narrow = window.matchMedia("(max-width:600px)");
function subscribe(listener: () => void) {
  narrow.addEventListener("change", listener);
  return () => narrow.removeEventListener("change", listener);
}
export function usePhone() {
  return useSyncExternalStore(subscribe, () => narrow.matches);
}

const tabs = [
  ["/", "Нүүр"], ["/shop", "Дэлгүүр"], ["/search", "Хайх"], ["/cart", "Сагс"], ["/account", "Профайл"],
] as const;

// Product pages and the tab bar must return to the same cart, including pickup.
export function useTabPath() {
  const {pathname, search} = useLocation();
  const locations = useRef(new Map<string, string>());
  useLayoutEffect(() => {
    if (tabs.some(([path]) => path === pathname)) locations.current.set(pathname, search);
  }, [pathname, search]);
  return (path:string) => {
    if (path !== pathname) return path + (locations.current.get(path) ?? "");
    const keepSearch = path === "/search" || path === "/cart" ||
      (path === "/shop" && new URLSearchParams(search).has("all"));
    return keepSearch ? path + search : path;
  };
}

export function MobileTabs() {
  const {user, api, cart, tabPath} = useStore();
  const {pathname, search} = useLocation();
  const inbox = useQuery({queryKey:["notifications",user?.id], queryFn:api.notifications, enabled:!!user});
  const unread = inbox.data?.some(item => item.type === "order_update" && !item.isRead);
  const count = cart.reduce((n,line) => n + line.quantity,0);
  const offsets = useRef(new Map<string, {search:string; y:number}>());
  useLayoutEffect(() => {
    const previous = history.scrollRestoration;
    history.scrollRestoration = "manual";
    return () => { history.scrollRestoration = previous; };
  }, []);
  useLayoutEffect(() => {
    const previous = offsets.current.get(pathname);
    const y = previous?.search === search ? previous.y : 0;
    offsets.current.set(pathname, {search, y});
    window.scrollTo(0, y);
    const remember = () => offsets.current.set(pathname, {search, y:window.scrollY});
    window.addEventListener("scroll", remember);
    return () => window.removeEventListener("scroll", remember);
  }, [pathname,search]);

  if (pathname.startsWith("/product/") || pathname === "/checkout") return null;
  const active = tabs.some(([path]) => path === pathname) ? pathname : "/account";
  return <nav className="phone-tabs" aria-label="Үндсэн цэс">
    {tabs.map(([path,label]) => <Link key={path} to={tabPath(path)}
      aria-current={active === path ? "page" : undefined}
      onClick={() => { if (path === pathname) window.scrollTo(0,0); }}
      aria-label={path === "/cart" ? label + " (" + count + ")" : label}>
      {label}{path === "/account" && unread && <i aria-label="Шинэ мэдэгдэл"/>}
    </Link>)}
  </nav>;
}

export function MobileHeader() {
  const {pathname, search, state} = useLocation();
  const navigate = useNavigate();
  const product = useMatch("/product/:id")?.params.id;
  const {favorites,toggle,products} = useStore();
  const saved = product && favorites.includes(product);
  const category = pathname === "/shop" && search;
  const accountTab = pathname === "/account" && new URLSearchParams(search).get("tab");
  if (!product && !category && !accountTab && pathname !== "/checkout" && !pathname.startsWith("/orders")
    && pathname !== "/favorites" && pathname !== "/coupons") return null;
  const returnToPrevious = (product && state?.fromGrid) || (pathname === "/checkout" && state?.item);
  const parent = accountTab && ["personal","notifications","help"].includes(accountTab) ? "/account?tab=settings"
    : category ? "/shop" : product ? "/" : pathname === "/checkout" ? "/cart" + search
    : pathname.startsWith("/orders/") ? "/orders" : "/account";
  return <div className="phone-back">
    <button aria-label="Буцах" onClick={() => returnToPrevious ? navigate(-1) : navigate(parent)}><ChevronLeft/></button>
    {product && products.some(p => p.id === product) && <button aria-label={saved ? "Хадгалснаас хасах" : "Хадгалах"}
      aria-pressed={!!saved} onClick={() => toggle(product)}><Heart fill={saved ? "currentColor" : "none"}/></button>}
    {category && <Link to="/favorites" aria-label="Хадгалсан"><Heart/></Link>}
  </div>;
}

function catalogCategories(categories: Category[]) {
  return categories.filter(c => !["all","sale","new","new_arrivals","new-arrivals"].includes(c.id))
    .sort((a,b) => a.sortOrder-b.sortOrder);
}
const shopLink = (id:string) => "/shop?category=" + encodeURIComponent(id);

function HomePromos({categories, orders}: {categories:Category[]; orders:Order[]}) {
  const {api,user,products,coupons,campaigns} = useStore();
  const order = orders.find(o => !["delivered","cancelled"].includes(o.status) && o.paymentStatus !== "expired");
  const alerts = useQuery({queryKey:["alerts",user?.id], queryFn:api.alerts, enabled:!!user});
  const alert = alerts.data?.find(a => a.status === "triggered" && products.some(p => p.id === a.productId));
  const restocked = products.find(p => p.id === alert?.productId);
  const offered = coupons.filter(c => !c.soldOut && c.claimStatus !== "used").sort((a,b) => b.amount-a.amount);
  const best = offered[0];
  const flash = products.filter(p => p.saleEndsAt && price(p) < p.price)
    .sort((a,b) => Date.parse(a.saleEndsAt!) - Date.parse(b.saleEndsAt!));
  const campaign = campaigns.find(c => c.isActive && c.linkId && ["product","category"].includes(c.linkType));
  return <>
    <div className="phone-strip">Хүргэлт {money(deliveryFeeMnt)}
      {best && <Link className="red" to="/coupons">{best.type === "free_delivery" ? "Үнэгүй хүргэлтийн купон" : "Купон " + money(best.amount)}</Link>}
    </div>
    {order && <Link className="phone-update" to={"/orders/" + encodeURIComponent(order.id)}>
      #{order.id.slice(-6)} · {orderStatus(order)} <ChevronRight size={17}/>
    </Link>}
    {restocked && <Link className="phone-update" to={"/product/" + encodeURIComponent(restocked.id)} state={{fromGrid:true}}>
      {restocked.name} · {alert?.size} дахин ирлээ <ChevronRight size={17}/>
    </Link>}
    {!!categories.length && <nav className="phone-circles" aria-label="Ангиллаар үзэх">
      {categories.slice(0,10).map(c => {
        const photo = products.find(p => p.categoryId === c.id)?.images.find(i => !i.isVideo);
        const src = c.imageUrl || photo?.thumbnailUrl || photo?.url;
        return <Link to={shopLink(c.id)} key={c.id}><span>{src ? <img src={src} alt=""/> : c.name[0]}</span>{c.name}</Link>;
      })}
    </nav>}
    {!!offered.length && <div className="phone-coupons">{offered.map(c => <Offer coupon={c} key={c.id}/>)}</div>}
    {flash.length > 0 && <section className="phone-flash">
      <div className="section-title"><h2>ФЛАШ ХЯМДРАЛ</h2>
        <Countdown end={Date.parse(flash[0].saleEndsAt!)}/>
        <Link to={shopLink("sale")}>Бүгд <ChevronRight/></Link>
      </div>
      <Grid products={flash} quickAdd={false}/>
    </section>}
    {campaign && <Link className="campaign" to={campaign.linkType === "product"
      ? "/product/" + encodeURIComponent(campaign.linkId!) : shopLink(campaign.linkId!)}>
      <img src={campaign.imageUrl} alt={campaign.title}/>
    </Link>}
  </>;
}

function useOrders() {
  const {api,user} = useStore();
  const orders = useQuery({queryKey:["orders",user?.id,false],queryFn:() => api.orders(false),enabled:!!user});
  return (orders.data ?? []).filter(o => !o.customerArchivedAt).sort((a,b) => b.createdAt.localeCompare(a.createdAt));
}

export function MobileHome() {
  const {api, categories, products, favorites} = useStore();
  const [params] = useSearchParams();
  const selected = params.get("category") ?? "";
  const menu = catalogCategories(categories);
  const choices = [{id:"",name:"Бүгд"}, ...(products.some(p => p.isNewArrival) ? [{id:"new",name:"Шинэ"}] : []), ...menu];
  const bar = useRef<HTMLElement>(null);
  useLayoutEffect(() => {
    const link = bar.current?.querySelector<HTMLElement>("[aria-current]");
    if (link && bar.current) bar.current.scrollLeft = link.offsetLeft - (bar.current.clientWidth-link.offsetWidth)/2;
  }, [selected]);
  const orders = useOrders();
  const ordered = orders[0]?.items[0]?.productId;
  const seed = products.find(p => p.id === ordered) ?? products.find(p => favorites.includes(p.id));
  const {data:picks} = useQuery({
    queryKey:["similar", seed?.id], enabled:!!seed && !!api.similar,
    queryFn:() => seed && api.similar ? api.similar(seed.id) : [], staleTime:60000,
  });
  const pool = new Map(products.map(p => [p.id,p]));
  const priority = new Set(picks?.slice(0,10));
  const feed = [...Array.from(priority).flatMap(id => pool.get(id) ?? []), ...products.filter(p => !priority.has(p.id))]
    .filter(p => !selected || (selected === "new" ? p.isNewArrival : p.categoryId === selected));
  return <>
    <header className="phone-home">
      <div><b>R</b><Link className="phone-field" to="/search"><Search size={15}/>Хайх</Link></div>
      <nav ref={bar} className="tabs" aria-label="Ангилал">{choices.map(c =>
        <Link key={c.id} to={c.id ? "/?category=" + encodeURIComponent(c.id) : "/"} replace
          aria-current={selected === c.id ? "page" : undefined}>{c.name}</Link>)}</nav>
    </header>
    {!selected && <HomePromos categories={menu} orders={orders}/>}
    <h2 className="phone-title">ТАНД ЗОРИУЛСАН</h2>
    {feed.length ? <Grid products={feed}/> : <p>Бараа алга.</p>}
  </>;
}

export function MobileShop() {
  const [params] = useSearchParams();
  const {categories, products} = useStore();
  if (params.has("all")) return <MobileSearch all/>;
  if (params.toString()) return <Shop/>;
  const menu = catalogCategories(categories).map(c => ({...c, count:products.filter(p => p.categoryId === c.id).length}));
  const sale = products.filter(p => price(p) < p.price);
  const discount = Math.max(0, ...sale.map(p => Math.round(100*(1-price(p)/p.price))));
  const entries = [...menu, {id:"new",name:"Шинэ ирсэн",count:products.filter(p => p.isNewArrival).length},
    {id:"sale",name:"Хямдрал",count:sale.length}];
  return <div className="phone-menu">
    <div><b>REFLEX</b><Link to="/shop?all=1" aria-label="Хайх"><Search size={19}/></Link></div>
    {entries.map(c => <Link key={c.id} to={shopLink(c.id)}>
      <b>{c.name.toLocaleUpperCase("mn")}</b>
      {c.id === "sale" && discount > 0 && <strong className="red">−{discount}%</strong>}
      <span>{c.count}</span>
    </Link>)}
  </div>;
}

function recentSearches(key:string): string[] {
  try {
    const saved:unknown = JSON.parse(localStorage.getItem(key) ?? "[]");
    if (Array.isArray(saved)) return saved.filter((term):term is string => typeof term === "string").slice(0,10);
  } catch { /* Search also works when browser storage is blocked. */ }
  return [];
}

export function MobileSearch({all = false}: {all?:boolean}) {
  const {products, searchKey:storageKey} = useStore();
  const [params,setParams] = useSearchParams();
  const query = params.get("q") ?? "";
  const [recent,setRecent] = useState(() => recentSearches(storageKey));
  const field = useRef<HTMLInputElement>(null);
  const featured = products.filter(p => p.featured);
  function change(text:string) {
    const next = new URLSearchParams();
    if (all) next.set("all","1");
    if (text) next.set("q",text);
    setParams(next, {replace:true});
  }
  function save(terms:string[]) {
    setRecent(terms);
    try { localStorage.setItem(storageKey, JSON.stringify(terms)); } catch { /* Session only. */ }
  }
  function remember(text:string) {
    const term = text.trim();
    if (term) save([term,...recent.filter(t => t !== term)].slice(0,10));
  }
  return <>
    <form className="phone-field phone-search" role="search" onSubmit={e => {
      e.preventDefault();
      field.current?.blur();
      remember(query);
    }}>
      <Search size={16}/>
      <input ref={field} type="search" aria-label="Бараа, брэнд хайх" placeholder="Бараа, брэнд хайх" autoFocus={!all && !query}
        maxLength={100} value={query} onChange={e => change(e.target.value)}/>
      {query && <button type="button" aria-label="Арилгах" onClick={() => { change(""); field.current?.focus(); }}><X size={18}/></button>}
    </form>
    {all || query.trim() ? <div className="phone-results" onClick={e => {
      if (e.target instanceof Element && e.target.closest(".tile a, .plus")) remember(query);
    }}><Shop/></div> : <>
      {recent.length > 0 && <>
        <div className="phone-title"><h2>СҮҮЛД ХАЙСАН</h2><button onClick={() => save([])}>Цэвэрлэх</button></div>
        <div className="phone-history">{recent.map(term =>
          <button key={term} onClick={() => { change(term); remember(term); }}>{term}</button>)}</div>
      </>}
      <h2 className="phone-title">ЭРЭЛТТЭЙ</h2>
      <Grid products={(featured.length ? featured : products).slice(0,12)} quickAdd={false}/>
    </>}
  </>;
}
