package mn.reflex.core.domain.model

import java.text.NumberFormat
import java.util.Locale
import java.util.UUID

data class Product(
    val id: String = UUID.randomUUID().toString(),
    val name: String,
    val description: String,
    val price: Long,                    // Price in MNT (Tugrik), stored as Long for precision
    val salePrice: Long? = null,        // Sale price if on discount
    val images: List<ProductImage> = emptyList(),
    val videoUrl: String? = null,
    val colors: List<String> = emptyList(),
    val sizes: List<ProductSize> = emptyList(),
    val stock: Map<ProductSize, Int>? = null,
    val isFeatured: Boolean = false,
    val isNewArrival: Boolean = false,
    val categoryId: String? = null,
    val externalUrl: String? = null,    // Facebook post URL or other external link
    val preorder: ProductPreorder? = null,
    val ratingAvg: Double? = null,      // Approved-review average, null when unrated
    val ratingCount: Int = 0,           // Approved-review count, 0 when unrated
    val soldCount: Int = 0,             // Units in paid, uncancelled orders; 0 when the backend omits it
    val saleEndsAtMillis: Long? = null, // Flash-sale end; null = the sale has no end time
    // Backend write time. Every price, stock, sale or rating write stamps it, so
    // between two copies of one product the newer one is current. null for
    // sources without it (Algolia hits, older caches).
    val updatedAtMillis: Long? = null,
    val createdAt: Long = System.currentTimeMillis()
) {
    /**
     * Display price formatted with Tugrik symbol
     */
    val displayPrice: String
        get() = price.formatAsMoney()

    /** Sale price formatted, only while the product is on sale. */
    val displaySalePrice: String?
        get() = salePrice?.takeIf { hasDiscount }?.formatAsMoney()

    /**
     * The one sale rule for every product source (catalog, home, cache, cart,
     * Algolia hits): a sale price above 0 and below [price], and no
     * [saleEndsAtMillis] at or before [nowMillis]. A cached or stale copy can
     * still carry [salePrice] after the end; that sale is over.
     */
    fun isOnSale(nowMillis: Long = System.currentTimeMillis()): Boolean {
        val sale = salePrice ?: return false
        if (sale <= 0 || sale >= price) return false
        return saleEndsAtMillis?.let { it > nowMillis } ?: true
    }

    /** [isOnSale] right now; drives badges, sale prices, filters and cart prices. */
    val hasDiscount: Boolean
        get() = isOnSale()

    val effectivePrice: Long
        get() = salePrice.takeIf { hasDiscount } ?: price

    /** The sale end while the sale is still on; drives the flash-sale rail and timer. */
    fun flashSaleEndMillis(nowMillis: Long = System.currentTimeMillis()): Long? =
        saleEndsAtMillis?.takeIf { isOnSale(nowMillis) }

    val discountPercentage: Int?
        get() {
            val sale = salePrice?.takeIf { hasDiscount } ?: return null
            return (((price - sale).toDouble() / price.toDouble()) * 100).toInt()
        }

    /** "4.8" when the product has approved reviews, else null. */
    val displayRating: String?
        get() = ratingAvg?.takeIf { it > 0 && ratingCount > 0 }?.let { String.format(Locale.US, "%.1f", it) }

    /** "★4.8 (126) · 340 зарагдсан"; each part only when above zero, null when both are. */
    val statsLine: String?
        get() = listOfNotNull(
            displayRating?.let { "★$it ($ratingCount)" },
            soldCount.takeIf { it > 0 }?.let { "$it зарагдсан" }
        ).takeIf { it.isNotEmpty() }?.joinToString(" · ")

    val totalStock: Int
        get() = stock.orEmpty().values.sumOf { it.coerceAtLeast(0) }

    /**
     * Get primary image
     */
    val primaryImage: ProductImage?
        get() = images.filterNot { it.isVideo }.minByOrNull { it.sortOrder } ?: images.minByOrNull { it.sortOrder }

    val mediaItems: List<ProductImage>
        get() = images.sortedBy { it.sortOrder }

    fun mediaItemsFor(color: String?): List<ProductImage> {
        val selectedColor = color.normalizedColorKey()
        if (selectedColor.isBlank()) return mediaItems

        val matchingImages = images
            .filter { !it.isVideo && it.color.normalizedColorKey() == selectedColor }
        if (matchingImages.isEmpty()) return mediaItems

        val videos = images.filter { it.isVideo }
        return (matchingImages + videos).sortedBy { it.sortOrder }
    }

    /**
     * Generate variants from sizes
     */
    val variants: List<ProductVariant>
        get() = sizes.mapIndexed { index, size ->
            ProductVariant(
                id = UUID.nameUUIDFromBytes("$id-${size.rawValue}-$index".encodeToByteArray()).toString(),
                size = size,
                color = null,
                stockCount = (stock?.get(size) ?: 0).coerceAtLeast(0),
                sku = "$id-${size.rawValue}"
            )
        }

    companion object {
        /**
         * Sample products for development/testing
         */
        val samples: List<Product> = listOf(
            Product(
                name = "Үдэшлэгийн платье",
                description = "Гоёмсог үдэшлэгийн платье, гялалзсан чимэглэлтэй",
                price = 289000,
                salePrice = 199000,
                images = listOf(
                    ProductImage(url = "https://images.unsplash.com/photo-1595777457583-95e059d581b8?w=600&q=80"),
                    ProductImage(url = "https://images.unsplash.com/photo-1566174053879-31528523f8ae?w=600&q=80", sortOrder = 1)
                ),
                sizes = listOf(ProductSize.S, ProductSize.M, ProductSize.L),
                isFeatured = true,
                isNewArrival = true
            ),
            Product(
                name = "Арьсан хүрэм",
                description = "Жинхэнэ арьсан материалтай загварлаг хүрэм",
                price = 450000,
                images = listOf(
                    ProductImage(url = "https://images.unsplash.com/photo-1551028719-00167b16eac5?w=600&q=80"),
                    ProductImage(url = "https://images.unsplash.com/photo-1559551409-dadc959f76b8?w=600&q=80", sortOrder = 1)
                ),
                sizes = listOf(ProductSize.M, ProductSize.L, ProductSize.XL),
                isFeatured = true
            ),
            Product(
                name = "Ноосон цамц",
                description = "Зөөлөн ноосон цамц, өвлийн улиралд тохиромжтой",
                price = 135000,
                salePrice = 89000,
                images = listOf(
                    ProductImage(url = "https://images.unsplash.com/photo-1434389677669-e08b4cac3105?w=600&q=80")
                ),
                sizes = listOf(ProductSize.XS, ProductSize.S, ProductSize.M),
                isNewArrival = true
            )
        )
    }
}

/**
 * The current copy of one product: the newer [Product.updatedAtMillis] wins and
 * [catalog] wins ties (a missing time counts as oldest). Home and catalog
 * refresh on different schedules, so neither source is always newer.
 */
fun newerProduct(other: Product, catalog: Product): Product =
    if ((other.updatedAtMillis ?: Long.MIN_VALUE) > (catalog.updatedAtMillis ?: Long.MIN_VALUE)) other else catalog

/**
 * Drops repeated products. Each id keeps its first position in this list
 * (curated order) but shows its current copy: the newest among this list's
 * copies and the [catalog] copy (see [newerProduct]).
 */
fun List<Product>.uniquedWithCatalog(catalog: List<Product>): List<Product> {
    val current = LinkedHashMap<String, Product>()
    for (product in this) current[product.id] = current[product.id]?.let { newerProduct(product, it) } ?: product
    for (product in catalog) current[product.id] = current[product.id]?.let { newerProduct(it, product) } ?: product
    val seen = HashSet<String>()
    return mapNotNull { product -> if (seen.add(product.id)) current[product.id] else null }
}

data class ProductImage(
    val id: String = UUID.randomUUID().toString(),
    val url: String,
    val thumbnailUrl: String? = null,
    val color: String? = null,
    val isVideo: Boolean = false,
    val sortOrder: Int = 0
)

data class ProductVariant(
    val id: String = UUID.randomUUID().toString(),
    val size: ProductSize,
    val color: String? = null,
    val stockCount: Int,
    val sku: String
) {
    val isInStock: Boolean
        get() = stockCount > 0

    val isLowStock: Boolean
        get() = stockCount in 1..3
}

enum class ProductSize(val rawValue: String) {
    ONE("ONE"),
    XS("XS"),
    S("S"),
    M("M"),
    L("L"),
    XL("XL"),
    XXL("XXL"),
    XXXL("XXXL"),
    XXXXL("XXXXL"),
    SIZE_28("28"),
    SIZE_30("30"),
    SIZE_32("32"),
    SIZE_34("34"),
    SIZE_35("35"),
    SIZE_36("36"),
    SIZE_37("37"),
    SIZE_38("38"),
    SIZE_39("39"),
    SIZE_40("40"),
    SIZE_41("41"),
    SIZE_42("42"),
    SIZE_43("43"),
    SIZE_44("44"),
    SIZE_45("45"),
    SIZE_46("46");

    val displayName: String
        get() = rawValue

    val isApparelSize: Boolean
        get() = this in setOf(XS, S, M, L, XL, XXL, XXXL, XXXXL)

    val isShoeSize: Boolean
        get() = this in setOf(SIZE_35, SIZE_36, SIZE_37, SIZE_38, SIZE_39, SIZE_40, SIZE_41, SIZE_42, SIZE_43, SIZE_44, SIZE_45, SIZE_46)

    val isWaistSize: Boolean
        get() = this in setOf(SIZE_28, SIZE_30, SIZE_32, SIZE_34)

    companion object {
        fun fromRaw(value: String?): ProductSize? {
            val normalized = value?.trim()?.uppercase() ?: return null
            return entries.firstOrNull { it.rawValue.uppercase() == normalized }
        }

        fun visibleFilterSizes(products: List<Product>): List<ProductSize> {
            val present = products.flatMap { it.sizes }.toSet()
            return entries.filter { it in present }
        }
    }
}

/**
 * Format Long as Mongolian Tugrik currency
 */
fun Long.formatAsMoney(): String {
    val formatter = NumberFormat.getNumberInstance(Locale.US)
    return "${formatter.format(this)}₮"
}

private fun String?.normalizedColorKey(): String {
    return this?.trim()?.lowercase(Locale.ROOT).orEmpty()
}
