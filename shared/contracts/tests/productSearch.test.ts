import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import { expect, test } from "vitest";
import { searchCatalog } from "../src/productSearch";
import { groups } from "../src/product-search.json";

test("all catalog aliases work in both directions without collisions", () => {
    const seen = new Set<string>();
    for (const group of groups) {
        const terms = group.split("|");
        const items = terms.map(name => ({ name, description: "", colors: [] }));
        for (const term of terms) {
            expect(seen.has(term)).toBe(false);
            seen.add(term);
            expect(term.split(" ").length).toBeLessThanOrEqual(3);
            const matches = searchCatalog(items, term);
            expect(matches[0].name).toBe(term);
            expect(new Set(matches)).toEqual(new Set(items));
        }
    }
});

test("native search dictionaries match the shared vocabulary", () => {
    execFileSync(process.execPath, [fileURLToPath(new URL("../../../scripts/sync-product-search.mjs", import.meta.url)), "--check"]);
});

test("matches category labels, but not incidental parts of other words", () => {
    const item = {name:"Sample", description:"Харагдана", colors:[], categoryId:"a"};
    expect(searchCatalog([item], "black")).toEqual([]);
    expect(searchCatalog([item], "худи", [{id:"a", name:"Hoodie"}])).toEqual([item]);
});

test("understands casual Latin spellings and one typo per search term", () => {
    const dress = {name:"Урт платье", description:"#ZARA", colors:["Хар"]};
    const jumpsuit = {name:"Jumpsuit", description:"", colors:[]};
    const hoodie = {name:"Hoodie", description:"", colors:[]};
    const catalog = [dress, jumpsuit, hoodie];
    for (const q of ["palaj", "palaaj", "palj", "palaq", "palja", "palajj", "палаж", "даашинж", "har palja", "zarra palajj"]) {
        expect(searchCatalog(catalog, q), q).toEqual([dress]);
    }
    for (const q of ["kombinzon", "KOMBINEZON", "kambinzon", "kombizon", "kombinozn", "комбинзн", "jumpsiut"]) {
        expect(searchCatalog(catalog, q), q).toEqual([jumpsuit]);
    }
    expect(searchCatalog(catalog, "malgaitai tsamt")).toEqual([hoodie]);
    expect(searchCatalog(catalog, "red palja")).toEqual([]);
});

test("never autocorrects exact results, ambiguous guesses, short words or model numbers", () => {
    const catalog = ["Palja", "Dress", "Shirt", "Short", "Coat", "Black"].map(name => ({name, description:"", colors:[]}));
    expect(searchCatalog(catalog, "palja")).toEqual([catalog[0]]);
    expect(searchCatalog(catalog, "palto")).toEqual([catalog[4]]);
    for (const q of ["shart", "pala1", "hat", "hr", "zzzzzz"]) {
        expect(searchCatalog(catalog, q), q).toEqual([]);
    }
});

test("expands general footwear searches and keeps specific products distinct", () => {
    const items = ["Хар сандал", "Ботник", "Хар өсгийтэй туфль", "Өсгийтэй гутал", "Цамц"]
        .map(name => ({name, description:"", colors:[]}));
    for (const query of ["shoes", "гутал", "gutal"]) {
        expect(new Set(searchCatalog(items, query))).toEqual(new Set(items.slice(0, 4)));
    }
    expect(searchCatalog(items, "хар өнгийн гутал")).toEqual([items[0], items[2]]);
    expect(searchCatalog(items, "boots")).toEqual([items[1]]);
    expect(searchCatalog(items, "shirt")).toEqual([items[4]]);
});

test("handles catalog spellings, brand phrases and garment context", () => {
    const items = ["Жинсэн юбка", "Жинсэн жакет", "Цагаан цамц", "Богино платье", "Ягаан платье", "Хослол", "Жилетка"]
        .map(name => ({name, description:"", colors:[]}));
    items[0].description = "#Pull&Bear";
    items[3].description = "#MNG Силкен материалтай, хөх хэсэгтээ порлонтой";
    items[5].description = "Оранж элгэн корсэттэй";
    for (const [query, index] of [
        ["jins yubka", 0], ["жинс юбка", 0], ["jean jacket", 1], ["jeans jacket", 1],
        ["cagaan camc", 2], ["shirts for women", 2], ["эмэгтэй цамц", 2], ["рубашка", 2],
        ["мини платье", 3], ["silk dress", 3], ["манго", 3], ["pull and bear", 0],
        ["orange suede", 5], ["корсет", 5], ["jac", 1],
    ] as const) expect(searchCatalog(items, query), query).toEqual([items[index]]);
    for (const query of ["jeans", "sport", "blue", "mint dress", "midi dress", "плащ", "test", "west", "rest", "slit"]) {
        expect(searchCatalog(items, query), query).toEqual([]);
    }
    expect(searchCatalog(items, "dre")).toEqual(searchCatalog(items, "palaj"));
});
