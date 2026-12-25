import { useEffect, useRef, useState } from "react";
import { Link, Navigate, NavLink, useLocation } from "react-router-dom";
import { LogOut, RefreshCw, Search, Store } from "lucide-react";
import { MutationCache, QueryCache, QueryClient, QueryClientProvider, useIsFetching, useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { PhoneLogin } from "../Account";
import type { StoreApi } from "../types";
import { RequestError } from "../requestError";
import type { AdminApi, Session } from "./api";
import { accessLost } from "./shared";
import { Orders } from "./Orders";
import { Campaigns } from "./Campaigns";
import { Catalog } from "./Catalog";
import { Sales } from "./Sales";
import { Dashboard } from "./Dashboard";
import "./admin.css";

export default function Admin({api:store}:{api:StoreApi}) {
  const [api] = useState(()=>store.staffClient?.() ?? store);
  const [uid,setUid] = useState<string|null>();
  useEffect(()=>api.watchUser(setUid),[api]);
  useEffect(()=>{
    const previous = document.title;
    document.title = "REFLEX · Удирдлага";
    return () => {
      document.title = previous;
      if (!api.demo) void api.signOut();
    };
  },[api]);
  useEffect(()=>{
    if (!uid) return;
    const timeout = 15*60_000;
    let last = Date.now();
    let timer = window.setTimeout(lock,timeout);
    function lock() {
      setUid(null);
      void api.signOut();
    }
    function check(event:Event) {
      if (Date.now()-last >= timeout) return lock();
      if (event.type === "visibilitychange" || event.type === "pageshow") return;
      last = Date.now();
      clearTimeout(timer);
      timer = window.setTimeout(lock,timeout);
    }
    const events = ["pointerdown","keydown","wheel","visibilitychange","pageshow"];
    events.forEach(event=>window.addEventListener(event,check,true));
    return ()=>{
      clearTimeout(timer);
      events.forEach(event=>window.removeEventListener(event,check,true));
    };
  },[uid,api]);
  if (uid === undefined) return null;
  return <Viewer key={uid} api={api} uid={uid}/>;
}

type ViewerProps = {api:StoreApi; uid:string|null};
function Viewer(props:ViewerProps) {
  const active = useRef(true);
  useEffect(()=>{
    active.current = true;
    return ()=>{ active.current = false; };
  },[]);
  const [client] = useState(()=>{
    const revoke = (error:unknown) => {
      if (active.current && accessLost(error)) void props.api.signOut();
    };
    return new QueryClient({
      queryCache:new QueryCache({onError:(error,query)=>{
        if (query.queryKey[0] !== "access" || query.state.data !== undefined) revoke(error);
      }}),
      mutationCache:new MutationCache({onError:revoke}),
      defaultOptions:{queries:{retry:(count,error)=>count<1 && !accessLost(error),staleTime:15000}},
    });
  });
  return <QueryClientProvider client={client}><Gate {...props}/></QueryClientProvider>;
}

function Gate({api,uid}:ViewerProps) {
  const exit = useMutation({mutationFn:api.signOut});
  const session = useQuery({
    queryKey:["access",uid],enabled:!!uid,
    queryFn:async () => {
      const admin = await api.admin(uid!);
      const session = await admin.session();
      if (session.profile.id !== uid || session.profile.role === "customer") throw new RequestError("forbidden");
      return {admin,session};
    },
    refetchInterval:5*60_000,
  });
  const signOut = <button onClick={()=>exit.mutate()} disabled={exit.isPending} aria-label="Гарах" title="Гарах"><LogOut/></button>;
  const brand = <Link className="brand" to="/admin">REFLEX <span>ADMIN</span></Link>;
  const denied = session.error instanceof RequestError && session.error.code==="forbidden";
  return <div className="adm container">
    {exit.isError && <p className="error" role="alert">Гарч чадсангүй.</p>}
    {session.data && !accessLost(session.error) ? <>
      {session.isError && <p role="alert" className="error">Эрхийг шинэчилж чадсангүй. Холболтоо шалгана уу.</p>}
      <Workspace {...session.data} brand={brand} signOut={signOut} demo={api.demo}/>
    </> :
      <>
        <header className="mast">{brand}<div className="tools">
          <Link to="/">Дэлгүүр <Store/></Link>{uid && signOut}
        </div></header>
        <main className="signin">
          {!uid ? <>
            <h1>Дэлгүүрийн удирдлага</h1>
            {api.demo && <div className="adm-hint">Демо · Админ <b>00000001</b> · Ажилтан <b>00000002</b></div>}
            <PhoneLogin api={api}/>
          </> : session.isPending ? <p role="status">Эрхийг шалгаж байна…</p> : <>
            <h1 role="alert">{denied ? "Энэ дугаарт удирдах эрх олгоогүй байна." : "Эрхийг шалгаж чадсангүй."}</h1>
            <button className="primary" onClick={()=>exit.mutate()}>Дугаар солих</button>
            <button className="secondary" onClick={()=>session.refetch()}>Дахин шалгах</button>
          </>}
        </main>
      </>}
  </div>;
}

function Workspace({admin,session,brand,signOut,demo}:{
  admin:AdminApi; session:Session; brand:React.ReactNode; signOut:React.ReactNode; demo:boolean;
}) {
  const client = useQueryClient();
  const fetching = useIsFetching();
  const {pathname} = useLocation();
  const path = pathname.replace(/\/$/,"");
  const [search,setSearch] = useState({path,q:""});
  const q = search.path === path ? search.q : "";
  const isAdmin = session.profile.role === "admin";
  const tabs = [
    {url:"/admin",name:"Захиалгууд",hint:"Захиалга, утас, бараа хайх",page:<Orders api={admin} q={q}/>},
    ...(isAdmin || session.canRecordSales ? [{url:"/admin/sales",name:"Борлуулалт",hint:"Бараа, борлуулагч хайх",page:<Sales api={admin} q={q} isAdmin={isAdmin}
      storageKey={JSON.stringify(["reflex.pendingSale",demo?"demo":import.meta.env.VITE_FIREBASE_PROJECT_ID,session.profile.id])}/>}]:[]),
    {url:"/admin/products",name:"Бараа",hint:"Бараа, ангилал хайх",page:<Catalog api={admin} q={q}/>},
    {url:"/admin/categories",name:"Ангилал",hint:"Ангилал хайх",page:<Catalog api={admin} q={q} categoriesOnly/>},
    {url:"/admin/campaigns",name:"Баннер",hint:"Баннер хайх",page:<Campaigns api={admin} q={q}/>},
    ...(isAdmin ? [{url:"/admin/dashboard",name:"Тайлан",hint:"",page:<Dashboard api={admin}/>}]:[]),
  ];
  const current = tabs.find(t=>t.url===path);
  if (!current) return <Navigate to="/admin" replace/>;
  return <>
    <header>
      <div className="mast">
        {brand}
        {current.hint && <form role="search" onSubmit={e=>e.preventDefault()}>
          <label htmlFor="admin-search" aria-label="Хайх"><Search/></label>
          <input id="admin-search" type="search" aria-label={current.hint} placeholder={current.hint} value={q}
            onChange={e=>setSearch({path,q:e.target.value})}/>
        </form>}
        <div className="tools">
          <small>{demo && "Демо · "}{isAdmin ? "Админ" : "Ажилтан"}</small>
          <button aria-label="Шинэчлэх" title="Шинэчлэх" disabled={!!fetching}
            onClick={()=>client.invalidateQueries()}><RefreshCw/></button>
          <Link aria-label="Дэлгүүр" title="Дэлгүүр" to="/"><Store/></Link>{signOut}
        </div>
      </div>
      <nav className="tabs" aria-label="Удирдлага">{tabs.map(t=>
        <NavLink end key={t.url} to={t.url}>{t.name}</NavLink>)}</nav>
    </header>
    <main key={path}>{current.page}</main>
  </>;
}
