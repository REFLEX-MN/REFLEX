import { identify, approvedImage, listingTitle, searchMarket, searchMatches } from "../../backend/functions/src/lib/markets/links";
import { Offer, LeadBatch } from "../../backend/functions/src/lib/markets/offer";

const byId = id => document.getElementById(id);
const message = text => byId("message").textContent = text;
let current;
let saved = [];

let leads = [];
let choices = [];

// This function is serialized into the selected tab. No page scripts, hidden
// state, cookies, storage or background requests are used.
function visibleCards() {
    const cards = [];
    for (const a of document.links) {
        if (a.tagName !== "A" || !a.href.startsWith("https://") || !a.getClientRects().length
            || !a.checkVisibility({ checkOpacity: true, checkVisibilityCSS: true })) continue;
        const img = a.querySelector("img");
        const heading = a.querySelector('h1,h2,h3,h4,h5,h6,[class*="title" i],[class*="item-name" i]');
        const title = heading?.innerText?.trim() || a.title || img?.alt || a.ariaLabel || a.innerText?.split("\n").find(t => t.trim());
        if (!title) continue;
        cards.push({ link: a.href, title: title.slice(0, 300),
            image: img?.currentSrc || img?.dataset.src || img?.dataset.lazySrc || img?.src });
    }
    return { link: location.href, cards };
}

function countChoices() {
    const count = choices.filter(item => item.box.checked).length;
    byId("selected").disabled = !count || count > 200;
    byId("selected").textContent = count > 200 ? "Select up to 200 listings" : "Save selected links (" + count + ")";
}

function review(result, source) {
    if (searchMarket(result.link) !== source) return message("Page changed. Reopen the extension.");
    const unique = new Map();
    for (const card of result.cards) {
        const item = identify(card.link);
        if (!item || !searchMatches(source, item.market) || unique.has(item.key)) continue;
        const title = listingTitle(card.title);
        if (title.length < 2 || item.link.length > 2048) continue;
        const image = approvedImage(card.image ?? "");
        unique.set(item.key, { title, link: item.link, image: image && image.length <= 2048 ? image : undefined });
    }
    byId("market").textContent = source + " · " + unique.size + " listings";
    if (!unique.size) return message("No supported product links were visible. Open a product detail page to capture it separately.");
    byId("review").hidden = false;
    for (const row of unique.values()) {
        const label = document.createElement("label");
        const box = document.createElement("input");
        box.type = "checkbox";
        box.addEventListener("change", countChoices);
        const text = document.createElement("span");
        text.textContent = row.title;
        const open = document.createElement("a");
        open.href = row.link;
        open.target = "_blank";
        open.rel = "noopener noreferrer";
        open.textContent = "View";
        label.append(box, text, open);
        byId("cards").append(label);
        choices.push({ box, row });
    }
    countChoices();
}

function renderLeads() {
    byId("leadActions").hidden = !leads.length;
    byId("exportLeads").textContent = "Export saved links (" + leads.length + ")";
}

function exportJSON(value, name) {
    const download = document.createElement("a");
    download.href = URL.createObjectURL(new Blob([JSON.stringify(value)], { type: "application/json" }));
    download.download = name;
    download.click();
    setTimeout(() => URL.revokeObjectURL(download.href), 1000);
}

for (const id of ["all", "none"]) byId(id).onclick = () => {
    for (const choice of choices) choice.box.checked = id === "all";
    countChoices();
};

byId("selected").onclick = async () => {
    const combined = new Map(leads.map(row => [identify(row.link).key, row]));
    for (const { row, box } of choices) if (box.checked) combined.set(identify(row.link).key, row);
    const parsed = LeadBatch.safeParse({ leads: [...combined.values()] });
    if (!parsed.success || new Blob([JSON.stringify(parsed.data)]).size > 900000) {
        return message("Export and clear your saved links first. Save up to 200 at a time.");
    }
    try {
        await chrome.storage.local.set(parsed.data);
        leads = parsed.data.leads;
        renderLeads();
        message("Saved locally. Export links and open the JSON file in REFLEX Admin.");
    } catch { message("Could not save this batch. Export saved links and retry."); }
};
byId("exportLeads").onclick = () => exportJSON({ leads }, "reflex-links.json");
byId("clearLeads").onclick = async () => {
    if (!confirm("Clear all saved discovery links?")) return;
    await chrome.storage.local.remove("leads");
    leads = [];
    renderLeads();
    message("Saved links cleared.");
};

function readVisibleProduct() {
    const meta = name => document.querySelector('meta[property="' + name + '"]')?.content;
    return {
        link: location.href,
        title: document.querySelector("h1")?.innerText || meta("og:title") || document.title,
        photos: [meta("og:image"), ...Array.from(document.images)
            .filter(image => image.clientWidth >= 250 && image.clientHeight >= 250)
            .map(image => image.currentSrc)].filter(Boolean).slice(0, 12),
    };
}

function render() {
    byId("export").textContent = "Export JSON (" + saved.length + ")";
    byId("export").disabled = byId("remove").disabled = !saved.length;
    byId("saved").replaceChildren(...saved.map(offer => {
        const li = document.createElement("li");
        li.textContent = identify(offer.link).market + " · " + offer.title;
        return li;
    }));
}

function addVariant() {
    const row = document.createElement("div");
    row.className = "line";
    for (const name of ["SKU", "Label", "Price", "Stock"]) {
        const field = document.createElement("input");
        field.required = true;
        field.placeholder = name;
        field.ariaLabel = name;
        if (name === "Price" || name === "Stock") {
            field.type = "number";
            field.step = name === "Price" ? "0.01" : "1";
            field.min = name === "Price" ? "0.01" : "0";
        }
        row.append(field);
    }
    const remove = document.createElement("button");
    remove.type = "button";
    remove.textContent = "×";
    remove.onclick = () => row.remove();
    row.append(remove);
    byId("variants").append(row);
}

async function init() {
    saved = (await chrome.storage.local.get("offers")).offers ?? [];
    leads = (await chrome.storage.local.get("leads")).leads ?? [];
    renderLeads();
    render();
    const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
    current = identify(tab.url);
    if (!current) {
        byId("offerActions").hidden = !saved.length;
        const source = searchMarket(tab.url);
        if (!source) return message("Open a supported product or search results page.");
        const [{ result }] = await chrome.scripting.executeScript({ target: { tabId: tab.id }, func: visibleCards });
        return review(result, source);
    }
    const [{ result }] = await chrome.scripting.executeScript({ target: { tabId: tab.id }, func: readVisibleProduct });
    if (identify(result.link)?.key !== current.key) return message("The page changed. Reopen capture.");
    byId("market").textContent = current.market + " · " + current.id;
    byId("title").value = result.title.trim().slice(0, 300);
    byId("photos").value = [...new Set(result.photos.map(approvedImage).filter(Boolean))].slice(0, 8).join("\n");
    byId("editor").hidden = false;
    addVariant();
}

byId("add").onclick = addVariant;
byId("editor").onsubmit = async event => {
    event.preventDefault();
    const variants = Array.from(byId("variants").children).map(row => {
        const [skuId, label, price, stock] = Array.from(row.querySelectorAll("input"), field => field.value);
        return { skuId, label, priceMinor: Math.round(Number(price) * 100), stock: Number(stock) };
    });
    const parsed = Offer.safeParse({ link: current.link, title: byId("title").value, seller: byId("seller").value,
        images: byId("photos").value.trim().split(/\s+/), minimum: Number(byId("minimum").value),
        currency: byId("currency").value, observedAt: Date.now(), variants });
    if (!parsed.success) return message(parsed.error.issues[0].message);
    const offers = [...saved.filter(row => identify(row.link)?.key !== current.key), parsed.data];
    if (offers.length > 50 || new Blob([JSON.stringify({ offers })]).size > 900000) return message("Export and clear this batch first.");
    await chrome.storage.local.set({ offers });
    saved = offers;
    byId("confirm").checked = false;
    message("Saved. Export within an hour to keep stock current.");
    render();
};
byId("export").onclick = () => exportJSON({ offers: saved }, "reflex-offers.json");
byId("remove").onclick = async () => {
    if (!confirm("Clear all locally saved listings?")) return;
    await chrome.storage.local.remove("offers");
    saved = [];
    render();
};
init().catch(() => message("This page could not be read. Reopen capture on a supported listing."));
