import type { DefaultTreeAdapterMap } from "parse5";
import { approvedImage } from "./links";

export function cardContent(anchor: DefaultTreeAdapterMap["element"]) {
    let heading = "", alt = "", image = "", label = "";
    const text: string[] = [];
    const nodes = anchor.childNodes.slice().reverse().map(node => ({ node, name: false }));
    while (nodes.length) {
        const { node, name } = nodes.pop()!;
        if ("value" in node) {
            text.push(node.value);
            if (name) heading += node.value;
        }
        if (!("tagName" in node) || ["script", "style", "noscript", "template"].includes(node.tagName)) continue;
        const attr = (key: string) => node.attrs.find(a => a.name === key)?.value;
        if (attr("hidden") != null || attr("aria-hidden") === "true") continue;
        if (node.tagName === "img") {
            alt ||= attr("alt")?.trim() ?? "";
            for (const key of ["data-src", "data-lazy-src", "data-original", "src"]) {
                image ||= approvedImage(attr(key) ?? "") ?? "";
            }
        }
        label ||= attr("title")?.trim() ?? "";
        const part = name || /^h[1-6]$/.test(node.tagName) || /(?:title|item-name|product-name)/i.test(attr("class") ?? "");
        for (let i = node.childNodes.length - 1; i >= 0; i--) nodes.push({ node: node.childNodes[i], name: part });
    }
    return { title: heading.trim() || alt || label || text.join(" ").trim(), image };
}
