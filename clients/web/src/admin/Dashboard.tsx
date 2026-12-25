import { useQuery } from "@tanstack/react-query";
import { money } from "../pricing";
import type { AdminApi } from "./api";
import { Result, Thumb } from "./shared";

export function Dashboard({api}:{api:AdminApi}) {
  const query = useQuery({queryKey:["admin","dashboard"],queryFn:api.dashboard});
  return <Result query={query}>{({productInsights:stats,activeProducts,draftProducts,archivedProducts})=><>
    <div className="section-title"><h1>Тайлан</h1><span className="muted">Сүүлийн {stats.windowDays} хоног</span></div>
    <div className="adm-stats">
      <div>Апп, вэб захиалгын орлого<strong>{money(stats.revenue)}</strong></div>
      <div>Төлөгдсөн захиалга<strong>{stats.paidOrders}</strong></div>
      <div>Зарагдсан бараа<strong>{stats.unitsSold} ш</strong></div>
    </div>
    <div className="adm-split">
      <section><div className="section-title"><h2>Эрэлттэй бараа</h2></div>
        {!stats.topProducts.length && <p className="muted">Борлуулалт алга.</p>}
        {stats.topProducts.map(p=><div className="adm-item" key={p.productId}>
          <Thumb src={p.imageUrl}/><span>{p.name}<small>{p.quantitySold} ш</small></span><b>{money(p.revenue)}</b>
        </div>)}
      </section>
      <section><div className="section-title"><h2>Үлдэгдэл</h2></div>
        <p className="muted">Идэвхтэй {activeProducts} · Ноорог {draftProducts} · Архив {archivedProducts}</p>
        {[...stats.outOfStock,...stats.lowStock].map(p=><div className="adm-item" key={p.productId}>
          <Thumb src={p.imageUrl}/><span>{p.name}<small>{p.outOfStockSizes.join(", ")}</small></span>
          <b className={!p.totalStock?"red":""}>{p.totalStock ? p.totalStock+" ш" : "Дууссан"}</b>
        </div>)}
      </section>
    </div>
  </>}</Result>;
}
