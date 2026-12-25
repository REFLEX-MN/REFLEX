import type { Catalog } from "./types";
import type { Product } from "@reflex/contracts";

export function samples(): Catalog {
  const createdAt = "2026-01-01T00:00:00Z";
  const names = ["Гадуур хувцас", "Цамц", "Өмд", "Аксессуар"];
  const categories = names.map((name, sortOrder) => ({
    name, sortOrder, id: String(sortOrder), createdAt, updatedAt: createdAt,
  }));
  // A fixed end time per day keeps the demo timer stable across reloads.
  const end = new Date();
  end.setHours(24, 0, 0, 0);
  function sample(photo: number, name: string, category: number, color: string, price: number,
    description: string, salePrice?: number): Product {
    const sizes = category === 3 ? ["One size"] : ["XS", "S", "M", "L", "XL"];
    return {
      id: String(photo), name, description, price, salePrice, categoryId: String(category),
      saleEndsAt: salePrice ? end.toISOString() : null,
      images: [{ url: new URL('/demo/' + photo + '.webp', location.origin).href, sortOrder: 0, isVideo: false }],
      colors: [color], sizes, stock: Object.fromEntries(sizes.map((s, i) => [s, [2, 3, 5, 2, 0][i]])),
      featured: !salePrice, isNewArrival: !salePrice, sortOrder: 0, status: "active", createdAt, updatedAt: createdAt,
    };
  }
  const products = [
    sample(6, "Урт пуховик", 0, "Саарал", 312000, "Өндөр захтай, сул эсгүүртэй урт өвлийн куртка."),
    sample(17, "Өргөн өмд", 2, "Цагаан", 142000, "Шулуун, өргөн загвартай өдөр тутмын өмд."),
    sample(12, "График жинс", 2, "Хар", 168000, "Хээтэй, өргөн эсгүүртэй жинсэн өмд."),
    sample(26, "Савхин хүрэм", 0, "Хар", 295000, "Урд талдаа цахилгаантай богино хүрэм."),
    sample(30, "Shell хүрэм", 0, "Хар", 280000, "Малгайтай, цахилгаан товчтой гадуур хүрэм. Давхарлаж өмсөх сул загвар.", 224000),
    sample(8, "Богино пуховик", 0, "Хар", 220000, "Богино загварын дулаан өвлийн куртка.", 198000),
    sample(14, "Oversize футболк", 1, "Хар", 90000, "Хэвлэмэл зурагтай, уужим загварын богино ханцуйтай цамц.", 72000),
    sample(18, "Ноосон малгай", 3, "Шаргал", 45000, "Ирмэгээ нугалж өмсөх сүлжмэл малгай.", 36000),
  ];
  return { categories, products, campaigns: [] };
}
