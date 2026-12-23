import { expect, it } from "vitest";
import { groupOptions, supplierQuote } from "../src/lib/supplier-catalog";

const listing = {
    goodsId: "1", title: "Jacket", description: "", images: [],
    variants: [
        { skuId: "1", label: "黑色 / 2XL", priceFen: 3599, stock: 3 },
        { skuId: "2", label: "黑色 / M【75-100斤】", priceFen: 3200, stock: 7 },
        { skuId: "3", label: "白色 / M", priceFen: 3100, stock: 4 },
    ],
};

it("splits colors into native sizes and prices each color to cover its highest cost", () => {
    const groups = groupOptions(listing);
    expect(groups.map((group) => group.variants.map((v) => v.size))).toEqual([["M", "XXL"], ["M"]]);
    const source = { goodsId: "1", variants: groups[0].variants, cargoMnt: 5000, markupMnt: 17400 };
    expect(supplierQuote(listing, source, 501, { M: 2 })).toMatchObject({ price: 40431, stock: { M: 5, XXL: 3 } });
});

it("blocks withdrawn or relabelled options and ignores unreviewed replacements", () => {
    const [black] = groupOptions(listing);
    const source = { goodsId: "1", variants: black.variants, cargoMnt: 0, markupMnt: 0 };
    const changed = { ...listing, variants: [
        { ...listing.variants[0], label: "黑色 / S" },
        { ...listing.variants[1], skuId: "4" },
    ] };
    expect(supplierQuote(changed, source, 500, {})).toMatchObject({ price: null, stock: { M: 0, XXL: 0 } });
});

it("rejects ambiguous size mappings instead of silently combining inventory", () => {
    const duplicate = { ...listing.variants[0], skuId: "5", label: "黑色 / XXL" };
    expect(() => groupOptions({ ...listing, variants: [...listing.variants, duplicate] })).toThrow("Ambiguous");
});
