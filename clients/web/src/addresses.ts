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

// The profile API omits Android's fullName and other mobile-only fields.
// Read and merge the raw entries in the same Firestore transaction as the write.
export function mergeStoredAddresses(raw:unknown, expected:Address[], next:Address[]) {
  const stored = z.array(z.record(z.string(),z.unknown())).parse(raw ?? []);
  const current = stored.map((entry,i) => AddressSchema.parse({
    ...entry,id:entry.id || expected[i]?.id,city:entry.city || "Улаанбаатар",
    phone:entry.phone || null,notes:entry.notes || null,
  }));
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
