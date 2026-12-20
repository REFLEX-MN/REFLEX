import sharp from "sharp";
import { describe, expect, it } from "vitest";
import { imageCdnUrl, parseImageCdnPath, renderImageCdnVariant } from "../src/lib/image-cdn";

describe("image CDN paths", () => {
    it("round-trips a catalog photo through the CDN link", () => {
        const url = imageCdnUrl("https://shop.web.app", 600, "products/a b.jpg");
        expect(url).toBe("https://shop.web.app/img/600/products/a%20b.jpg");
        expect(parseImageCdnPath(new URL(url!).pathname)).toEqual({ width: 600, objectPath: "products/a b.jpg" });
    });

    it("refuses sizes, folders and files the CDN must not serve", () => {
        expect(parseImageCdnPath("/img/601/products/a.jpg")).toBeNull();
        expect(parseImageCdnPath("/img/600/avatars/a.jpg")).toBeNull();
        expect(parseImageCdnPath("/img/600/products/a.mp4")).toBeNull();
        expect(parseImageCdnPath("/img/600/products/..%2Forders%2Fx.jpg")).toBeNull();
        expect(parseImageCdnPath("/img/600/products/%E0%A4%A.jpg")).toBeNull();
        expect(imageCdnUrl("https://shop.web.app", 600, "orders/a.jpg")).toBeNull();
        expect(imageCdnUrl("", 600, "products/a.jpg")).toBeNull();
    });

    it("renders WebP at the CDN width without upscaling", async () => {
        const source = await sharp({ create: { width: 2000, height: 3000, channels: 3, background: "#000" } }).jpeg().toBuffer();
        const resized = await sharp(await renderImageCdnVariant(source, 600)).metadata();
        expect(resized).toMatchObject({ format: "webp", width: 600, height: 900 });

        const small = await sharp({ create: { width: 300, height: 300, channels: 3, background: "#000" } }).jpeg().toBuffer();
        expect((await sharp(await renderImageCdnVariant(small, 1200)).metadata()).width).toBe(300);
    });
});
