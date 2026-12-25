import { expect, test } from "vitest";
import { ProductSchema } from "@reflex/contracts";
import { collection } from "./collection";

function item(name: string, description: string, price: number, colors: string[] = []) {
  return ProductSchema.parse({
    id: name, name, description, price, colors, sizes:["M"], stock:{M:1}, status:"active",
    createdAt:"2026-01-01T00:00:00Z", updatedAt:"2026-01-01T00:00:00Z",
  });
}

const products = [
  item("Тэлээ", "Платье дээр зүүнэ", 10000),
  item("Урт платье", "#ZARA", 80000, ["Хар"]),
  item("Jumpsuit", "#H&M", 50000),
  item("Black Hoodie", "", 40000),
  item("Цамц", "Торгон", 30000),
];
function results(q: string, filters: Record<string, string> = {}) {
  return collection({products, categories:[], campaigns:[]}, new URLSearchParams({q, ...filters}))
    .matches.map(p => p.name);
}

test("bilingual search ranks names before descriptions and keeps explicit filters", () => {
  expect(results("Dresses")).toEqual(["Урт платье", "Тэлээ"]);
  expect(results("даашинз", {sort:"asc"})).toEqual(["Тэлээ", "Урт платье"]);
  expect(results("dress", {min:"50000"})).toEqual(["Урт платье"]);
  expect(results("dress", {size:"XL"})).toEqual([]);
  expect(results("комбинзон")).toEqual(["Jumpsuit"]);
  expect(results("хослол")).toEqual([]);
  expect(results("  ")).toHaveLength(products.length);
});

test("matches phrases, colors, partial brands and romanized Mongolian across fields", () => {
  expect(results("  zAr black   даашинз ")).toEqual(["Урт платье"]);
  expect(results("red dress")).toEqual([]);
  expect(results("хар малгайтай цамц")).toEqual(["Black Hoodie"]);
  expect(results("H&M jump-suit")).toEqual(["Jumpsuit"]);
  expect(results("silk tsamts")).toEqual(["Цамц"]);
});
