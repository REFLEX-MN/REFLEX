import { searchCatalog } from "@reflex/contracts";
import type { Catalog } from "./types";
import { price, stock, preorder } from "./pricing";

export function collection({products, categories}: Catalog, params: URLSearchParams) {
  const category = params.get("category");
  const query = params.get("q") ?? "";
  const candidates = products.filter(p => {
    if (category === "sale" && price(p) >= p.price) return false;
    if (category === "new" && !p.isNewArrival) return false;
    if (category && !["sale","new"].includes(category) && p.categoryId !== category) return false;
    return true;
  });
  candidates.sort((a,b) => b.createdAt.localeCompare(a.createdAt));
  const scope = searchCatalog(candidates, query, categories);
  const sizes = [...new Set(scope.flatMap(p => p.sizes))];
  const ceiling = Math.max(1, ...scope.map(p => price(p)));
  const min = Math.max(0, Number(params.get("min")) || 0);
  const max = params.has("max") ? Number(params.get("max")) : ceiling;
  const selected = params.getAll("size");
  const matches = scope.filter(p => {
    if (price(p) < min || price(p) > max) return false;
    if (selected.length && !selected.some(s => stock(p,s) > 0)) return false;
    if (params.has("ready") && (preorder(p) || !Object.values(p.stock).some(n => n > 0))) return false;
    if (params.has("preorder") && !preorder(p)) return false;
    return !params.has("sale") || price(p) < p.price;
  });
  switch(params.get("sort")) {
    case "asc": matches.sort((a,b) => price(a)-price(b)); break;
    case "desc": matches.sort((a,b) => price(b)-price(a)); break;
    case "discount": matches.sort((a,b) => price(a)/a.price-price(b)/b.price); break;
    case "newest": matches.sort((a,b) => b.createdAt.localeCompare(a.createdAt));
  }
  return {matches, sizes, ceiling, min, max, selected, hasPreorders: scope.some(preorder)};
}
