import { FieldValue } from "firebase-admin/firestore";
import * as logger from "firebase-functions/logger";
import { z } from "zod";
import { db } from "../firebase";
import { COLLECTIONS, serverTimestamp } from "./firestore";
import { contractRef, prepareDirectOrder } from "./direct-sellers";
import { purchaseSchema, supplierSchema, type Supplier } from "./providers/commerce";
import { fetchSupplierProduct } from "./providers/supplier-catalog";
import { createBuyer, readSupplierStatus } from "./providers/daji";
import { hashValue } from "./utils";

export const purchaseCollection = "supplierPurchases";
export const dajiEnabled = () => process.env.ALIBABA_1688_ENABLED === "true"
    && process.env.DAJI_ORDERS_ENABLED === "true";
export const directEnabled = () => process.env.DIRECT_SELLERS_ENABLED === "true";
export const pddEnabled = () => process.env.PINDUODUO_ENABLED === "true"
    && process.env.PINDUODUO_CHECKS_ENABLED === "true";
const enabled = (supplier: Supplier) => supplier === "1688" ? dajiEnabled()
    : supplier === "pinduoduo" ? pddEnabled() : directEnabled();
export const purchasesEnabled = () => dajiEnabled() || directEnabled() || pddEnabled();
const canPay = (supplier: Supplier) => supplier === "1688" ? process.env.DAJI_AUTOPAY_ENABLED === "true"
    : directEnabled() && process.env.DIRECT_PREPAY_ENABLED === "true";

export const purchaseRef = (orderId: string, index: number) =>
    db.collection(purchaseCollection).doc(hashValue(orderId + ":" + index).slice(0, 32));

const positiveInt = z.number().positive().int().safe();
const lineSchema = z.object({ productId: z.string(), size: z.string(), quantity: positiveInt, unitPrice: positiveInt });
const mapping = z.object({
    supplier: supplierSchema.default("pinduoduo"), goodsId: z.string().regex(/^[1-9]\d{0,19}$/),
    pricesFen: z.record(z.number().int().nonnegative()), sellRate: z.number().positive().finite(),
    cargoMnt: z.number().nonnegative(), markupMnt: z.number().nonnegative(),
    variants: z.array(z.object({ skuId: z.string(), size: z.string(), label: z.string(), specId: z.string().optional() })),
});

// Enqueue only during the first verified settlement. Do not call external APIs
// from the payment transaction, which Firestore may run multiple times.
export async function preparePurchases(tx: FirebaseFirestore.Transaction, orderId: string, items: unknown) {
    const lines = z.array(lineSchema).safeParse(items);
    if (!lines.success || !lines.data.length) return () => {};
    const sourceRefs = [...new Set(lines.data.map((line) => line.productId))]
        .map((id) => db.collection("pinduoduoSources").doc(id));
    const sources = new Map((await tx.getAll(...sourceRefs)).map((doc) => [doc.id, mapping.safeParse(doc.data())]));
    const refs = new Map<string, FirebaseFirestore.DocumentReference>();
    if (directEnabled()) {
        for (const parsed of sources.values()) {
            if (!parsed.success || parsed.data.supplier === "1688" || !enabled(parsed.data.supplier)) continue;
            const ref = contractRef(parsed.data.supplier, parsed.data.goodsId);
            refs.set(ref.id, ref);
        }
    }
    const contracts = new Map((refs.size ? await tx.getAll(...refs.values()) : []).map((doc) => [doc.id, doc]));
    return () => {
        lines.data.forEach(({ productId, size, quantity, unitPrice }, index) => {
            const parsed = sources.get(productId);
            if (!parsed?.success) return;
            const source = parsed.data;
            const { supplier, goodsId } = source;
            if (!enabled(supplier)) return;
            const terms = contracts.get(supplier + "_" + goodsId);
            const direct = terms?.get("active") === true && typeof terms.get("revision") === "string"
                && typeof terms.get("sellerUid") === "string";
            const variant = source.variants.find((v) => v.size === size);
            if (!variant) return;
            const allowance = unitPrice - source.cargoMnt - source.markupMnt;
            const budgetFen = Math.min(source.pricesFen[size] ?? 0, Math.floor(allowance * 100 / source.sellRate)) * quantity;
            tx.create(purchaseRef(orderId, index), {
                orderId, supplier, goodsId, skuId: variant.skuId, label: variant.label, quantity, budgetFen,
                ...(variant.specId ? { specId: variant.specId } : {}),
                ...(direct ? { sellerUid: terms.get("sellerUid"), revision: terms.get("revision") } : {}),
                state: "queued", checkAfter: Date.now() + 20 * 60_000,
                autoPay: canPay(supplier) && (supplier === "1688" || direct), createdAt: serverTimestamp(),
            });
        });
    };
}

// Claim each external write once. If its outcome is ambiguous, leave the
// attempt for reconciliation. Retrying a timed-out debit could pay twice.
export async function processPurchase(id: string) {
    if (!purchasesEnabled()) return;
    const ref = db.collection(purchaseCollection).doc(id);
    const job = await ref.get();
    if (!job.exists || job.get("state") !== "queued") return;
    const orderRef = db.collection(COLLECTIONS.orders).doc(job.get("orderId"));
    const supplier = supplierSchema.parse(job.get("supplier"));
    if (!enabled(supplier)) return;
    const autoPay = job.get("autoPay") === true && canPay(supplier);
    const advance = (from: string, state: string, quoteFen = 0) => db.runTransaction(async (tx) => {
        const [current, order] = await tx.getAll(ref, orderRef);
        if (current.get("state") !== from) return false;
        if (order.get("paymentStatus") !== "paid" || order.get("paymentMethod") !== "qpay"
            || order.get("status") !== "confirmed" || order.get("refundRequest")
            || order.get("paymentSession.paidAmount") !== order.get("total")
            || Date.now() - current.get("createdAt").toMillis() > 15 * 60_000) {
            tx.update(ref, { state: "review", checkAfter: FieldValue.delete() });
            return false;
        }
        const direct = state === "paid" && supplier !== "1688"
            ? await prepareDirectOrder(tx, id, orderRef.id, purchaseSchema.parse(current.data()),
                current.get("sellerUid"), current.get("revision"))
            : undefined;
        if (direct) quoteFen = direct.quoteFen;
        if (state === "creating" || direct) {
            if (quoteFen > positiveInt.parse(Number(process.env.SUPPLIER_LINE_LIMIT_FEN))) throw new Error("Over limit");
            const day = new Date(Date.now() + 8 * 3600_000).toISOString().slice(0, 10);
            const counter = db.collection(COLLECTIONS.opsState).doc("sourcing_" + day);
            const used = (await tx.get(counter)).get("reservedFen") ?? 0;
            if (used + quoteFen > positiveInt.parse(Number(process.env.SUPPLIER_DAILY_LIMIT_FEN))) {
                tx.update(ref, { state: "review", checkAfter: FieldValue.delete() });
                return false;
            }
            tx.set(counter, { reservedFen: used + quoteFen });
            direct?.commit();
        }
        tx.update(ref, { state, ...(quoteFen ? { quoteFen } : {}),
            ...(direct ? { supplierOrderId: id } : {}),
            ...(direct || state === "manual" ? { checkAfter: FieldValue.delete() } : {}),
            updatedAt: serverTimestamp() });
        return true;
    });
    if (!await advance("queued", "checking")) return;
    try {
        const purchase = purchaseSchema.parse(job.data());
        if (supplier !== "1688") {
            const listing = await fetchSupplierProduct(purchase.goodsId, supplier);
            const option = listing.variants.find((v) => v.skuId === purchase.skuId && v.label === purchase.label);
            if (!option || option.stock < purchase.quantity || option.priceFen * purchase.quantity > purchase.budgetFen) {
                throw new Error("Listing changed");
            }
            await advance("checking", autoPay ? "paid" : "manual");
            return;
        }
        const buyer = createBuyer(purchase);
        const quoteFen = await buyer.preview();
        if (!await advance("checking", "creating", quoteFen)) return;
        const supplierOrderId = await buyer.create(id);
        await ref.update({ supplierOrderId, state: autoPay ? "verifying" : "awaiting_payment" });
        if (!autoPay) return;
        await buyer.verifyUnpaid(supplierOrderId, quoteFen);
        if (!await advance("verifying", "paying")) return;
        await buyer.pay(supplierOrderId);
        await ref.update({ state: "paid", updatedAt: serverTimestamp() });
    } catch {
        logger.warn("supplier.purchase_review", { id });
        // A lost commit acknowledgement must not overwrite a completed prepaid order.
        await db.runTransaction(async (tx) => {
            const current = await tx.get(ref);
            if (["checking", "creating", "verifying", "paying"].includes(current.get("state"))) {
                tx.update(ref, { state: "review", checkAfter: FieldValue.delete(), updatedAt: serverTimestamp() });
            }
        });
    }
}

// Poll only open purchases. Reconciliation must never retry a create or payment.
export async function syncPurchases() {
    if (!purchasesEnabled()) return;
    const pending = await db.collection(purchaseCollection).where("checkAfter", "<=", Date.now())
        .orderBy("checkAfter").limit(20).get();
    for (let start = 0; start < pending.size; start += 4) {
        await Promise.all(pending.docs.slice(start, start + 4).map(async (job) => {
            const previous = job.get("state");
            const supplierId = job.get("supplierOrderId");
            const nextCheck = Date.now() + 30 * 60_000;
            try {
                // A worker that never completed within its time limit needs a human check.
                const refreshed = job.get("supplier") === "1688" && dajiEnabled() && supplierId && ["paid", "awaiting_payment"].includes(previous)
                    ? await readSupplierStatus(supplierId) : "review";
                const state = refreshed === "awaiting_payment" && previous === "paid" ? "review" : refreshed;
                await job.ref.update({
                    state, updatedAt: serverTimestamp(),
                    checkAfter: state === "review" || state === "shipped" ? FieldValue.delete() : nextCheck,
                }, { lastUpdateTime: job.updateTime });
            } catch {
                logger.warn("supplier.status_unavailable", { id: job.id });
                await job.ref.update({ checkAfter: nextCheck }, { lastUpdateTime: job.updateTime })
                    .catch(() => logger.warn("supplier.status_deferred", { id: job.id }));
            }
        }));
    }
}
