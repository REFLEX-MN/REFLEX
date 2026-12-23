import { expect, test } from "vitest";
import { AddressConflict, mergeStoredAddresses } from "./addresses";

test("address edits keep Android recipients by ID and reject concurrent changes", () => {
  const a = {id:"a",city:"Улаанбаатар",district:"Дүүрэг",khoroo:"1",building:"1",apartment:"2",isDefault:true};
  const b = {...a,id:"b",isDefault:false};
  const raw = [{...a,fullName:"First",addressLine:"1, 2"},{...b,fullName:"Second"}];
  const result = mergeStoredAddresses(raw,[a,b],[{...b,building:"3"},a]);
  expect(result).toMatchObject([{fullName:"Second",addressLine:"3, 2"},{fullName:"First"}]);
  expect(() => mergeStoredAddresses([{...raw[0],phone:"99112233"},raw[1]],[a,b],[b])).toThrow(AddressConflict);
  expect(() => mergeStoredAddresses([raw[1]],[a,b],[a,b])).toThrow(AddressConflict);
});
