import { useEffect, useRef, useState, type FormEvent } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearchParams } from "react-router-dom";
import type { Address, UserProfile } from "@reflex/contracts";
import { ArrowUpRight, ChevronRight, LogOut } from "lucide-react";
import { AddressForm } from "./AddressForm";
import { useStore } from "./store";
import "./account.css";

export function LoginForm() {
  return <PhoneLogin api={useStore().api}/>;
}

export function PhoneLogin({api}: {api:import("./types").StoreApi}) {
  const captcha = useRef<HTMLDivElement>(null);
  const [phone, setPhone] = useState("");
  const [code, setCode] = useState("");
  const [confirmation, setConfirmation] = useState<{confirm:(code:string) => Promise<void>}>();
  const attempt = useRef<AbortController | null>(null);
  useEffect(() => () => attempt.current?.abort(), []);
  const send = useMutation({
    mutationFn: (signal:AbortSignal) => api.sendCode(phone, captcha.current!, signal),
    onSuccess: (confirm,signal) => {
      if (signal.aborted) return;
      setConfirmation({confirm});
      setCode("");
    },
  });
  const verify = useMutation({
    mutationFn: () => confirmation!.confirm(code),
  });
  function requestCode() {
    attempt.current = new AbortController();
    send.mutate(attempt.current.signal);
  }
  function cancelSend() {
    attempt.current?.abort();
    send.reset();
  }
  const pending = send.isPending || verify.isPending;
  return <form className="customer-form" onSubmit={event => {
    event.preventDefault();
    if (verify.isPending) return;
    if (confirmation) {
      cancelSend();
      verify.mutate();
    } else if (!send.isPending) requestCode();
  }}>
    <h2>Нэвтрэх</h2>
    {api.demo ? <p className="muted">Туршилтын горим. 8 оронтой жишээ дугаар ашиглана уу. Мессеж илгээхгүй.</p>
      : <p className="muted">Таны утсанд баталгаажуулах код илгээнэ.</p>}
    {confirmation ? <>
      <div className="customer-actions">
        +976 {phone}
        <button type="button" disabled={verify.isPending} onClick={() => {
          setConfirmation(undefined);
          cancelSend();
          verify.reset();
          setCode("");
        }}>Дугаар солих</button>
      </div>
      <label>Баталгаажуулах код
        <input key="code" required autoFocus autoComplete="one-time-code" inputMode="numeric" pattern="[0-9]{6}"
          maxLength={6} value={code} onChange={event => setCode(event.target.value)} />
      </label>
      {api.demo && <b>Туршилтын код 123456</b>}
      {verify.isError && <span className="error" role="alert">Код буруу эсвэл хугацаа дууссан байна.</span>}
      <button className="primary" disabled={verify.isPending}>Нэвтрэх</button>
      <button type="button" disabled={pending} onClick={() => {
        verify.reset();
        requestCode();
      }}>Код дахин авах</button>
    </> : <>
      <label>Утасны дугаар
        <div className="customer-phone"><span aria-hidden="true">+976</span>
          <input key="phone" required autoFocus autoComplete="tel-national" type="tel" pattern="[0-9]{8}"
            maxLength={8} value={phone} disabled={pending} onChange={event => setPhone(event.target.value)} />
        </div>
      </label>
      <button className="primary" disabled={pending}>Код авах</button>
    </>}
    {send.isPending && <button type="button" onClick={cancelSend}>Код авахыг цуцлах</button>}
    {send.isError && <span className="error" role="alert">Код авахад алдаа гарлаа. Дахин оролдоно уу.</span>}
    <div ref={captcha} />
  </form>;
}

function Profile({ user }: { user: UserProfile }) {
  const { api, refresh, notify } = useStore();
  const client = useQueryClient();
  const save = useMutation({
    mutationFn: (data: FormData) => api.updateProfile({
      fullName: String(data.get("name")).trim() || null,
      email: String(data.get("email")).trim() || null,
    }),
    onSuccess: async updated => {
      await client.cancelQueries({queryKey:["profile", user.id]});
      client.setQueryData(["profile",user.id],updated);
      await refresh();
      notify("Профайл хадгалагдлаа");
    },
  });
  return <form className="customer-form" onSubmit={event => {
    event.preventDefault();
    save.mutate(new FormData(event.currentTarget));
  }}>
    <h2>Хувийн мэдээлэл</h2>
    <p>{user.phone}</p>
    <label>Нэр<input name="name" autoComplete="name" defaultValue={user.fullName ?? ""} /></label>
    <label>Имэйл<input name="email" autoComplete="email" type="email" defaultValue={user.email ?? ""} /></label>
    {save.isError && <p role="alert" className="error">Хадгалж чадсангүй. Дахин оролдоно уу.</p>}
    <button className="primary" disabled={save.isPending}>Хадгалах</button>
  </form>;
}

function Addresses({ user }: { user: UserProfile }) {
  const { saveAddresses, notify } = useStore();
  const [editing, setEditing] = useState<Address | "new" | null>(null);
  const { addresses } = user;
  const save = useMutation({
    mutationFn: saveAddresses,
    onSuccess: () => {
      setEditing(null);
      notify("Хаяг шинэчлэгдлээ");
    },
  });

  function remove(address: Address) {
    if (!window.confirm("Энэ хаягийг устгах уу?")) return;
    const next = addresses.filter(item => item.id !== address.id);
    if (address.isDefault && next.length) next[0] = { ...next[0], isDefault: true };
    save.mutate(next);
  }

  return <section>
    <h2>Хаяг</h2>
    <fieldset disabled={save.isPending}>
      {editing ? <AddressForm initial={editing === "new" ? undefined : editing}
        onCancel={() => { setEditing(null); save.reset(); }}
        onSave={(_,next) => save.mutate(next)} />
        : <>
          {!addresses.length && <p className="muted">Хадгалсан хаяг алга.</p>}
          {addresses.map(address => <div className="customer-row" key={address.id}>
            <strong>{[address.district, address.khoroo, address.building, address.apartment].join(", ")}</strong>
            <p className="muted">{[address.phone, address.notes, address.isDefault && "Үндсэн хаяг"].filter(Boolean).join(" · ")}</p>
            <div className="customer-actions">
              <button onClick={() => setEditing(address)}>Засах</button>
              {!address.isDefault && <button onClick={() => save.mutate(addresses.map(item => ({
                ...item, isDefault: item.id === address.id,
              })))}>Үндсэн болгох</button>}
              <button onClick={() => remove(address)}>Устгах</button>
            </div>
          </div>)}
          {addresses.length < 10 && <button className="secondary" onClick={() => setEditing("new")}>Хаяг нэмэх</button>}
        </>}
    </fieldset>
    {save.isError && <p className="error" role="alert">{save.error.message}</p>}
  </section>;
}

const options = [
  ["orderUpdates", "Захиалгын явц"],
  ["promotions", "Урамшуулал"],
  ["newArrivals", "Шинэ бараа"],
] as const;

function Notifications({ user }: { user: UserProfile }) {
  const { api } = useStore();
  const client = useQueryClient();
  const preferenceKey = ["preferences", user.id];
  const preferences = useQuery({ queryKey: preferenceKey, queryFn: () => api.preferences() });
  const inbox = useQuery({ queryKey: ["notifications", user.id], queryFn: () => api.notifications() });
  const save = useMutation({
    mutationFn: api.updatePreferences,
    onSuccess: updated => client.setQueryData(preferenceKey, updated),
  });
  const read = useMutation({
    mutationFn: api.read,
    onSuccess: () => client.invalidateQueries({ queryKey: ["notifications", user.id] }),
  });
  const prefs = preferences.data;
  return <section>
    <h2>Мэдэгдэл</h2>
    {prefs && <div className="customer-row">
      {options.map(([name, title]) => <label key={name} className="customer-option">
        {title}
        <input type="checkbox" checked={prefs[name]} disabled={save.isPending} onChange={event => {
          const { orderUpdates, promotions, newArrivals } = prefs;
          save.mutate({ orderUpdates, promotions, newArrivals, [name]: event.target.checked });
        }} />
      </label>)}
    </div>}
    {(save.isError || read.isError || inbox.isError || preferences.isError) &&
      <p role="alert" className="error">Мэдэгдэл шинэчилж чадсангүй.</p>}
    {inbox.isPending && <p>Уншиж байна…</p>}
    {inbox.data?.length === 0 && <p className="muted">Мэдэгдэл алга.</p>}
    {inbox.data?.map(item => <div className="customer-row" key={item.id}>
      <strong>{item.title}</strong>
      {item.payload.orderId && <p><Link to={"/orders/" + encodeURIComponent(item.payload.orderId)}>Захиалга харах →</Link></p>}
      <p>{item.body}</p>
      <div className="customer-actions">
        <span className="muted">{new Date(item.createdAt).toLocaleDateString("mn-MN")}</span>
        {!item.isRead && <button disabled={read.isPending} onClick={() => read.mutate(item.id)}>Уншсан болгох</button>}
      </div>
    </div>)}
  </section>;
}

function Help() {
  const { api } = useStore();
  const [message, setMessage] = useState("");
  const feedback = useMutation({
    mutationFn: () => api.feedback({ type: "general", message: message.trim() }),
    onSuccess: () => setMessage(""),
  });
  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (message.trim()) feedback.mutate();
  }

  return <section>
    <h2>Тусламж</h2>
    <details className="customer-row">
      <summary>Захиалгаа яаж шалгах вэ?</summary>
      <p><Link to="/orders">Захиалгууд</Link> хэсэгт захиалгаа сонгоод төлбөр, хүргэлтийн явцыг харна уу.</p>
    </details>
    <details className="customer-row">
      <summary>Купон хэрхэн ашиглах вэ?</summary>
      <p><Link to="/coupons">Купон</Link> хэсгээс купон авч, захиалгын дүн нь доод хязгаарт хүрсэн эсэхийг шалгана уу.</p>
    </details>
    <form className="customer-form" onSubmit={submit}>
      <label>Санал хүсэлт
        <textarea rows={5} maxLength={1000} required value={message} disabled={feedback.isPending}
          onChange={event => { feedback.reset(); setMessage(event.target.value); }} />
      </label>
      {feedback.isSuccess && <p role="status">Санал хүсэлтийг хүлээн авлаа.</p>}
      {feedback.isError && <p className="error" role="alert">Илгээж чадсангүй. Дахин оролдоно уу.</p>}
      <button className="primary" disabled={!message.trim() || feedback.isPending}>Илгээх</button>
    </form>
  </section>;
}

function MobileProfile({exit, pending, failed}: {exit:()=>void; pending:boolean; failed:boolean}) {
  const {user, login, api, products} = useStore();
  const [params] = useSearchParams();
  const tab = params.get("tab");
  const alerts = useQuery({queryKey:["alerts",user?.id],queryFn:api.alerts,enabled:!!user});
  const phone = user?.phone?.replace(/^\+976/,"").replace(/^(\d{4})(\d{4})$/,"$1 $2");
  if (tab === "settings") return <section className="phone-profile">
    <h1>Тохиргоо</h1>
    <Link to="?tab=personal">Хувийн мэдээлэл <ChevronRight/></Link>
    <Link to="?tab=notifications">Мэдэгдэл <ChevronRight/></Link>
    <Link to="?tab=help">Тусламж, санал хүсэлт <ChevronRight/></Link>
  </section>;
  if (tab) return <div className="customer">{!user ? <LoginForm/> :
    tab === "addresses" ? <Addresses user={user}/> :
    tab === "notifications" ? <Notifications user={user}/> :
    tab === "help" ? <Help/> : <Profile user={user}/>}</div>;
  return <section className="phone-profile">
    <h1>{user?.fullName || phone || "Профайл"}</h1>
    {!user && <button className="primary" onClick={login}>Нэвтрэх</button>}
    {user && user.role !== "customer" && <Link to="/admin">Удирдлага <ChevronRight/></Link>}
    <Link to="/orders">Захиалгууд <ChevronRight/></Link>
    <Link to="/favorites">Хадгалсан <ChevronRight/></Link>
    <Link to="/coupons">Купон <ChevronRight/></Link>
    {alerts.data?.map(alert => {
      const product = products.find(p => p.id === alert.productId);
      if (!product || !["active","triggered"].includes(alert.status)) return null;
      return <Link key={alert.productId + ":" + alert.size} state={{fromGrid:true}} to={"/product/" + encodeURIComponent(product.id)}>
        <span>{product.name} · {alert.size}<small>{alert.status === "active" ? "Мэдэгдэл хүлээж буй" : "Дахин ирлээ"}</small></span><ChevronRight/>
      </Link>;
    })}
    <Link to="?tab=addresses">Хаяг <ChevronRight/></Link>
    <Link to="?tab=settings">Тохиргоо <ChevronRight/></Link>
    {user && <button disabled={pending} onClick={exit}>Гарах <LogOut/></button>}
    {failed && <p className="error" role="alert">Гарч чадсангүй.</p>}
  </section>;
}

export function Account() {
  const { user, api, phone } = useStore();
  const navigate = useNavigate();
  const [params] = useSearchParams();
  const tab = params.get("tab");
  const exit = useMutation({
    mutationFn: () => api.signOut(),
    onSuccess: () => navigate("/", { replace: true }),
  });
  if (phone) return <MobileProfile exit={() => exit.mutate()} pending={exit.isPending} failed={exit.isError}/>;
  if (!user) return null;
  return <div className="customer" key={user.id}>
    <h1>Профайл</h1>
    <div className="customer-layout">
      <nav aria-label="Профайлын цэс">
        <Link to="/account" aria-current={!tab && "page"}>Хувийн мэдээлэл</Link>
        {user.role !== "customer" && <Link to="/admin">Удирдлага <ArrowUpRight size={16}/></Link>}
        <Link to="/orders">Захиалгууд <ArrowUpRight size={16} /></Link>
        <Link to="/favorites">Хадгалсан <ArrowUpRight size={16} /></Link>
        <Link to="/coupons">Купон <ArrowUpRight size={16} /></Link>
        <Link to="?tab=addresses" aria-current={tab === "addresses" && "page"}>Хаяг</Link>
        <Link to="?tab=notifications" aria-current={tab === "notifications" && "page"}>Мэдэгдэл</Link>
        <Link to="?tab=help" aria-current={tab === "help" && "page"}>Тусламж, санал хүсэлт</Link>
        <button disabled={exit.isPending} onClick={() => exit.mutate()}>Гарах <LogOut size={16} /></button>
        {exit.isError && <p className="error" role="alert">Гарч чадсангүй.</p>}
      </nav>
      {tab === "addresses" ? <Addresses user={user} />
        : tab === "notifications" ? <Notifications user={user} />
        : tab === "help" ? <Help />
        : <Profile user={user} />}
    </div>
  </div>;
}
