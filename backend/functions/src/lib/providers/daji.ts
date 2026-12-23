import { createHash } from "node:crypto";
import { z } from "zod";
import { fen, numericId as id, text, warehouseAddress, type Purchase } from "./commerce";
import { serviceUnavailable } from "../errors";

// https://wiki-en.dajisaas.com/1688/signature — simplified POST-JSON signature.
// Credentials, warehouse addresses, and upstream errors never enter client responses.
export async function dajiRequest(path: string, fields: Record<string, unknown>, channel: "alibaba" | "taobao" = "alibaba") {
    const appKey = (channel === "taobao" ? process.env.TAOBAO_APP_KEY : process.env.DAJI_APP_KEY)?.trim();
    const secret = (channel === "taobao" ? process.env.TAOBAO_APP_SECRET : process.env.DAJI_APP_SECRET)?.trim();
    if (!appKey || !secret) serviceUnavailable("daji_config", "Missing purchasing credentials");
    const requestTime = String(Date.now());
    const sign = createHash("md5").update(`appKey=${appKey}&requestTime=${requestTime}&secret=${secret}`)
        .digest("hex").toUpperCase();
    const response = await fetch("https://openapi.dajisaas.com/" + channel + "/" + path, {
        method: "POST", headers: { "Content-Type": "application/json" }, redirect: "error",
        body: JSON.stringify({ appKey, requestTime, sign, ...fields }), signal: AbortSignal.timeout(12_000),
    });
    if (!response.ok) throw new Error("Supplier unavailable");
    const envelope = z.object({ code: z.union([z.literal(200), z.literal(0)]), data: z.unknown() });
    return envelope.parse(await response.json()).data;
}

export function createBuyer(purchase: Purchase) {
    const addressParam = warehouseAddress();
    const { goodsId, skuId, specId, quantity, budgetFen } = purchase;
    if (!specId || !/^[a-f0-9]{32}$/i.test(specId)) throw new Error("Missing spec ID");
    const offerId = Number(goodsId);
    if (!Number.isSafeInteger(offerId)) throw new Error("Invalid offer");
    const fields = { flow: "general", addressParam, cargoParamList: [{ offerId, specId, quantity }] };
    return {
        async preview() {
            // The provider spells this field "Resuslt" and quotes totals in fen, including shipping.
            const data = z.object({
                success: z.literal(true),
                orderPreviewResuslt: z.tuple([z.object({
                    status: z.literal(true), sumPayment: fen,
                    cargoList: z.tuple([z.object({ offerId: id, skuId: id, specId: text })]),
                })]),
            }).parse(await dajiRequest("createOrder/preview", fields));
            const [quote] = data.orderPreviewResuslt;
            const [line] = quote.cargoList;
            if (line.offerId !== goodsId || line.skuId !== skuId || line.specId !== specId
                || quote.sumPayment > budgetFen) throw new Error("Supplier quote changed");
            return quote.sumPayment;
        },
        async create(thirdOrderId: string) {
            const data = z.object({
                success: z.literal(true), orderId: id.nullish(), orderList: z.array(id).nullish(),
                failedOfferList: z.array(z.unknown()).max(0).nullish(),
            }).parse(await dajiRequest("trade/createCrossOrder", { ...fields, thirdOrderId, isvBizType: "cross" }));
            const ids = new Set(data.orderList ?? []);
            if (data.orderId) ids.add(data.orderId);
            if (ids.size !== 1) throw new Error("Check supplier order IDs");
            return [...ids][0];
        },
        async verifyUnpaid(orderId: string, quoteFen: number) {
            // Re-read the actual order before authorizing payment. Detail amounts are in yuan.
            const data = z.object({
                baseInfo: z.object({
                    idOfStr: z.literal(orderId), status: z.literal("waitbuyerpay"),
                    totalAmount: z.number().positive(), payTime: z.null().optional(),
                }),
                nativeLogistics: z.object({ address: z.literal(addressParam.address), mobile: z.literal(addressParam.mobile) }),
                productItems: z.tuple([z.object({
                    productID: id, skuID: id, specId: z.literal(specId), quantity: z.literal(quantity),
                })]),
            }).parse(await dajiRequest("trade/get/buyerView", { orderId, webSite: "1688" }));
            const [line] = data.productItems;
            if (line.productID !== goodsId || line.skuID !== skuId || data.baseInfo.totalAmount !== quoteFen / 100
                || quoteFen > budgetFen) throw new Error("Supplier order changed");
        },
        async pay(orderId: string) {
            z.object({ success: z.literal(true), result: z.object({
                paySuccess: z.literal(true), payChannel: z.literal("alipay"),
            }) }).parse(await dajiRequest("trade/pay/protocolPay/preparePay", { orderId, payChannel: "alipay" }));
            return "paid" as const;
        },
    };
}

// Supplier shipment ends at the China warehouse. It does not signal UB arrival.
export async function readSupplierStatus(orderId: string) {
    const { baseInfo } = z.object({
        baseInfo: z.object({ idOfStr: z.literal(orderId), status: text, refundStatus: text.nullish() }),
    }).parse(await dajiRequest("trade/get/buyerView", { orderId, webSite: "1688" }));
    if (baseInfo.refundStatus) return "review";
    switch (baseInfo.status) {
        case "waitbuyerpay": return "awaiting_payment";
        case "waitsellersend": return "paid";
        case "waitbuyerreceive": case "confirm_goods_and_has_subsidy": case "success": return "shipped";
        default: return "review";
    }
}
