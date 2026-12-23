import type { FastifyInstance } from "fastify";
import { z } from "zod";
import { db } from "../firebase";
import { requireViewer } from "./auth";
import { conflict, forbidden, notFound } from "./errors";
import { COLLECTIONS, serverTimestamp } from "./firestore";
import { fen, numericId, text, warehouseAddress, type Purchase, type Supplier } from "./providers/commerce";

// Operations maintains these records after signing a standing order agreement
// and reconciling a real advance with the seller. Clients cannot write either.
const account = (uid: string) => db.collection("supplierAccounts").doc(uid);
export const contractRef = (platform: Supplier, goodsId: string) =>
    db.collection("supplierContracts").doc(platform + "_" + goodsId);

const variant = z.object({
    skuId: numericId, label: text, priceFen: fen, stock: z.number().int().safe().nonnegative(),
});
const contract = z.object({
    active: z.literal(true), expiresAtMs: fen, sellerUid: text.regex(/^[a-zA-Z0-9_-]{1,128}$/),
    revision: text, variants: z.array(variant).min(1),
}).refine((v) => v.expiresAtMs > Date.now() && new Set(v.variants.map((s) => s.skuId)).size === v.variants.length);
const listing = z.object({
    title: text, description: z.string().default(""),
    images: z.array(text.refine((src) => {
        const url = URL.parse(src);
        return url?.protocol === "https:" && !url.username && !url.password && !url.port
            && /(^|\.)alicdn\.com$/i.test(url.hostname);
    })).min(1).max(8),
});

export async function contractListing(platform: Supplier, goodsId: string) {
    const doc = await contractRef(platform, goodsId).get();
    const approved = contract.safeParse(doc.data());
    const media = listing.safeParse(doc.data());
    if (!approved.success || !media.success) conflict("contract_unavailable", "No active seller catalog for this item");
    return { goodsId, ...media.data, variants: approved.data.variants };
}

// Read everything before the caller reserves the daily limit. All writes,
// including seller stock, advance and inbox, commit in that same transaction.
export async function prepareDirectOrder(tx: FirebaseFirestore.Transaction, id: string, orderId: string, purchase: Purchase,
    sellerUid: string, revision: string) {
    const { supplier, goodsId, skuId, label, quantity, budgetFen } = purchase;
    const ref = contractRef(supplier, goodsId);
    const doc = await tx.get(ref);
    const terms = contract.parse(doc.data());
    const item = terms.variants.find((v) => v.skuId === skuId && v.label === label);
    if (terms.sellerUid !== sellerUid || terms.revision !== revision || !item || item.stock < quantity) {
        throw new Error("Seller terms changed");
    }
    const seller = account(sellerUid);
    const balance = z.object({ active: z.literal(true), prepaidFen: fen }).parse((await tx.get(seller)).data());
    const quoteFen = fen.parse(item.priceFen * quantity);
    if (quoteFen > budgetFen || quoteFen > balance.prepaidFen) throw new Error("Insufficient allowance");
    const warehouse = warehouseAddress();
    return {
        quoteFen,
        commit() {
            item.stock -= quantity;
            tx.update(ref, { variants: terms.variants });
            tx.update(seller, { prepaidFen: balance.prepaidFen - quoteFen });
            tx.create(seller.collection("orders").doc(id), {
                id, orderId, supplier, goodsId, skuId, label, quantity, quoteFen, warehouse, revision,
                state: "paid", createdAt: serverTimestamp(),
            });
        },
    };
}

const orderSchema = z.object({
    id: text, supplier: text, goodsId: text, skuId: text, label: text, quantity: fen, quoteFen: fen,
    warehouse: z.record(z.string()), revision: text,
});
const shipment = z.object({ tracking: text.max(100), carrier: text.max(100) });

function awaitingGoods(order: FirebaseFirestore.DocumentSnapshot) {
    return order.get("status") === "confirmed" && order.get("paymentStatus") === "paid" && !order.get("refundRequest");
}

export function registerSellerRoutes(app: FastifyInstance) {
    app.get("/v1/seller/orders", {
        schema: { tags: ["Seller"], response: { 200: z.array(orderSchema) } },
    }, async (request, reply) => {
        const seller = account(requireViewer(request).uid);
        if (process.env.DIRECT_SELLERS_ENABLED !== "true" || (await seller.get()).get("active") !== true) forbidden();
        reply.header("Cache-Control", "private, no-store");
        const docs = await seller.collection("orders").where("state", "==", "paid").limit(50).get();
        if (docs.empty) return [];
        const orders = await db.getAll(...docs.docs.map((doc) => db.collection(COLLECTIONS.orders).doc(doc.get("orderId"))));
        // Strip internal order references. A refund or cancellation stops release
        // even if it arrived after the seller's advance was drawn down.
        return docs.docs.filter((_, i) => awaitingGoods(orders[i])).map((doc) => orderSchema.parse(doc.data()));
    });

    app.post("/v1/seller/orders/:id/ship", {
        schema: { tags: ["Seller"], params: z.object({ id: z.string().regex(/^[a-f0-9]{32}$/) }),
            body: shipment, response: { 200: z.object({ ok: z.boolean() }) } },
    }, async (request) => {
        const { uid } = requireViewer(request);
        const { id } = request.params as { id: string };
        const body = shipment.parse(request.body);
        const seller = account(uid);
        const receipt = seller.collection("orders").doc(id);
        const job = db.collection("supplierPurchases").doc(id);
        await db.runTransaction(async (tx) => {
            const [owner, order, purchase] = await tx.getAll(seller, receipt, job);
            if (process.env.DIRECT_SELLERS_ENABLED !== "true" || owner.get("active") !== true) forbidden();
            if (!order.exists || purchase.get("sellerUid") !== uid) notFound("Seller order not found");
            if (order.get("state") === "shipped" && order.get("tracking") === body.tracking
                && order.get("carrier") === body.carrier) return;
            const customerOrder = await tx.get(db.collection(COLLECTIONS.orders).doc(order.get("orderId")));
            if (!awaitingGoods(customerOrder) || order.get("state") !== "paid" || purchase.get("state") !== "paid") {
                conflict("shipment_conflict", "Check seller order status");
            }
            const update = { ...body, state: "shipped", shippedAt: serverTimestamp() };
            tx.update(receipt, update);
            tx.update(job, update);
        });
        return { ok: true };
    });
}
