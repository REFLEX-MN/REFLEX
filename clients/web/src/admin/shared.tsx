import { useRef, type ReactNode } from "react";
import { useMutation, useQueryClient, type UseQueryResult } from "@tanstack/react-query";
import { Image } from "lucide-react";
import { RequestError } from "../requestError";
import { errorText } from "./api";

export function accessLost(error:unknown) {
  if (error instanceof RequestError) return ["forbidden","unauthorized"].includes(error.code);
  return error instanceof Error && "code" in error && ["auth/user-disabled","auth/user-token-expired",
    "auth/invalid-user-token"].includes(String(error.code));
}

export function Result<T>({query,children}:{query:UseQueryResult<T>; children:(data:T)=>ReactNode}) {
  const warning = query.isError && <div role="alert" className="customer-actions">
    <p className="error">{errorText(query.error)}</p>
    <button type="button" className="secondary" onClick={()=>query.refetch()}>Дахин оролдох</button>
  </div>;
  if (query.isPending) return <p role="status" className="muted">Ачаалж байна…</p>;
  if (query.data === undefined || accessLost(query.error)) return warning;
  // Keep the editor mounted across a failed focus refresh.
  return <>{warning}{children(query.data)}</>;
}

// Keep a retry after a lost response tied to the same admin operation.
export function useWrite<Input, Output>(write:(input:Input,key:string)=>Promise<Output>, saved?:(value:Output)=>void) {
  const client = useQueryClient();
  const last = useRef<{body:string; key:string} | null>(null);
  return useMutation({
    mutationFn:(input:Input) => {
      const body = JSON.stringify(input);
      if (last.current?.body !== body) last.current = {body,key:crypto.randomUUID()};
      return write(input,last.current.key);
    },
    onError:() => client.invalidateQueries({queryKey:["admin"]}),
    onSuccess:async value => {
      last.current = null;
      await client.invalidateQueries({queryKey:["admin"]});
      saved?.(value);
    },
  });
}

export function Thumb({src}:{src?:string|null}) {
  return src ? <img className="adm-thumb" loading="lazy" src={src} alt=""/> :
    <span className="adm-thumb"><Image size={20}/></span>;
}

export const date = (iso:string) => new Date(iso).toLocaleString("sv-SE",{
  timeZone:"Asia/Ulaanbaatar",month:"2-digit",day:"2-digit",hour:"2-digit",minute:"2-digit",
});

export function Filters({choices,value,select}:{choices:[string,string,number][];value:string;select:(key:string)=>void}) {
  return <div className="adm-filters">{choices.map(([key,label,n]) =>
    <button key={key} aria-pressed={key===value} onClick={()=>select(key)}>{label} <span>{n}</span></button>)}</div>;
}

export function More({total,shown,show}:{total:number;shown:number;show:(n:number)=>void}) {
  return total > shown && <button className="secondary adm-more" onClick={()=>show(shown+40)}>Цааш үзэх ({total-shown})</button>;
}

export const matches = (q:string,...fields:(string|null|undefined)[]) =>
  fields.some(f => f?.toLowerCase().includes(q.trim().toLowerCase()));
