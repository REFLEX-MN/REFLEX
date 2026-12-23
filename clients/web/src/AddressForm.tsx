import { useState, type FormEvent } from "react";
import { useQuery } from "@tanstack/react-query";
import type { Address } from "@reflex/contracts";
import { useStore } from "./store";
import "./account.css";

interface AddressProps {
  initial?: Address;
  onSave: (address: Address) => void;
  onCancel: () => void;
}

export function AddressForm({ initial, onSave, onCancel }: AddressProps) {
  const { api, user } = useStore();
  const geo = useQuery({ queryKey: ["geo"], queryFn: () => api.geo(), staleTime: 3600000 });
  const [districtId, setDistrictId] = useState(initial?.districtId);
  const [horooId, setHorooId] = useState(initial?.horooId);
  const district = geo.data?.duuregList.find(item => item.id === districtId);
  const horoos = geo.data?.horooList.filter(item => item.duuregId === district?.id);
  const horoo = horoos?.find(item => item.id === horooId);

  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!district || !horoo) return;
    const data = new FormData(event.currentTarget);
    const field = (key: string) => String(data.get(key) ?? "").trim();
    onSave({
      id: initial?.id ?? crypto.randomUUID(),
      city: "Улаанбаатар",
      district: district.name,
      districtId: district.id,
      khoroo: horoo.name,
      horooId: horoo.id,
      phone: field("phone"),
      building: field("building"),
      apartment: field("apartment"),
      notes: field("notes") || null,
      isDefault: initial?.isDefault ?? !user?.addresses.length,
    });
  }

  return <form className="customer-form" onSubmit={submit}>
    <b>Улаанбаатар</b>
    <label>Утас
      <input name="phone" autoComplete="tel-national" type="tel" pattern="[0-9]{8}" required
        defaultValue={(initial?.phone || user?.phone || "").replace(/^\+976/, "")} />
    </label>
    {geo.isError && <div role="alert" className="error">
      Дүүргийн мэдээлэл ачаалж чадсангүй. <button type="button" onClick={() => geo.refetch()}>Дахин оролдох</button>
    </div>}
    <div className="customer-fields">
      <label>Дүүрэг
        <select required value={district?.id ?? ""} disabled={!geo.data} onChange={event => {
          setDistrictId(Number(event.target.value));
          setHorooId(null);
        }}>
          <option value="">Сонгох</option>
          {geo.data?.duuregList.map(item => <option key={item.id} value={item.id}>{item.name}</option>)}
        </select>
      </label>
      <label>Хороо
        <select required value={horoo?.id ?? ""} disabled={!district} onChange={event => setHorooId(Number(event.target.value))}>
          <option value="">Сонгох</option>
          {horoos?.map(item => <option key={item.id} value={item.id}>{item.name}</option>)}
        </select>
      </label>
    </div>
    <label>Байр, гудамж
      <input name="building" autoComplete="address-line1" required pattern=".*\S.*" defaultValue={initial?.building} />
    </label>
    <label>Тоот
      <input name="apartment" autoComplete="address-line2" required pattern=".*\S.*" defaultValue={initial?.apartment} />
    </label>
    <label>Нэмэлт тайлбар
      <textarea name="notes" rows={2} defaultValue={initial?.notes ?? ""} />
    </label>
    <div className="customer-actions">
      <button className="primary" disabled={!horoo}>Хаяг хадгалах</button>
      <button type="button" className="secondary" onClick={onCancel}>Болих</button>
    </div>
  </form>;
}
