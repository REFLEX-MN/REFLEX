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

test("mobile whitespace and numeric strings match the profile API without hiding real edits", () => {
  const a = {id:"a",city:"Улаанбаатар",district:"Дүүрэг",districtId:1,khoroo:"1",horooId:12,
    building:"12-р байр",apartment:"8",phone:"99112233",notes:"Жишээ",isDefault:true};
  const raw = [{...a,id:" a ",building:"12-р байр ",apartment:8,phone:" 99112233",notes:"Жишээ ",
    districtId:"1",horooId:"12",isDefault:"true",fullName:"Recipient"}];
  expect(mergeStoredAddresses(raw,[a],[])).toEqual([]);
  expect(mergeStoredAddresses(raw,[a],[{...a,building:"2"}])).toMatchObject([
    {id:"a",building:"2",fullName:"Recipient",addressLine:"2, 8"},
  ]);
  expect(() => mergeStoredAddresses(raw,[{...a,building:"Other"}],[a])).toThrow(AddressConflict);
});
