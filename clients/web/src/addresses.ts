import { AddressSchema, type Address } from "@reflex/contracts";
import { z } from "zod";

export class AddressConflict extends Error {
  constructor() { super("Хаяг өөрчлөгдсөн байна. Шинэ жагсаалтыг шалгаад дахин оролдоно уу."); }
}

// Compare editable fields only. The API derives formatted text, and changing
// the default in another tab must not be undone by a details edit.
export function addressDetails(a:Address) {
  return JSON.stringify([a.city,a.district,a.districtId,a.khoroo,a.horooId,
    a.building,a.apartment,a.phone || null,a.notes || null]);
}

export function checkAddresses(current:Address[], expected:Address[]) {
  if (current.length !== expected.length || current.some((a,i) => {
    const old = expected[i];
    return a.id !== old.id || a.isDefault !== old.isDefault || addressDetails(a) !== addressDetails(old);
  })) throw new AddressConflict();
}

// Match mapAddress in the mobile API before comparing a Firestore snapshot
// with the profile. Android may persist padding or numeric IDs as text.
function profileAddress(raw:Record<string,unknown>, fallbackId?:string) {
  const text = (v:unknown) => typeof v === "string" ? v.trim()
    : typeof v === "number" || typeof v === "boolean" ? String(v) : "";
  const areaId = (v:unknown) => typeof v === "string" ? Number(v) : v ?? null;
  return AddressSchema.parse({
    id:text(raw.id) || fallbackId, city:text(raw.city) || "Улаанбаатар",
    district:text(raw.district), districtId:areaId(raw.districtId),
    khoroo:text(raw.khoroo), horooId:areaId(raw.horooId),
    building:text(raw.building), apartment:text(raw.apartment),
    phone:raw.phone ? text(raw.phone) : null, notes:raw.notes ? text(raw.notes) : null,
    isDefault:raw.isDefault === true || (typeof raw.isDefault === "string" &&
      ["true","1","yes","on"].includes(raw.isDefault.trim().toLowerCase())),
  });
}

// The profile API omits Android's fullName and other mobile-only fields.
// Read and merge the raw entries in the same Firestore transaction as the write.
export function mergeStoredAddresses(raw:unknown, expected:Address[], next:Address[]) {
  const stored = z.array(z.record(z.string(),z.unknown())).parse(raw ?? []);
  if (stored.length !== expected.length) throw new AddressConflict();
  const current = stored.map((entry,i) => profileAddress(entry,expected[i].id));
  checkAddresses(current,expected);
  const originals = new Map(current.map((a,i) => [a.id,stored[i]]));
  if (originals.size !== current.length) throw new AddressConflict();
  return next.map(address => {
    const previous = originals.get(address.id);
    const {formatted:_,...fields} = address;
    const result:Record<string,unknown> = {...previous,...fields,
      addressLine:[fields.building,fields.apartment].join(", ")};
    delete result.formatted;
    return result;
  });
}
