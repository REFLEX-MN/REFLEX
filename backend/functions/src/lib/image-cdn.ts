import sharp from "sharp";

// Public catalog photos are served as `<cdn>/img/<width>/<objectPath>`:
// Firebase Hosting rewrites /img/** to the `img` function, which resizes the
// Storage original and returns it with a one-year public cache header, so the
// Hosting CDN edge answers every later request (~70 ms from Ulaanbaatar vs
// ~500 ms for a Firebase Storage download URL).

// Only these widths are served, so the CDN cache can't be flooded with
// arbitrary sizes. 600 covers grid/rail tiles at 3x, 1200 covers full-width
// covers and the product gallery.
export const IMAGE_CDN_WIDTHS = { thumb: 600, full: 1200 } as const;
export type ImageCdnWidth = typeof IMAGE_CDN_WIDTHS[keyof typeof IMAGE_CDN_WIDTHS];

const ALLOWED_WIDTHS = new Set<number>(Object.values(IMAGE_CDN_WIDTHS));
// Catalog photos only. Avatars are public-read too but never go through here.
const CDN_OBJECT_PREFIXES = ["products/", "campaigns/"];
const CDN_IMAGE_EXTENSION = /\.(jpe?g|png|webp|heic|heif|avif)$/i;
const WEBP_QUALITY = 78;

export const IMAGE_CDN_CACHE_CONTROL = "public, max-age=31536000, s-maxage=31536000, immutable";

/** True for Storage paths the CDN may serve: catalog folders, image files, no traversal. */
export function isImageCdnObjectPath(objectPath: string) {
    const segments = objectPath.split("/");
    if (segments.some((segment) => !segment || segment === "." || segment === "..")) {
        return false;
    }
    return CDN_OBJECT_PREFIXES.some((prefix) => objectPath.startsWith(prefix))
        && CDN_IMAGE_EXTENSION.test(objectPath);
}

/** CDN link for a Storage object, or null when the path is not a CDN-able catalog photo. */
export function imageCdnUrl(baseUrl: string, width: ImageCdnWidth, objectPath: string) {
    if (!baseUrl || !isImageCdnObjectPath(objectPath)) {
        return null;
    }
    const encodedPath = objectPath.split("/").map(encodeURIComponent).join("/");
    return `${baseUrl}/img/${width}/${encodedPath}`;
}

/** Parses `/img/<width>/<objectPath>` from the Hosting rewrite; null for anything else. */
export function parseImageCdnPath(pathname: string): { width: ImageCdnWidth; objectPath: string } | null {
    const match = /^\/img\/(\d+)\/(.+)$/.exec(pathname);
    if (!match) {
        return null;
    }
    const width = Number(match[1]);
    if (!ALLOWED_WIDTHS.has(width)) {
        return null;
    }
    let objectPath: string;
    try {
        objectPath = match[2].split("/").map(decodeURIComponent).join("/");
    } catch {
        return null;
    }
    return isImageCdnObjectPath(objectPath)
        ? { width: width as ImageCdnWidth, objectPath }
        : null;
}

/** Resizes an original photo to the CDN width as WebP (never upscales). */
export function renderImageCdnVariant(source: Buffer, width: ImageCdnWidth) {
    return sharp(source)
        .rotate()
        .resize({ width, withoutEnlargement: true })
        .webp({ quality: WEBP_QUALITY })
        .toBuffer();
}

export function buildFirebaseMediaDownloadUrl(bucketName: string, objectPath: string, downloadToken: string) {
    const encodedObjectPath = encodeURIComponent(objectPath);
    const params = new URLSearchParams({
        alt: "media",
        token: downloadToken,
    });
    return `https://firebasestorage.googleapis.com/v0/b/${bucketName}/o/${encodedObjectPath}?${params.toString()}`;
}
