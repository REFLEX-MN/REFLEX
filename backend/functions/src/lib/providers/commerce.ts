import { z } from "zod";

export const supplierSchema = z.enum(["1688", "taobao", "pinduoduo", "alibaba"]);
export type Supplier = z.infer<typeof supplierSchema>;
export const text = z.string().trim().min(1);
export const numericId = z.union([z.string().regex(/^[1-9]\d{0,19}$/), z.number().int().positive().safe().transform(String)]);
export const fen = z.number().int().safe().positive();
export const purchaseSchema = z.object({
    supplier: supplierSchema, goodsId: numericId, skuId: numericId, specId: text.optional(),
    quantity: z.number().int().safe().positive(), budgetFen: fen, label: text,
});
export type Purchase = z.infer<typeof purchaseSchema>;
export function warehouseAddress() {
    return z.object({
        fullName: text, mobile: text, provinceText: text, cityText: text, areaText: text, townText: text.optional(),
        address: text, postCode: text, districtCode: text, phone: text.optional(),
    }).parse(JSON.parse(process.env.SUPPLIER_WAREHOUSE_JSON || "{}"));
}
