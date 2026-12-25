import { useEffect, useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { ArrowLeft, ArrowRight, ChevronRight, Package, Phone, Store, Truck } from "lucide-react";
import type { OrderStatus } from "@reflex/contracts";
import { money } from "../pricing";
import { paymentSummary, status } from "../Purchase";
import { errorText, nextStep, orderLimit, type AdminApi, type AdminOrder } from "./api";
import { date, Filters, matches, More, Result, Thumb, useWrite } from "./shared";

export function Orders({api,q}:{api:AdminApi;q:string}) {
  const query = useQuery({queryKey:["admin","orders"],queryFn:api.orders});
  return <Result query={query}>{orders=><Queue api={api} orders={orders} q={q}/>}</Result>;
}

function needsRefund(o:AdminOrder) {
  return o.status==="cancelled" && o.paymentStatus==="paid" && o.refundRequest?.status!=="confirmed";
}
function summary(o:AdminOrder) {
  if (needsRefund(o) && !o.refundRequest) {
    return {label:"Буцаалт бүртгэгдээгүй",amount:o.paymentSession?.paidAmount ?? o.total};
  }
  return paymentSummary(o);
}
const filters = [
  ["all","Бүгд"],["pending","Шинэ"],["confirmed","Баталгаажсан"],["processing","Бэлтгэж байна"],
  ["shipped","Илгээсэн"],["delivered","Дууссан"],["cancelled","Цуцалсан"],["refund","Буцаалт"],
];
function Queue({api,orders,q}:{api:AdminApi;orders:AdminOrder[];q:string}) {
  const [filter,setFilter] = useState("all");
  const [shown,show] = useState(40);
  const [selected,select] = useState("");
  const found = orders.filter(o=>matches(q.replace(/^#/,""),o.id,o.phone,...o.items.map(i=>i.productName)));
  const inGroup = (key:string,o:AdminOrder)=>key==="all" || (key==="refund" ? needsRefund(o) : o.status===key);
  const rows = found.filter(o=>inGroup(filter,o));
  const focus = rows.find(o=>o.id===selected);
  const [pinned,pin] = useState("");
  const current = focus ?? rows.find(o=>o.id===pinned) ?? rows[0];
  useEffect(()=>pin(current?.id??""),[current?.id]);
  return <div className={focus ? "adm-focused" : ""}>
    <div className="adm-list-title">
      <div className="section-title"><h1>Захиалгууд</h1><span className="muted">{rows.length}</span></div>
      {orders.length>=orderLimit && <p className="muted">Сүүлийн {orderLimit} захиалгаас хайна.</p>}
      <Filters value={filter} select={key=>{setFilter(key);select("");show(40);}}
        choices={filters.map(([key,label])=>[key,label,found.filter(o=>inGroup(key,o)).length])}/>
    </div>
    {!current ? <p className="muted">Захиалга олдсонгүй.</p> : <div className="adm-split">
      <section className="adm-orders" aria-label="Захиалгын жагсаалт">
        {rows.slice(0,shown).map(o=><button key={o.id} className="adm-order" data-state={o.status}
          aria-pressed={o.id===current.id} onClick={()=>{select(o.id);if (window.matchMedia("(max-width:850px)").matches) window.scrollTo(0,0);}}>
          <Thumb src={o.items[0]?.productImageUrl}/>
          <span><b>#{o.id}</b><small>{date(o.createdAt)} · {o.phone}</small></span>
          <span className="adm-row-status"><b>{status(o)}</b><small>{o.deliveryOption==="pickup"?"Очиж авах":"Хүргэлт"}</small></span>
          <span className="adm-end"><b>{money(summary(o).amount)}</b><small className={needsRefund(o)?"red":""}>{summary(o).label}</small></span>
          <ChevronRight size={16}/>
        </button>)}
        <More total={rows.length} shown={shown} show={show}/>
      </section>
      <aside className="adm-detail" aria-label="Захиалгын мэдээлэл">
        <button className="adm-back" onClick={()=>select("")}><ArrowLeft size={18}/> Захиалгууд</button>
        <Detail key={current.id} order={current} api={api}/>
      </aside>
    </div>}
  </div>;
}

function Detail({order:o,api}:{order:AdminOrder;api:AdminApi}) {
  const update = useWrite((change:{status:OrderStatus;before:OrderStatus;payment:AdminOrder["paymentStatus"]},key) =>
    api.status({id:o.id,status:change.before,paymentStatus:change.payment},change.status,key));
  const advance = (status:OrderStatus) => update.mutate({status,before:o.status,payment:o.paymentStatus});
  const step = nextStep(o);
  const closed = ["cancelled","delivered"].includes(o.status);
  const address = o.deliveryAddress;
  const phone = address?.phone || o.phone;
  const pickup = o.deliveryOption==="pickup";
  return <>
    <div className="adm-pair"><h2>#{o.id}</h2><span className="muted">{date(o.createdAt)}</span></div>
    <p className="adm-flag" data-state={o.status}>{status(o)}</p>
    {o.items.map((i,index)=><div className="adm-item" key={index}>
      <Thumb src={i.productImageUrl}/>
      <div><b>{i.productName}</b><small>{[i.color,i.size,i.quantity+" ш"].filter(Boolean).join(" · ")}</small>
        {i.preorder && <small className="red">Урьдчилсан захиалга</small>}
        {i.lineCode && <small>{i.lineCode}</small>}
      </div><b>{money(i.unitPrice*i.quantity)}</b>
    </div>)}
    <div className="adm-block">
      <div className="adm-pair muted"><span>Барааны дүн</span>{money(o.subtotal)}</div>
      {o.discount>0 && <div className="adm-pair muted"><span>Хөнгөлөлт</span>−{money(o.discount)}</div>}
      {!pickup && <div className="adm-pair muted"><span>Хүргэлт</span>{money(o.deliveryFee)}</div>}
      <div className="adm-pair"><b>Нийт</b><strong>{money(o.total)}</strong></div>
      <div className="adm-pair"><span>{o.paymentMethod.toUpperCase()}</span>
        <span className={needsRefund(o)?"red":o.paymentStatus==="paid"?"adm-paid":"muted"}>{summary(o).label}</span></div>
      {o.refundRequest && <span>{o.refundRequest.status==="requested"?"Буцаалт хүлээгдэж байна":"Буцаалт хийгдсэн"} · {money(o.refundRequest.amount ?? o.paymentSession?.paidAmount ?? o.total)}</span>}
      {needsRefund(o) && !o.refundRequest && <b className="red">Буцаалтыг шалгаж бүртгэнэ үү · {money(summary(o).amount)}</b>}
    </div>
    <div className="adm-block">
      <div className="adm-pair"><b>{pickup?<Store size={17}/>:<Truck size={17}/>}{pickup?"Очиж авах":"Хүргэлт"}</b>
        <a href={"tel:"+phone}><Phone size={15}/>{phone}</a></div>
      {address && !pickup && <span>{address.formatted || [address.city,address.district,address.khoroo,address.building,address.apartment].join(", ")}</span>}
      {address?.notes && <span className="muted">{address.notes}</span>}
      {o.notes && <span className="muted">{o.notes}</span>}
      {o.deliveryJob?.handoff && <b>Boxfox · {o.deliveryJob.handoff.handoffCode}</b>}
      {o.status==="cancelled" && o.deliveryJob && o.deliveryJob.status!=="cancelled"
        ? <span className="error">Boxfox цуцлалт баталгаажаагүй. Хүргэлт, үлдэгдлийг шалгана уу.</span>
        : o.deliveryJob?.status.startsWith("failed") && <span className="error">Хүргэлт бүртгэхэд алдаа гарлаа.</span>}
    </div>
    {!closed && <div className="adm-actions">
      {step ? <button className="primary" disabled={update.isPending} onClick={()=>{
        if (window.confirm("#"+o.id+" · "+step.label+"?")) advance(step.status);
      }}>{step.status==="processing"?<Package size={18}/>:null}{step.label} <ArrowRight size={18}/></button> :
        <p className="muted">{o.paymentStatus==="refunded"?"Төлбөрийг буцаасан байна.":"Төлбөр баталгаажаагүй тул захиалгыг үргэлжлүүлэх боломжгүй."}</p>}
      {o.status!=="shipped" && <button className="secondary" disabled={update.isPending} onClick={()=>{
        const warning = o.paymentStatus==="paid" ? " Төлбөр автоматаар буцаагдахгүй." : "";
        if (window.confirm("#"+o.id+" захиалгыг цуцлах уу?"+warning)) advance("cancelled");
      }}>Захиалга цуцлах</button>}
      {update.error && <span className="error" role="alert">{errorText(update.error)}</span>}
    </div>}
  </>;
}
