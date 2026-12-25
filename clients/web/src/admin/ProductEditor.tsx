import { useState, type FormEvent } from "react";
import { useMutation } from "@tanstack/react-query";
import { Plus, X } from "lucide-react";
import type { Category } from "@reflex/contracts";
import { Modal } from "../Modal";
import { errorText, productInput, type AdminApi, type AdminProduct, type ProductInput } from "./api";
import { Thumb, useWrite } from "./shared";

type Props = {api:AdminApi; item?:AdminProduct; categories:Category[]; close:()=>void};
export function ProductEditor({api,item,categories,close}:Props) {
  const save = useWrite((data:ProductInput,key)=>api.saveProduct(item?.id,data,key),close);
  const [variants,setVariants] = useState(()=>(item?.sizes ?? [""]).map(size=>({size,count:String(item?.stock[size]??0)})));
  const [images,setImages] = useState(item?.images ?? []);
  const [error,setError] = useState("");
  const upload = useMutation({
    mutationFn:(file:File)=>api.upload!(file),
    onSuccess:media=>setImages(list=>[...list,{url:media.publicUrl,thumbnailUrl:media.thumbnailUrl,isVideo:false,sortOrder:list.length}]),
  });
  const busy = save.isPending || upload.isPending;
  const title = item ? "Бараа засах" : "Бараа нэмэх";
  const locked = item?.isSupplierManaged;
  function submit(event:FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (busy) return;
    setError("");
    const form = new FormData(event.currentTarget);
    const value = (name:string)=>String(form.get(name)??"").trim();
    const sizes = variants.map(v=>v.size.trim());
    if (!locked && (sizes.some(s=>!s) || new Set(sizes).size!==sizes.length)) {
      return setError("Хэмжээг давхардуулахгүй оруулна уу.");
    }
    const price = locked ? item.price : Number(value("price"));
    const salePrice = locked ? item.salePrice : value("sale") ? Number(value("sale")) : null;
    if (salePrice!=null && salePrice >= price) return setError("Хямдралтай үнэ үндсэн үнээс бага байна.");
    const stock = Object.fromEntries(variants.map(v=>[v.size.trim(),Number(v.count)]));
    // Preserve legacy stock entries the original product did not expose as sizes.
    for (const [size,count] of Object.entries(item?.stock??{})) {
      if (!item?.sizes.includes(size) && !Object.hasOwn(stock,size)) stock[size]=count;
    }
    const parsed = productInput.safeParse({
      ...item,name:value("name"),description:value("description"),status:value("status"),categoryId:value("category")||null,
      price,salePrice,saleEndsAt:salePrice!=null && salePrice===item?.salePrice ? item.saleEndsAt??null : null,
      colors:locked ? item.colors : value("colors").split(",").map(c=>c.trim()).filter(Boolean),
      images:images.map((img,sortOrder)=>({...img,sortOrder})),sizes:locked ? item.sizes : sizes,
      stock:locked ? item.stock : stock,expectedStock:item?.stock,expectedUpdatedAt:item?.updatedAt,
      featured:form.has("featured"),isNewArrival:form.has("new"),
    });
    if (!parsed.success) return setError("Нэр, үнэ, хэмжээ болон зургийн холбоосыг шалгана уу.");
    save.mutate(parsed.data);
  }
  return <Modal title={title} close={()=>{if(!busy) close();}}>
    <form className="customer-form adm-editor" onSubmit={submit}>
      <h2>{title}</h2>
      {locked && <p className="adm-hint">Үнэ, өнгө, хэмжээ, үлдэгдэл нийлүүлэгчээс шинэчлэгдэнэ.</p>}
      <label>Нэр<input name="name" defaultValue={item?.name} required/></label>
      <label>Тайлбар<textarea name="description" defaultValue={item?.description} rows={3}/></label>
      <div className="customer-fields">
        <label>Ангилал<select name="category" defaultValue={item?.categoryId??""}>
          <option value="">Ангилалгүй</option>
          {item?.categoryId && !categories.some(c=>c.id===item.categoryId) && <option>{item.categoryId}</option>}
          {categories.map(c=><option value={c.id} key={c.id}>{c.name}</option>)}
        </select></label>
        <label>Төлөв<select name="status" defaultValue={item?.status??"draft"}>
          <option value="draft">Ноорог</option><option value="active">Идэвхтэй</option><option value="archived">Архив</option>
        </select></label>
        <label>Үнэ (₮)<input name="price" type="number" min={1} required disabled={locked} defaultValue={item?.price}/></label>
        <label>Хямдралтай үнэ<input name="sale" type="number" min={1} disabled={locked} defaultValue={item?.salePrice??""}/></label>
      </div>
      {item?.saleEndsAt && <small>Одоогийн хямдралын хугацаа {new Date(item.saleEndsAt).toLocaleString("mn-MN")}. Хямдралтай үнийг өөрчилбөл хугацааг цуцална.</small>}
      <label>Өнгө (таслалаар тусгаарлана)<input name="colors" disabled={locked} defaultValue={item?.colors.join(", ")}/></label>
      <b>Хэмжээ ба үлдэгдэл</b>
      {variants.map(({size,count},i)=><div className="adm-line" key={i}>
        <input aria-label={"Хэмжээ "+(i+1)} required disabled={locked} value={size} placeholder="M"
          onChange={e=>setVariants(variants.map((v,j)=>i===j?{...v,size:e.target.value}:v))}/>
        <input aria-label={"Үлдэгдэл "+(i+1)} type="number" min={0} required disabled={locked} value={count}
          onChange={e=>setVariants(variants.map((v,j)=>i===j?{...v,count:e.target.value}:v))}/>
        <button type="button" disabled={locked || variants.length===1} aria-label="Хэмжээ хасах"
          onClick={()=>setVariants(variants.filter((_,j)=>i!==j))}><X size={18}/></button>
      </div>)}
      {!locked && <button className="secondary" type="button" onClick={()=>setVariants([...variants,{size:"",count:"0"}])}>
        <Plus size={16}/>Хэмжээ нэмэх</button>}
      <b>Зураг</b>
      {images.map((image,i)=><div className="adm-line" key={i}>
        <Thumb src={image.thumbnailUrl || (!image.isVideo ? image.url : null)}/>
        <input aria-label={"Зургийн холбоос "+(i+1)} required type="url" pattern="https?://.+" placeholder="https://"
          value={image.url} onChange={e=>setImages(images.map((img,j)=>i===j?{...img,url:e.target.value,thumbnailUrl:null}:img))}/>
        <button type="button" aria-label="Зураг хасах" onClick={()=>setImages(images.filter((_,j)=>j!==i))}><X size={18}/></button>
      </div>)}
      {api.upload && <label>{upload.isPending?"Зураг хуулж байна…":"Зураг хуулах"}
        <input type="file" accept="image/jpeg,image/png,image/webp" disabled={busy} onChange={e=>{
          const file = e.target.files?.[0];
          if (file) upload.mutate(file);
          e.target.value="";
        }}/>
      </label>}
      {upload.error && <span role="alert" className="error">Зураг хуулж чадсангүй.</span>}
      <button type="button" className="secondary" onClick={()=>setImages([...images,{url:"",sortOrder:images.length,isVideo:false}])}>
        <Plus size={16}/>Зургийн холбоос нэмэх</button>
      <div className="customer-actions">
        <label><input type="checkbox" name="featured" defaultChecked={item?.featured}/>Онцлох</label>
        <label><input type="checkbox" name="new" defaultChecked={item?.isNewArrival}/>Шинэ ирсэн</label>
      </div>
      {(error || save.error) && <span role="alert" className="error">{error || errorText(save.error)}</span>}
      <button className="primary" disabled={busy}>Хадгалах</button>
    </form>
  </Modal>;
}
