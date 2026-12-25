import { useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { ChevronRight, Plus } from "lucide-react";
import type { Category } from "@reflex/contracts";
import { money, price } from "../pricing";
import { Modal } from "../Modal";
import { errorText, type AdminApi, type AdminProduct } from "./api";
import { Filters, matches, More, Result, Thumb, useWrite } from "./shared";
import { ProductEditor } from "./ProductEditor";

type Props = {api:AdminApi; q:string; categoriesOnly?:boolean};
export function Catalog({api,q,categoriesOnly}:Props) {
  const categories = useQuery({queryKey:["admin","categories"],queryFn:api.categories});
  const products = useQuery({queryKey:["admin","products"],queryFn:api.products,enabled:!categoriesOnly});
  return <Result query={categories}>{list=>categoriesOnly ?
    <Categories api={api} list={list.filter(c=>matches(q,c.name,c.id))}/> :
    <Result query={products}>{items=><Products api={api} q={q} list={items} categories={list}/>}</Result>
  }</Result>;
}

const labels = {active:"Идэвхтэй",draft:"Ноорог",archived:"Архив"};
function Products({api,list,categories,q}:Props & {list:AdminProduct[];categories:Category[]}) {
  const [editing,edit] = useState<AdminProduct|"new">();
  const [filter,setFilter] = useState("all");
  const [shown,show] = useState(40);
  const category = new Map(categories.map(c=>[c.id,c.name]));
  const found = list.filter(p=>matches(q,p.name,p.id,category.get(p.categoryId??"")));
  const rows = filter==="all" ? found : found.filter(p=>p.status===filter);
  return <>
    <div className="section-title"><h1>Бараа</h1><span className="muted">{rows.length}</span>
      <button className="primary" onClick={()=>edit("new")}><Plus size={18}/>Бараа нэмэх</button></div>
    <Filters value={filter} select={setFilter} choices={[["all","Бүгд",found.length],...Object.entries(labels)
      .map(([key,label]):[string,string,number]=>[key,label,found.filter(p=>p.status===key).length])]}/>
    {!rows.length && <p className="muted">Бараа олдсонгүй.</p>}
    <div className="grid adm-grid">{rows.slice(0,shown).map(p=>{
      const photo = p.images.find(i=>!i.isVideo);
      const total = Object.values(p.stock).reduce((a,b)=>a+b,0);
      return <button className="tile" key={p.id} onClick={()=>edit(p)}>
        <div className="photo">{photo && <img alt="" src={photo.thumbnailUrl || photo.url} loading="lazy"/>}
          <b className={!total?"discount":""}>{!total?"Дууссан":labels[p.status]}</b></div>
        <div className="tile-info">{p.name}<strong>{money(price(p))}</strong>
          <small>{p.preorder?"Урьдчилсан · ":""}Үлдэгдэл {total} ш</small></div>
      </button>;
    })}</div>
    <More total={rows.length} shown={shown} show={show}/>
    {editing && <ProductEditor api={api} categories={categories} item={editing==="new"?undefined:editing}
      close={()=>edit(undefined)}/>}
  </>;
}

function Categories({api,list}:{api:AdminApi;list:Category[]}) {
  const [editing,edit] = useState<Category|"new">();
  const item = editing==="new"?undefined:editing;
  const save = useWrite((data:FormValues,key)=>api.saveCategory(item?.id,{...data,icon:item?.icon,expectedUpdatedAt:item?.updatedAt},key),()=>edit(undefined));
  type FormValues = {name:string;imageUrl:string|null;sortOrder:number};
  const title = item ? "Ангилал засах" : "Ангилал нэмэх";
  return <>
    <div className="section-title"><h1>Ангилал</h1><button className="primary" onClick={()=>{save.reset();edit("new");}}>
      <Plus size={18}/>Ангилал нэмэх</button></div>
    {!list.length && <p className="muted">Ангилал олдсонгүй.</p>}
    {list.map(c=><button className="adm-category adm-item" key={c.id} onClick={()=>{save.reset();edit(c);}}>
      <Thumb src={c.imageUrl}/><span><b>{c.name}</b><small>Эрэмбэ · {c.sortOrder}</small></span><ChevronRight size={18}/>
    </button>)}
    {editing && <Modal title={title} close={()=>{if(!save.isPending) edit(undefined);}}>
      <form className="customer-form" onSubmit={e=>{
        e.preventDefault();
        const form = new FormData(e.currentTarget);
        save.mutate({name:String(form.get("name")).trim(),sortOrder:Number(form.get("sort")),
          imageUrl:String(form.get("image")).trim() || null});
      }}>
        <h2>{title}</h2>
        <label>Нэр<input name="name" required pattern=".*\S.*" defaultValue={item?.name}/></label>
        <label>Зургийн холбоос<input type="url" pattern="https?://.+" name="image" defaultValue={item?.imageUrl??""}/></label>
        <label>Эрэмбэ<input name="sort" type="number" required defaultValue={item?.sortOrder??0}/></label>
        {save.error && <span className="error" role="alert">{errorText(save.error)}</span>}
        <button disabled={save.isPending} className="primary">Хадгалах</button>
      </form>
    </Modal>}
  </>;
}
