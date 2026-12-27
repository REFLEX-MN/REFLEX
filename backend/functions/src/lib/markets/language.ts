// Keep brands, model numbers and unfamiliar phrases intact for human review.
const glossary = [
    ["连帽卫衣", "малгайтай цамц", "hoodie", "hoodies", "hoody", "連帽衛衣", "連帽運動衫", "帽衫"], ["运动鞋", "спорт гутал", "sneakers", "運動鞋", "sneaker", "sports shoes"],
    ["牛仔裤", "жинсэн өмд", "jeans", "牛仔褲"], ["连衣裙", "даашинз", "dress", "連衣裙", "dresses", "洋裝"],
    ["羽绒服", "өдөн куртка", "down jacket", "羽絨服"], ["短袖", "богино ханцуйтай", "short sleeve"],
    ["长袖", "урт ханцуйтай", "long sleeve", "長袖"], ["运动裤", "бэлтгэлийн өмд", "sweatpants", "運動褲"],
    ["卫衣", "толгойтой цамц", "sweatshirt", "衛衣"], ["衬衫", "цамц", "shirt", "襯衫"],
    ["T恤", "футболк", "t-shirt", "t shirt", "tshirt", "t-shirts", "t shirts", "tshirts"], ["外套", "гадуур хувцас", "jacket"],
    ["毛衣", "ноосон цамц", "sweater"], ["裤子", "өмд", "pants", "褲子"], ["半身裙", "юбка", "skirt"],
    ["靴子", "түрийтэй гутал", "boots"], ["鞋", "гутал", "shoes"], ["背包", "үүргэвч", "backpack", "backpacks", "揹包"],
    ["手提包", "гар цүнх", "handbag"], ["帽子", "малгай", "hat"], ["袜子", "оймс", "socks", "襪子", "sock"],
    ["黑色", "хар", "black"], ["白色", "цагаан", "white"], ["蓝色", "цэнхэр", "blue", "藍色"],
    ["灰色", "саарал", "gray"], ["绿色", "ногоон", "green", "綠色"], ["红色", "улаан", "red", "紅色"],
    ["棕色", "бор", "brown"], ["粉色", "ягаан", "pink"], ["黄色", "шар", "yellow"],
    ["宽松", "сул загвартай", "oversized", "寬鬆"], ["纯棉", "цэвэр даавуун", "cotton", "純棉"],
    ["男士", "эрэгтэй", "men"], ["女士", "эмэгтэй", "women"], ["儿童", "хүүхдийн", "kids", "兒童"],
    ["均码", "нэг размер", "one size", "均碼"], ["冬季", "өвлийн", "winter"], ["夏季", "зуны", "summer"],
    ["新款", "шинэ загвар", "new arrival"], ["条码扫描器", "баркод уншигч", "barcode scanner"],
] as const;

const phrases = glossary.flatMap(row => row.map(word => [word, row] as const))
    .sort(([a], [b]) => b.length - a.length);
const pattern = new RegExp(phrases.map(([word]) => /\p{Script=Han}/u.test(word) ? word
    : "(?<![\\p{L}\\d])" + word + "(?![\\p{L}\\d])").join("|"), "giu");
const dictionary = new Map(phrases.map(([word, row]) => [word.toLowerCase(), row]));

export function localize(value: string, language: "zh" | "mn" | "en" = "mn") {
    const index = { zh: 0, mn: 1, en: 2 }[language];
    return value.normalize("NFKC").replace(pattern, match => " " + dictionary.get(match.toLowerCase())![index] + " ")
        .replace(/\s+/g, " ").trim();
}

export function queryWords(value: string) {
    return localize(value, "en").toLowerCase().match(/[\p{L}\d-]+/gu) ?? [];
}

export function terms(value: string) {
    return [...new Set([value, localize(value, "en"), localize(value, "mn"), localize(value, "zh")]
        .flatMap(text => text.toLowerCase().match(/[\p{L}\d-]+/gu) ?? [])
        .filter(word => word.length <= 60))].slice(0, 96);
}

// Suggestions stay in the staff index. Published category IDs are owned by REFLEX.
export function categoryFor(title: string) {
    const words = new Set(terms(title));
    const categories = [
        ["tops", "hoodie", "sweatshirt", "sweater", "shirt", "t-shirt", "t shirt", "tshirt", "t-shirts", "t shirts", "tshirts"],
        ["outerwear", "jacket", "coat"],
        ["footwear", "shoes", "sneakers", "boots"],
        ["bottoms", "jeans", "pants", "sweatpants", "skirt"],
        ["dresses", "dress"],
        ["accessories", "handbag", "backpack", "hat", "socks"],
    ];
    return categories.find(([, ...matches]) => matches.some(word => words.has(word)))?.[0];
}
