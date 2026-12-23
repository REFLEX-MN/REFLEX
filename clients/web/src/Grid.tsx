import { useState } from "react";
import { Link } from "react-router-dom";
import { Heart, Plus } from "lucide-react";
import type { CatalogProduct } from "./types";
import { useStore } from "./store";
import { price, preorder, money } from "./pricing";
import { Modal } from "./Modal";
import { QuickAdd } from "./ProductDetail";

export function Grid({products, quickAdd = true}: {products: CatalogProduct[]; quickAdd?: boolean}) {
  const {favorites, toggle, phone} = useStore();
  const [selected, select] = useState<string>();
  const quick = products.find(p => p.id === selected);
  const close = () => select(undefined);
  return <div className="grid">
    {products.map((p, index) => {
      const saved = favorites.includes(p.id);
      const amount = price(p);
      const photo = p.images.find(m => !m.isVideo);
      const soldOut = !Object.values(p.stock).some(q => q > 0);
      const sale = amount < p.price;
      const eta = preorder(p);
      return <article className="tile" key={p.id}>
        <Link state={{fromGrid:true}} to={"/product/" + encodeURIComponent(p.id)} aria-label={p.name}>
          <div className="photo">
            {photo && <img src={photo.thumbnailUrl || photo.url} alt="" loading={index < 4 ? "eager" : "lazy"} />}
            {soldOut ? !phone && <b>Дууссан</b> : sale && <b className="discount">−{Math.round(100 * (1 - amount / p.price))}%</b>}
          </div>
          <div className="tile-info">{p.name}
            {phone && soldOut ? <strong className="muted">Дууссан</strong> :
              <strong className={sale ? "sale-price" : undefined}>{money(amount)} {sale && <s>{money(p.price)}</s>}</strong>}
            {phone && <small className="tile-stats">
              {!!p.ratingCount && !!p.ratingAvg && <span>★ {p.ratingAvg.toFixed(1)} ({p.ratingCount})</span>}
              {!!p.soldCount && <span>{p.soldCount} зарагдсан</span>}
            </small>}
            {eta && <small>Урьдчилсан · {eta.etaMinDays}–{eta.etaMaxDays} хоног</small>}
          </div>
        </Link>
        <button className="save" aria-pressed={saved} aria-label={p.name + " хадгалах"} onClick={() => toggle(p.id)}>
          <Heart fill={saved ? "white" : "none"}/>
        </button>
        {quickAdd && !soldOut && !(phone && eta) && <button className="plus" aria-label={p.name + " нэмэх"} onClick={() => select(p.id)}><Plus size={18} /></button>}
      </article>;
    })}
    {quick && <Modal title={quick.name} close={close}><QuickAdd product={quick} onClose={close}/></Modal>}
  </div>;
}
