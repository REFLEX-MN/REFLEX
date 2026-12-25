import { useLayoutEffect, useRef, useState } from "react";
import { Link, useNavigate, useParams } from "react-router-dom";
import { useQuery, useMutation, useMutationState } from "@tanstack/react-query";
import { Heart, Play, Star } from "lucide-react";
import type { Product } from "@reflex/contracts";
import { useStore } from "./store";
import { money, price, stock, preorder } from "./pricing";
import { RequestError } from "./requestError";
import { Grid } from "./Grid";
import "./detail.css";

// Same measurements as the storefront's SizeGuideSheet, in centimeters.
const measurements: Record<string, string[]> = {
  XS: ["82-86", "62-66", "86-90"], S: ["86-90", "66-70", "90-94"],
  M: ["90-94", "70-74", "94-98"], L: ["94-98", "74-78", "98-102"],
  XL: ["98-102", "78-82", "102-106"], XXL: ["102-108", "82-88", "106-112"],
  XXXL: ["108-114", "88-94", "112-118"], XXXXL: ["114-120", "94-100", "118-124"],
};

function SizeGuide({ sizes }: { sizes: string[] }) {
  const shoes = sizes.some(size => Number(size) >= 35 && Number(size) <= 46);
  const rows = sizes.filter(size => shoes ? Number(size) >= 35 && Number(size) <= 46 : Object.hasOwn(measurements, size));
  if (!rows.length) return null;
  return <details className="pd-guide">
    <summary>Хэмжээний хүснэгт</summary>
    <p>{shoes ? "Өсгийнөөс хамгийн урт хуруу хүртэл хэмжинэ." : "Цээж, ташааны хамгийн өргөн, бэлхүүсний хамгийн нарийн хэсгээр хэмжинэ."} (см)</p>
    <table>
      <thead><tr><th>Хэмжээ</th>{shoes ? <th>Хөлийн урт</th> : <><th>Цээж</th><th>Бэлхүүс</th><th>Ташаа</th></>}</tr></thead>
      <tbody>{rows.map(size => <tr key={size}><th>{size}</th>
        {shoes ? <td>{(Number(size) / 2 + 5).toFixed(1)}</td> : measurements[size].map((m,i) => <td key={i}>{m}</td>)}
      </tr>)}</tbody>
    </table>
  </details>;
}

function Restock({ id, size }: { id: string; size: string }) {
  const { user, api, login, refresh } = useStore();
  const alerts = useQuery({ queryKey: ["alerts", user?.id], queryFn: () => api.alerts(), enabled: !!user });
  const active = alerts.data?.some(a => a.productId === id && a.size === size && a.status === "active");
  const change = useMutation({
    mutationFn: () => api.alert(id, size, !active),
    onSuccess: refresh,
  });
  return <>
    <button className="secondary" disabled={change.isPending || (!!user && alerts.isLoading)}
      onClick={() => !user ? login() : alerts.isError ? void alerts.refetch() : change.mutate()}>
      {alerts.isError ? "Дахин оролдох" : active ? "Мэдэгдэл цуцлах" : "Дахин ирэхэд мэдэгдэх"}
    </button>
    {change.isError && <p className="error" role="alert">{change.error.message}</p>}
  </>;
}

function Reviews({ productId }: { productId: string }) {
  const { user, login, api, refresh } = useStore();
  const [rating, setRating] = useState(0);
  const reviews = useQuery({ queryKey: ["reviews", productId], queryFn: () => api.reviews(productId) });
  // Pending submissions are private and do not appear in the public review list.
  const mutationKey = ["submit-review",user?.id,productId];
  const submitted = useMutationState({
    filters:{mutationKey},
    select:({state}) => state.status === "success" ||
      (state.error instanceof RequestError && state.error.code === "review_exists"),
  }).some(Boolean);
  const send = useMutation({
    mutationKey,
    mutationFn: (comment: string) => api.review({ productId, userName: user?.fullName?.trim() || "Хэрэглэгч", rating, comment }),
    onSuccess: refresh,
  });
  const list = reviews.data ?? [];
  const average = list.length ? (list.reduce((sum, r) => sum + r.rating, 0) / list.length).toFixed(1) : "";
  return <details className="pd-reviews">
    <summary>Үнэлгээ ба сэтгэгдэл {reviews.data && (average ? ' · ★ ' + average + ' (' + list.length + ')' : '(0)')}</summary>
    {reviews.isError && <button className="secondary" onClick={() => void reviews.refetch()}>Дахин ачаалах</button>}
    {list.map(item => <article key={item.id}>
      <strong>{item.userName} · {"★".repeat(item.rating)}</strong>
      {item.isVerifiedPurchase && <small> · Баталгаажсан худалдан авалт</small>}
      {item.title && <h4>{item.title}</h4>}
      {item.comment && <p>{item.comment}</p>}
    </article>)}
    {!user ? <button className="secondary" onClick={login}>Нэвтэрч сэтгэгдэл бичих</button> :
      submitted ? <p role="status">Сэтгэгдлийг хүлээн авлаа.</p> :
      !list.some(r => r.userId === user.id) && <form onSubmit={event => {
        event.preventDefault();
        send.mutate(String(new FormData(event.currentTarget).get("comment")).trim());
      }}>
        <strong>Сэтгэгдэл бичих</strong>
        <div>{[1,2,3,4,5].map(n => <button key={n} type="button" aria-label={n + " од"}
          aria-pressed={n === rating} onClick={() => setRating(n)}><Star fill={n <= rating ? "currentColor" : "none"}/></button>)}</div>
        <textarea name="comment" rows={3} maxLength={500} aria-label="Сэтгэгдэл" placeholder="Сэтгэгдэл (заавал биш)" />
        <button className="secondary" disabled={!rating || send.isPending}>Илгээх</button>
        {send.isError && <p className="error" role="alert">{send.error.message}</p>}
      </form>}
  </details>;
}

type Options = { product: Product; onClose?: () => void };

function ProductPanel({ product, onClose }: Options) {
  const { favorites, toggle, add, user, phone, tabPath } = useStore();
  const sheet = phone && !!onClose;
  const navigate = useNavigate();
  const choices = useRef<HTMLDivElement>(null);
  const [missingSize, setMissingSize] = useState(false);
  const [selectedColor, setColor] = useState(product.colors[0]);
  const color = product.colors.includes(selectedColor) ? selectedColor : product.colors[0];
  const [selectedSize, setSize] = useState("");
  const size = product.sizes.includes(selectedSize) ? selectedSize : product.sizes.length === 1 ? product.sizes[0] : "";
  const [index, setIndex] = useState(0);
  const [added, setAdded] = useState(false);
  useLayoutEffect(() => {
    if (selectedColor === color) return;
    setColor(color);
    setIndex(0);
    setAdded(false);
  },[color,selectedColor]);
  const [adding, setAdding] = useState(false);
  const inFlight = useRef(false);
  const mounted = useRef(false);
  useLayoutEffect(() => {
    mounted.current = true;
    return () => { mounted.current = false; };
  }, []);
  const eta = preorder(product);
  const [accepted, setAccepted] = useState(false);
  const saved = favorites.includes(product.id);
  const count = stock(product, size);
  const media = [...product.images].sort((a,b) => a.sortOrder - b.sortOrder);
  if (product.videoUrl && !media.some(m => m.url === product.videoUrl)) {
    media.push({ url: product.videoUrl, isVideo: true, sortOrder: media.length });
  }
  if (color) media.sort((a,b) => Number(b.color === color) - Number(a.color === color));
  const current = sheet ? media.find(item => !item.isVideo) : media[index] ?? media[0];
  const item = {productId:product.id, size, color, quantity:1};
  async function purchase(action:"cart"|"pickup"|"delivery") {
    if (inFlight.current) return;
    if (!size) {
      setMissingSize(true);
      choices.current?.scrollIntoView({block:"center"});
      return;
    }
    if (action !== "cart") {
      navigate("/checkout?direct=1&delivery=" + action, {state:{item}});
      return;
    }
    inFlight.current = true;
    setAdding(true);
    try {
      if (await add(item) && mounted.current) {
        setAdded(true);
        onClose?.();
      }
    } finally {
      inFlight.current = false;
      if (mounted.current) setAdding(false);
    }
  }
  const amount = price(product);
  return <div className={onClose ? "pd-quick" : "pd-view"}>
    <div className="pd-gallery">
      {current && (current.isVideo ? <video src={current.url} controls playsInline preload="metadata" /> :
        <img src={current.url} alt={product.name} />)}
      {!onClose && media.length > 1 && <div className="pd-thumbs">{media.map((image, i) =>
        <button key={i} aria-label={"Зураг " + (i+1)} aria-pressed={i===index} onClick={() => setIndex(i)}>
          {image.isVideo ? <Play /> : <img src={image.thumbnailUrl || image.url} alt="" />}
        </button>)}</div>}
    </div>
    <div className="pd-info">
      <div className="pd-name">
        {onClose ? <h2>{product.name}</h2> : <h1>{product.name}</h1>}
        {!phone && <button aria-label={saved ? "Хадгалснаас хасах" : "Хадгалах"} aria-pressed={saved} onClick={() => toggle(product.id)}>
          <Heart fill={saved ? "currentColor" : "none"} />
        </button>}
      </div>
      <strong className="pd-price">{money(amount)} {amount < product.price && <s className="muted">{money(product.price)}</s>}</strong>
      {product.colors.length > (phone ? 1 : 0) && <div>
        <b>Өнгө</b>
        <div className="pd-choices">{product.colors.map(c => <button key={c} disabled={adding} aria-pressed={color === c}
          onClick={() => { setColor(c); setIndex(0); setAdded(false); }}>{c}</button>)}</div>
      </div>}
      <div ref={choices}>
        <b>Хэмжээ</b>
        {missingSize && <p role="alert" className="red">Хэмжээ сонгоно уу.</p>}
        <div className="pd-choices">{product.sizes.map(s => <button key={s} disabled={adding || (sheet && !stock(product,s))} aria-pressed={size === s}
          className={stock(product,s) ? "" : "pd-empty"} onClick={() => { setSize(s); setMissingSize(false); setAdded(false); }}>{s}</button>)}</div>
        {!sheet && <SizeGuide sizes={product.sizes} />}
      </div>
      {!sheet && size && count > 0 && count <= 3 && <span>Зөвхөн {count} үлдсэн</span>}
      {eta && (!size || count > 0) && <label className="pd-preorder">
        <input type="checkbox" disabled={adding} checked={accepted} onChange={event => setAccepted(event.target.checked)} />
        Урьдчилсан захиалга {eta.etaMinDays}–{eta.etaMaxDays} хоногийн дараа ирэхийг зөвшөөрч байна.
      </label>}
      {!product.sizes.length ? <span>Дууссан</span> : size && !count ? <>
        <span>{size} · Дууссан</span>
        <Restock key={size} id={product.id} size={size} />
      </> : phone && !sheet ? <div className="phone-buy">
        <button className="secondary" disabled={adding || (!!eta && !accepted)} onClick={() => purchase("pickup")}>Дэлгүүрээс авах</button>
        <button className="primary" disabled={adding || (!!eta && !accepted)} onClick={() => purchase("delivery")}>
          {eta ? "Урьдчилж захиалах" : "Шууд авах"}
        </button>
        <button disabled={adding || (!!eta && !accepted)} onClick={() => purchase("cart")}>Сагсанд нэмэх</button>
      </div> : <button className="primary" disabled={adding || !size || (!!eta && !accepted)}
        onClick={() => purchase("cart")}>{sheet ? "Сагслах" : "Сагсанд нэмэх"}</button>}
      {added && <Link to={tabPath("/cart")}>Сагс харах →</Link>}
      {sheet ? null : onClose ? <Link to={"/product/" + encodeURIComponent(product.id)} onClick={onClose}>Дэлгэрэнгүй →</Link> : <>
        {product.description && <details open><summary>Дэлгэрэнгүй</summary><p>{product.description}</p></details>}
        <Reviews key={user?.id} productId={product.id} />
      </>}
    </div>
  </div>;
}

export function QuickAdd({ product, onClose }: Required<Options>) {
  return <ProductPanel key={product.id} product={product} onClose={onClose} />;
}

export function ProductDetail() {
  const { id } = useParams();
  const { products, categories, phone } = useStore();
  const product = products.find(p => p.id === id);
  if (!product) return <p>Бараа олдсонгүй. <Link to="/shop">Дэлгүүр</Link></p>;
  const category = categories.find(c => c.id === product.categoryId);
  const others = products.filter(p => p.id !== id);
  const similar = others.filter(p => p.categoryId === product.categoryId);
  return <div className="pd-page">
    {!phone && <div className="pd-path"><Link to="/shop">Дэлгүүр</Link>{category && " / " + category.name}</div>}
    <ProductPanel key={product.id} product={product} />
    {!!others.length && <><h2>{similar.length ? "Төстэй бараа" : "Бусад бараа"}</h2>
      <Grid products={(similar.length ? similar : others).slice(0,4)} /></>}
  </div>;
}
