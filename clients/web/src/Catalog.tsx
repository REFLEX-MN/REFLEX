import { useEffect, useState } from "react";
import { Link, useSearchParams } from "react-router-dom";
import { ArrowRight, SlidersHorizontal } from "lucide-react";
import { useMutation } from "@tanstack/react-query";
import type { Coupon } from "@reflex/contracts";
import { useStore } from "./store";
import { Grid } from "./Grid";
import { Modal } from "./Modal";
import { money, price } from "./pricing";
import { collection } from "./collection";

export function Countdown({end}: {end:number}) {
  const [now, setNow] = useState(Date.now);
  useEffect(() => {
    const timer = setInterval(() => setNow(Date.now()), 1000);
    return () => clearInterval(timer);
  }, []);
  const seconds = Math.max(0, Math.ceil((end-now)/1000));
  return <time>{[Math.floor(seconds/3600), Math.floor(seconds/60)%60, seconds%60].map(n => String(n).padStart(2,"0")).join(" : ")}</time>;
}

export function Offer({coupon}: {coupon:Coupon}) {
  const {api, user, refresh, loginForCoupon, notify, tabPath} = useStore();
  const claim = useMutation({
    mutationFn: () => api.claim(coupon.id),
    onSuccess: async () => { await refresh(); notify("Купон авлаа"); },
    onError: () => notify("Купон авах боломжгүй байна"),
  });
  return <div className="offer">
    <b>{coupon.type === "free_delivery" ? "Үнэгүй хүргэлт" : money(coupon.amount)}</b>
    <span>{money(coupon.minSubtotal)}-с дээш захиалгад</span>
    {coupon.claimStatus === "claimed" ? <Link to={tabPath("/cart")}>Авсан <ArrowRight/></Link>
      : <button onClick={() => user ? claim.mutate() : loginForCoupon(coupon.id)} disabled={coupon.soldOut || claim.isPending || coupon.claimStatus === "used"}>
        {coupon.claimStatus === "used" ? "Ашигласан" : coupon.soldOut ? "Дууссан" : "Купон авах"} <ArrowRight/>
      </button>}
  </div>;
}

export function Coupons() {
  const {coupons} = useStore();
  return <><h1 className="section-title">Купон</h1>{coupons.map(c => <Offer coupon={c} key={c.id}/>)}
    {!coupons.length && <p>Одоогоор купон алга.</p>}</>;
}

export function Home() {
  const {products, coupons, campaigns} = useStore();
  const promo = coupons.find(c => !c.soldOut && c.claimStatus !== "used");
  const flash = products.filter(p => p.saleEndsAt && price(p) < p.price);
  const featured = flash.slice(0,4);
  const feed = products.filter(p => !featured.includes(p));
  const campaign = campaigns.find(c => c.isActive && c.linkId && ["product","category"].includes(c.linkType));
  return <>
    {promo && <Offer coupon={promo}/>}
    {campaign && <Link className="campaign" to={(campaign.linkType === "product" ? "/product/" : "/shop?category=") + encodeURIComponent(campaign.linkId!)}>
      <img src={campaign.imageUrl} alt={campaign.title}/>
    </Link>}
    {flash.length > 0 && <>
      <div className="section-title"><h2>ФЛАШ ХЯМДРАЛ</h2>
        <Countdown end={Math.min(...flash.map(p => Date.parse(p.saleEndsAt!)))}/>
        <Link to="/shop?category=sale">Бүгд <ArrowRight/></Link>
      </div>
      <Grid products={featured}/>
    </>}
    {feed.length > 0 && <>
      <div className="section-title"><h2>ТАНД ЗОРИУЛСАН</h2><Link to="/shop">Бүгд <ArrowRight/></Link></div>
      <Grid products={feed}/>
    </>}
    {!products.length && <p>Бараа алга.</p>}
  </>;
}

export function Favorites() {
  const {products, favorites} = useStore();
  const saved = products.filter(p => favorites.includes(p.id));
  return <><h1 className="section-title">Хадгалсан</h1>
    {saved.length ? <Grid products={saved}/> : <Link className="secondary" to="/shop">Бараа үзэх</Link>}</>;
}

export function Shop() {
  const store = useStore();
  const [params, setParams] = useSearchParams();
  const [open,setOpen] = useState(false);
  const category = params.get("category");
  const query = params.get("q");
  const name = category === "new" ? "Шинэ ирсэн" : category === "sale" ? "Хямдрал"
    : store.categories.find(c => c.id === category)?.name ?? "Бүх бараа";
  const {matches, sizes, ceiling, min, max, selected, hasPreorders} = collection(store, params);
  function change(key: string, value: string) {
    const next = new URLSearchParams(params);
    if (key === "size") {
      if (selected.includes(value)) {
        next.delete(key);
        for (const size of selected) if (size !== value) next.append(key, size);
      } else next.append(key, value);
    } else if (value) next.set(key,value);
    else next.delete(key);
    if (key === "ready" || key === "preorder") next.delete(key === "ready" ? "preorder" : "ready");
    setParams(next, {replace:true});
  }
  function reset() {
    const next = new URLSearchParams();
    if (category) next.set("category",category);
    if (query) next.set("q",query);
    if (params.has("all")) next.set("all","1");
    setParams(next, {replace:true});
  }
  const filters = <div className="filters">
    <h3><SlidersHorizontal size={18}/> Шүүлтүүр</h3>
    {sizes.length > 0 && <fieldset><legend>Хэмжээ</legend>
      <div className="size-list">{sizes.map(s => <button key={s} aria-pressed={selected.includes(s)} onClick={() => change("size", s)}>{s}</button>)}</div>
    </fieldset>}
    <fieldset><legend>Үнэ</legend>
      <div className="price-range">
        <input type="range" aria-label="Доод үнэ" min="0" max={ceiling} value={min} onChange={e => change("min", String(Math.min(max,+e.target.value)))}/>
        <input type="range" aria-label="Дээд үнэ" min="0" max={ceiling} value={max} onChange={e => change("max", String(Math.max(min,+e.target.value)))}/>
      </div>
      <div className="limits"><span>{money(min)}</span><span>{money(max)}</span></div>
    </fieldset>
    <fieldset><legend>Бэлэн байдал</legend>
      <label><input type="checkbox" checked={params.has("ready")} onChange={e => change("ready",e.target.checked ? "1" : "")}/>Бэлэн бараа</label>
      {hasPreorders && <label><input type="checkbox" checked={params.has("preorder")} onChange={e => change("preorder", e.target.checked ? "1" : "")}/>Урьдчилсан захиалга</label>}
    </fieldset>
    {category !== "sale" && <fieldset><legend>Хямдрал</legend>
      <label><input type="checkbox" checked={params.has("sale")} onChange={e => change("sale", e.target.checked ? "1" : "")}/>Зөвхөн хямдралтай</label>
    </fieldset>}
    <button className="reset" onClick={reset}>Бүгдийг цэвэрлэх</button>
    {open && <button className="primary" onClick={() => setOpen(false)}>Үзэх ({matches.length})</button>}
  </div>;
  return <>
    <div className="section-title catalog-title"><h1>{store.phone && query ? "Илэрц (" + matches.length + ")" : query ? "“" + query + "”" : name.toUpperCase()}</h1>
      <span className="muted">{matches.length} бараа</span>
      <button className="filter-open" onClick={() => setOpen(true)}><SlidersHorizontal/> Шүүх</button>
      <select aria-label="Эрэмбэлэх" value={params.get("sort") || ""} onChange={e => change("sort", e.target.value)}>
        {query && <option value="">Хамаарлаар</option>}
        <option value={query ? "newest" : ""}>Шинэ эхэнд</option><option value="asc">Үнэ өсөхөөр</option>
        <option value="desc">Үнэ буурахаар</option><option value="discount">Их хямдралтай</option>
      </select>
    </div>
    <div className="catalog">
      <aside>{filters}</aside>
      {open && <Modal title="Шүүлтүүр" close={() => setOpen(false)}>{filters}</Modal>}
      {matches.length ? <Grid products={matches}/> : <div><h2>Илэрц олдсонгүй</h2><p>Өөр үгээр хайж үзнэ үү.</p><Link to={store.phone ? "/shop?all=1" : "/shop"} className="secondary">Бүх бараа</Link></div>}
    </div>
  </>;
}
