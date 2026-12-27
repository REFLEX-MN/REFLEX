import type { z } from "zod";
import { db } from "../../firebase";
import { approvedImage, listingIdentity, markets, type Market } from "./links";
import { terms } from "./language";
import type { LeadBatch } from "./offer";

const collection = () => db.collection("marketLeads");

// A new seller observation may replace a lead with an offer, never vice versa.
// Read both collections in the transaction to serialize concurrent imports.
export async function saveLeads(input: z.infer<typeof LeadBatch>, actorUid: string) {
    const unique = new Map(input.leads.map(row => {
        const item = listingIdentity(row.link);
        return [item.key, { ...item, title: row.title, image: row.image && approvedImage(row.image) }];
    }));
    const rows = [...unique.values()];
    const refs = rows.map(row => collection().doc(row.key));
    const offers = rows.map(row => db.collection("marketOffers").doc(row.key));
    return db.runTransaction(async tx => {
        const snapshots = await tx.getAll(...refs, ...offers, { fieldMask: ["title", "image"] });
        let updated = 0;
        rows.forEach((row, i) => {
            if (snapshots[rows.length + i].exists) return;
            const previous = snapshots[i].data();
            const image = row.image ?? previous?.image;
            if (previous?.title === row.title && previous?.image === image) return;
            tx.set(refs[i], { ...row, image, tokens: terms(row.title), savedAt: Date.now(), actorUid });
            updated++;
        });
        return { updated, skipped: input.leads.length - updated };
    });
}

export async function savedLeads(selected: Market[], words: string[], key?: string) {
    let query: FirebaseFirestore.Query = collection();
    if (key) query = query.where("key", "==", key);
    else {
        if (selected.length < markets.length) query = query.where("market", "in", selected);
        if (words.length) query = query.where("tokens", "array-contains", words[0]);
        query = query.orderBy("savedAt", "desc");
    }
    const docs = await query.limit(251).get();
    const rows = docs.docs.slice(0, 250).map(doc => doc.data()).filter(row =>
        selected.includes(row.market) && (key || words.every(word => row.tokens.includes(word)))
    ).sort((a, b) => b.savedAt - a.savedAt);
    return { truncated: docs.size > 250 || rows.length > 50,
        rows: rows.slice(0, 50).map(({ market, title, link, image }) => ({ market, title, link, image })) };
}
