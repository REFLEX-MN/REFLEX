import { useState } from "react";
import { useMutation, useQuery } from "@tanstack/react-query";
import { ChevronRight, Plus } from "lucide-react";
import type { Campaign } from "@reflex/contracts";
import { Modal } from "../Modal";
import { type AdminApi, type CampaignInput, errorText } from "./api";
import { matches, Result, Thumb, useWrite } from "./shared";

export function Campaigns({api,q}:{api:AdminApi;q:string}) {
  const [editing,edit] = useState<Campaign|"new">();
  const campaigns = useQuery({queryKey:["admin","campaigns"],queryFn:api.campaigns});
  return <>
    <div className="section-title"><h1>Нүүр хуудасны баннер</h1>
      <button className="primary" onClick={()=>edit("new")}><Plus size={18}/>Нэмэх</button></div>
    <Result query={campaigns}>{list=>{
      const active = list.find(c=>c.isActive && c.linkId && ["category","product"].includes(c.linkType));
      const rows = list.filter(c=>matches(q,c.title,c.subtitle));
      return <>
        {!q && active && <div className="campaign"><img src={active.imageUrl} alt={active.title}/></div>}
        {!rows.length && <p className="muted">Баннер олдсонгүй.</p>}
        {rows.map(c=><button key={c.id} className="adm-item" onClick={()=>edit(c)}>
          <Thumb src={c.imageUrl}/><span><b>{c.title}</b><small>Эрэмбэ {c.sortOrder} · {c===active?"Вэбийн нүүрэнд":c.isActive?"Идэвхтэй":"Идэвхгүй"}</small></span>
          <ChevronRight size={18}/>
        </button>)}
      </>;
    }}</Result>
    {editing && <CampaignEditor api={api} item={editing==="new"?undefined:editing} close={()=>edit(undefined)}/>}
  </>;
}

function CampaignEditor({api,item,close}:{api:AdminApi;item?:Campaign;close:()=>void}) {
  const [kind,setKind] = useState<Campaign["linkType"]>(item?.linkType??"product");
  const [image,setImage] = useState(item?.imageUrl??"");
  const products = useQuery({queryKey:["admin","products"],queryFn:api.products,select:list=>list.filter(p=>p.status==="active"),enabled:kind==="product"});
  const categories = useQuery({queryKey:["admin","categories"],queryFn:api.categories,enabled:kind==="category"});
  const save = useWrite((data:CampaignInput,key)=>api.saveCampaign(item?.id,data,key),close);
  const upload = useMutation({mutationFn:(file:File)=>api.upload!(file,"campaigns"),onSuccess:media=>setImage(media.publicUrl)});
  const pending = save.isPending || upload.isPending;
  const title = item?"Баннер засах":"Баннер нэмэх";
  const selection = kind==="product" || kind==="category";
  const current = kind===item?.linkType ? item.linkId : null;
  const target = kind==="product" ? products : categories;
  const [active,setActive] = useState(item?.isActive??false);
  const missing = current && target.data && !target.data.some(c=>c.id===current);
  return <Modal title={title} close={()=>{if (!pending) close();}}>
    <form className="customer-form adm-editor" onSubmit={e=>{
      e.preventDefault();
      const form = new FormData(e.currentTarget);
      if (selection && (!target.isSuccess || (active && !target.data.some(c=>c.id===form.get("target"))))) return;
      if (!pending) save.mutate({
        expectedUpdatedAt:item?.updatedAt,title:String(form.get("title")).trim(),imageUrl:image,sortOrder:Number(form.get("sort")),
        linkType:kind,linkId:selection?String(form.get("target")):item?.linkId,
        isActive:active,externalUrl:selection?null:item?.externalUrl,
        subtitle:item?.subtitle,videoUrl:item?.videoUrl,ctaText:item?.ctaText,
      });
    }}>
      <h2>{title}</h2>
      <label>Гарчиг<input required name="title" pattern=".*\S.*" defaultValue={item?.title}/></label>
      <label>Зургийн холбоос<input required type="url" pattern="https?://.+" value={image} onChange={e=>setImage(e.target.value)}/></label>
      {api.upload && <label>Зураг хуулах<input type="file" accept="image/jpeg,image/png,image/webp" disabled={pending}
        onChange={e=>{if(e.target.files?.[0]) upload.mutate(e.target.files[0]);e.target.value="";}}/></label>}
      {upload.error && <span role="alert" className="error">Зураг хуулж чадсангүй.</span>}
      <label>Холбоос<select value={kind} onChange={e=>setKind(e.target.value as Campaign["linkType"])}>
        <option value="product">Бараа</option><option value="category">Ангилал</option>
        {item && !["product","category"].includes(item.linkType) && <option value={item.linkType}>Одоогийн холбоос</option>}
      </select></label>
      {selection && <Result<{id:string;name:string}[]> query={target}>{list=><label>Очих хуудас<select key={kind} required name="target" defaultValue={missing && active ? "" : current??""}>
        <option value="" disabled>Сонгох</option>
        {missing && <option value={current!} disabled={active}>Идэвхгүй эсвэл олдсонгүй</option>}
        {list.map(c=><option key={c.id} value={c.id}>{c.name}</option>)}
      </select></label>}</Result>}
      {missing && <span className="muted">Өмнөх холбоос идэвхгүй байна. Шинэ холбоос сонгох эсвэл баннерыг идэвхгүй болгоно уу.</span>}
      <label>Эрэмбэ<input required type="number" name="sort" defaultValue={item?.sortOrder??0}/></label>
      <div className="customer-actions"><label><input type="checkbox" name="active" checked={active} onChange={e=>setActive(e.target.checked)}/>Идэвхтэй</label></div>
      {save.error && <span role="alert" className="error">{errorText(save.error)}</span>}
      <button className="primary" disabled={pending || (selection && !target.isSuccess)}>Хадгалах</button>
    </form>
  </Modal>;
}
