package mn.reflex.core.domain.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ProductPricingTest {

    @Test
    fun `zero sale price is not treated as a discount`() {
        val product = Product(
            name = "Invalid Sale",
            description = "",
            price = 120_000,
            salePrice = 0
        )

        assertFalse(product.hasDiscount)
        assertNull(product.displaySalePrice)
        assertNull(product.discountPercentage)
        assertEquals(120_000, product.effectivePrice)
    }

    @Test
    fun `positive sale price below price is treated as a discount`() {
        val product = Product(
            name = "Valid Sale",
            description = "",
            price = 120_000,
            salePrice = 90_000
        )

        assertTrue(product.hasDiscount)
        assertEquals("90,000₮", product.displaySalePrice)
        assertEquals(25, product.discountPercentage)
        assertEquals(90_000, product.effectivePrice)
    }

    @Test
    fun `exact percentage avoids floating point subtraction truncation`() {
        assertEquals(21, Product(name = "Dress", description = "", price = 100_000, salePrice = 79_000).discountPercentage)
    }

    @Test
    fun `media items can be filtered by selected color`() {
        val product = Product(
            name = "Color Product",
            description = "",
            price = 120_000,
            images = listOf(
                ProductImage(url = "https://example.com/black.jpg", color = "Black", sortOrder = 0),
                ProductImage(url = "https://example.com/red.jpg", color = "Red", sortOrder = 1),
                ProductImage(url = "https://example.com/video.mp4", isVideo = true, sortOrder = 2)
            )
        )

        assertEquals(
            listOf("https://example.com/red.jpg", "https://example.com/video.mp4"),
            product.mediaItemsFor("red").map { it.url }
        )
        assertEquals(product.mediaItems.map { it.url }, product.mediaItemsFor("Blue").map { it.url })
    }

    @Test
    fun `variant ids are stable across reads like iOS`() {
        val product = Product(
            id = "product-1",
            name = "Sized Product",
            description = "",
            price = 120_000,
            sizes = listOf(ProductSize.S, ProductSize.M, ProductSize.L)
        )

        val firstRead = product.variants.map { it.id }
        val secondRead = product.variants.map { it.id }

        assertEquals(firstRead, secondRead)
        assertEquals(firstRead.size, firstRead.distinct().size)
    }

    private val now = 1_800_000_000_000L
    private fun sale(endsAt: Long?) = Product(name = "Sale", description = "", price = 120_000, salePrice = 90_000, saleEndsAtMillis = endsAt)

    @Test
    fun `a past sale end means no sale anywhere`() {
        val ended = sale(endsAt = 1_000L) // long past in real time too
        assertFalse(ended.isOnSale(now))
        assertFalse(ended.hasDiscount)
        assertNull(ended.displaySalePrice)
        assertNull(ended.discountPercentage)
        assertEquals(120_000, ended.effectivePrice)
        assertNull(ended.flashSaleEndMillis(now))
    }

    @Test
    fun `a future sale end keeps the sale and drives the flash timer`() {
        val running = sale(endsAt = now + 60_000)
        assertTrue(running.isOnSale(now))
        assertEquals(now + 60_000, running.flashSaleEndMillis(now))
        assertFalse(running.isOnSale(now + 60_000)) // ends exactly at saleEndsAt
    }

    @Test
    fun `no sale end is a normal sale with no flash timer`() {
        val plain = sale(endsAt = null)
        assertTrue(plain.isOnSale(now))
        assertNull(plain.flashSaleEndMillis(now))
    }

    @Test
    fun `stats line hides each part at zero`() {
        val base = Product(name = "P", description = "", price = 1)
        assertNull(base.statsLine)
        assertEquals("★4.8 (126) · 340 зарагдсан", base.copy(ratingAvg = 4.8, ratingCount = 126, soldCount = 340).statsLine)
        assertEquals("340 зарагдсан", base.copy(soldCount = 340).statsLine)
        assertEquals("★4.0 (3)", base.copy(ratingAvg = 4.0, ratingCount = 3).statsLine)
    }

    private fun copy(id: String, name: String, updatedAt: Long?) =
        Product(id = id, name = name, description = "", price = 1, updatedAtMillis = updatedAt)

    @Test
    fun `merge keeps the curated order and shows the newer copy`() {
        val curated = listOf(copy("b", "home-b", 200), copy("a", "home-a", 100))
        val catalog = listOf(copy("a", "catalog-a", 150), copy("b", "catalog-b", 150), copy("c", "catalog-c", null))

        val merged = (curated + catalog).uniquedWithCatalog(catalog)

        assertEquals(listOf("b", "a", "c"), merged.map { it.id })
        assertEquals(listOf("home-b", "catalog-a", "catalog-c"), merged.map { it.name })
    }

    @Test
    fun `merge ties go to the catalog and a missing time counts as oldest`() {
        val tie = listOf(copy("a", "home", 100)).uniquedWithCatalog(listOf(copy("a", "catalog", 100)))
        assertEquals("catalog", tie.single().name)

        val homeWithoutTime = listOf(copy("a", "home", null)).uniquedWithCatalog(listOf(copy("a", "catalog", 1)))
        assertEquals("catalog", homeWithoutTime.single().name)

        val catalogWithoutTime = listOf(copy("a", "home", 1)).uniquedWithCatalog(listOf(copy("a", "catalog", null)))
        assertEquals("home", catalogWithoutTime.single().name)

        val neither = listOf(copy("a", "home", null)).uniquedWithCatalog(listOf(copy("a", "catalog", null)))
        assertEquals("catalog", neither.single().name)
    }
}
