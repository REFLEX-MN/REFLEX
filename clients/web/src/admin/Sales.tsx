import { useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { Plus, X } from "lucide-react";
import { ManualSaleMutationSchema } from "@reflex/contracts";
import { z } from "zod";
import { RequestError } from "../requestError";
import { Modal } from "../Modal";
import { money, price } from "../pricing";
import { errorText, type AdminApi, type AdminProduct, type SaleInput } from "./api";
import { date, matches, Result, Thumb, useWrite } from "./shared";

const channels = {store:"Дэлгүүр",instagram:"Instagram",facebook:"Facebook",shoppy:"Shoppy",other:"Бусад"};
const methods = {cash:"Бэлэн",card:"Карт",transfer:"Шилжүүлэг",qpay:"QPay"};
const pendingSale = z.object({key:z.string().uuid(), data:ManualSaleMutationSchema});
type Attempt = z.infer<typeof pendingSale>;

function readAttempt(storageKey:string) {
  try {
    const raw = sessionStorage.getItem(storageKey);
    return raw ? pendingSale.parse(JSON.parse(raw)) : null;
  } catch {
    return "unavailable" as const;
  }
}

export function Sales({api,q,isAdmin,storageKey}:{api:AdminApi;q:string;isAdmin:boolean;storageKey:string}) {
  const [pending,setPending] = useState(()=>readAttempt(storageKey));
  const record = useWrite(async (attempt:Attempt)=>{
    const current = readAttempt(storageKey);
    if (current==="unavailable" || (current && current.key!==attempt.key)) throw new RequestError("sale_storage");
    // Retain the exact approved request across dialog closure, re-authentication and reload.
    sessionStorage.setItem(storageKey,JSON.stringify(attempt));
    setPending(attempt);
    setOpen(false);
    try {
      await api.sell(attempt.data,attempt.key);
    } catch (error) {
      // Only an explicit business rejection is safe to discard. A timeout or
      // post-commit failure must be retried with the original payload and key.
      if (error instanceof RequestError && ["product_out_of_stock","prepayment_required","not_found",
        "manual_sale_unknown_color","manual_sale_channel_name_required","product_inactive"].includes(error.code)) {
        sessionStorage.removeItem(storageKey);
        setPending(null);
      }
      throw error;
    }
    sessionStorage.removeItem(storageKey);
    setPending(null);
  });
  const [open,setOpen] = useState(false);
  const sales = useQuery({queryKey:["admin","sales"],queryFn:api.sales});
  const products = useQuery({queryKey:["admin","products"],queryFn:api.products,enabled:open});
  const undo = useWrite(api.voidSale);
  return <>
    <div className="section-title"><h1>Борлуулалт</h1>
      <button className="primary" disabled={!!pending || record.isPending} onClick={()=>{record.reset();setOpen(true);}}><Plus size={18}/>Бүртгэх</button></div>
    {pending==="unavailable" ? <p role="alert" className="error">{errorText(new RequestError("sale_storage"))}</p>
      : pending && !record.isPending && <div role="alert" className="adm-hint">
        <p>Өмнөх борлуулалт баталгаажаагүй. Жагсаалтыг шалгаад ижил хүсэлтээр үргэлжлүүлнэ үү.</p>
        <button className="secondary" onClick={()=>record.mutate(pending)}>
          {money(pending.data.items.reduce((sum,i)=>sum+i.quantity*i.unitPrice,0))} · Дахин баталгаажуулах
        </button>
      </div>}
    {record.isPending && <p role="status">Борлуулалтыг бүртгэж байна…</p>}
    {record.error && <p role="alert" className="error">{errorText(record.error)}</p>}
    {undo.error && <p role="alert" className="error">{errorText(undo.error)}</p>}
    <Result query={sales}>{list=>{
      const rows = list.filter(s=>matches(q,s.soldByName,s.note,...s.items.map(i=>i.productName)));
      return !rows.length ? <p className="muted">Борлуулалт олдсонгүй.</p> : rows.map(s=>
        <article key={s.id} className="adm-block">
          <div className="adm-pair"><b>{s.channelName || channels[s.channel]} · {methods[s.paymentMethod]}</b>
            <span>{date(s.createdAt)} · {s.soldByName}</span></div>
          {s.items.map((i,index)=><div className="adm-item" key={index}>
            <Thumb src={i.productImageUrl}/><span>{i.productName}<small>{i.size} · {i.color} · {i.quantity} ш</small></span>
            <b>{money(i.quantity*i.unitPrice)}</b>
          </div>)}
          {s.note && <span>{s.note}</span>}
          <div className="adm-pair">{s.voidedAt ? <s>Цуцалсан · {money(s.total)}</s> : <>
            <strong>{money(s.total)}</strong>
            {isAdmin && <button className="secondary" disabled={undo.isPending} onClick={()=>{
              if (window.confirm(money(s.total)+" борлуулалтыг цуцалж, үлдэгдлийг сэргээх үү?")) undo.mutate(s.id);
            }}>Борлуулалт цуцлах</button>}
          </>}</div>
        </article>);
    }}</Result>
    {open && <Result query={products}>{list=><SaleForm submit={data=>record.mutate({data,key:crypto.randomUUID()})} close={()=>setOpen(false)}
      products={list.filter(p=>p.status==="active" && !p.isSupplierManaged && p.sizes.some(size=>p.stock[size]>0))}/>}</Result>}
  </>;
}

type Line = SaleInput["items"][number];
function line(p:AdminProduct):Line {
  return {productId:p.id,quantity:1,unitPrice:price(p),size:p.sizes.find(size=>p.stock[size]>0)!,color:p.colors[0]??null};
}
function SaleForm({submit,products,close}:{submit:(data:SaleInput)=>void;products:AdminProduct[];close:()=>void}) {
  const [invalid,setInvalid] = useState(false);
  const [channel,setChannel] = useState<SaleInput["channel"]>("store");
  const [items,setItems] = useState<Line[]>(()=>products.length?[line(products[0])]:[]);
  const total = items.reduce((sum,i)=>sum+i.unitPrice*i.quantity,0);
  return <Modal title="Борлуулалт бүртгэх" close={close}>
    <form className="customer-form adm-editor" onSubmit={e=>{
      e.preventDefault();
      const form = new FormData(e.currentTarget);
      const sale = ManualSaleMutationSchema.safeParse({items,channel,
        channelName:channel==="other"?form.get("channelName"):null,paymentMethod:form.get("method"),note:form.get("note")});
      if (!sale.success) return setInvalid(true);
      if (window.confirm(money(total)+" борлуулалтыг бүртгэж, үлдэгдлээс хасах уу?")) submit(sale.data);
    }}>
      <h2>Борлуулалт бүртгэх</h2>
      {!items.length ? <p>Үлдэгдэлтэй бараа алга.</p> : <>
        {items.map((item,index)=>{
          const product = products.find(p=>p.id===item.productId);
          const change = (patch:Partial<Line>) => setItems(items.map((i,j)=>j===index?{...i,...patch}:i));
          return <div key={index} className="adm-block">
            <div className="adm-line">
              <select aria-label="Бараа" required value={product?.id??""} onChange={e=>change(line(products.find(p=>p.id===e.target.value)!))}>
                <option value="" disabled>Бараа сонгох</option>
                {products.map(p=><option key={p.id} value={p.id}>{p.name}</option>)}
              </select>
              <button type="button" aria-label="Бараа хасах" disabled={items.length===1}
                onClick={()=>setItems(items.filter((_,j)=>j!==index))}><X size={18}/></button>
            </div>
            <div className="customer-fields">
              <label>Хэмжээ<select required value={item.size} onChange={e=>change({size:e.target.value})}>
                {product?.sizes.map(s=><option key={s} value={s} disabled={!product.stock[s]}>{s} ({product.stock[s]??0})</option>)}
              </select></label>
              <label>Өнгө<select disabled={!product?.colors.length} value={item.color??""} onChange={e=>change({color:e.target.value})}>
                {product?.colors.map(c=><option key={c}>{c}</option>)}
              </select></label>
              <label>Тоо ширхэг<input type="number" min={1} max={Math.min(99,product?.stock[item.size]??0)} required
                value={item.quantity||""} onChange={e=>change({quantity:Number(e.target.value)})}/></label>
              <label>Нэгж үнэ<input type="number" required min={0} value={Number.isNaN(item.unitPrice)?"":item.unitPrice}
                onChange={e=>change({unitPrice:e.target.valueAsNumber})}/></label>
            </div>
          </div>;
        })}
        <button type="button" className="secondary" disabled={!products.length || items.length>=30}
          onClick={()=>setItems([...items,line(products[0])])}><Plus size={16}/>Бараа нэмэх</button>
        <div className="customer-fields">
          <label>Суваг<select value={channel} onChange={e=>setChannel(e.target.value as SaleInput["channel"])}>
            {Object.entries(channels).map(([k,v])=><option key={k} value={k}>{v}</option>)}
          </select></label>
          <label>Төлбөр<select name="method">{Object.entries(methods).map(([k,v])=><option key={k} value={k}>{v}</option>)}</select></label>
        </div>
        {channel==="other" && <label>Сувгийн нэр<input name="channelName" maxLength={40} required/></label>}
        <label>Тэмдэглэл<input name="note" maxLength={300}/></label>
        {invalid && <p role="alert" className="error">Бараа, үнэ болон сувгийн нэрийг шалгана уу.</p>}
        <button className="primary" disabled={!Number.isSafeInteger(total)}>{Number.isSafeInteger(total)?money(total):"—"} · Бүртгэх</button>
      </>}
    </form>
  </Modal>;
}
