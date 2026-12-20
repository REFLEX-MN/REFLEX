package mn.reflex.core.data.local

import android.content.Context
import io.mockk.every
import io.mockk.mockk
import java.io.File
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicReference
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.test.runTest
import mn.reflex.core.domain.model.HomeCampaign
import mn.reflex.core.domain.model.HomeCatalog
import mn.reflex.core.domain.model.HomeTakeover
import mn.reflex.core.domain.model.Product
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class CatalogDiskCacheTest {
    @get:Rule
    val temporaryFolder = TemporaryFolder()

    @Test
    fun `product conversion and encoding run on the IO dispatcher`() = runTest {
        val conversionThread = AtomicReference<String>()
        val product = Product(id = "one", name = "One", description = "", price = 10000L)
        val products = object : AbstractList<Product>() {
            override val size = 1

            override fun get(index: Int): Product {
                conversionThread.set(Thread.currentThread().name)
                return product
            }
        }
        val context = mockk<Context>()
        every { context.cacheDir } returns temporaryFolder.root

        Executors.newSingleThreadExecutor { runnable ->
            Thread(runnable, "catalog-cache-io")
        }.asCoroutineDispatcher().use { dispatcher ->
            val cache = CatalogDiskCache(context, dispatcher)
            cache.saveProducts(products)

            assertEquals("catalog-cache-io", conversionThread.get())
            assertEquals(listOf(product), cache.loadProducts(60000)?.value)
        }
    }

    @Test
    fun `home cache round trips and rejects expired data`() = runTest {
        val context = mockk<Context>()
        every { context.cacheDir } returns temporaryFolder.root

        Executors.newSingleThreadExecutor().asCoroutineDispatcher().use { dispatcher ->
            val cache = CatalogDiskCache(context, dispatcher)
            val catalog = HomeCatalog(
                featuredProducts = listOf(
                    Product(
                        id = "with-video",
                        name = "With video",
                        description = "",
                        price = 120000L,
                        videoUrl = "https://cdn.example.invalid/product.mp4"
                    )
                ),
                campaign = HomeCampaign(
                    title = "RETRO RUNNERS",
                    kicker = "Намар 2026",
                    imageUrl = "https://cdn.example.invalid/campaign.jpg",
                    videoUrl = "https://cdn.example.invalid/campaign.mp4",
                    deepLink = "https://shop.example.invalid/category/shoes"
                ),
                takeover = HomeTakeover(
                    title = "MIDNIGHT DROP",
                    imageUrl = "https://cdn.example.invalid/takeover.jpg",
                    videoUrl = "https://cdn.example.invalid/takeover.mp4",
                    endsAtMillis = 1789495200000L
                )
            )
            val savedAt = System.currentTimeMillis()
            cache.saveHomeCatalog(catalog, savedAt)

            assertEquals(CatalogDiskCache.CacheEntry(catalog, savedAt), cache.loadHomeCatalog(60000))
            cache.saveHomeCatalog(catalog, savedAt - 120000)
            assertNull(cache.loadHomeCatalog(60000))
        }
    }

    @Test
    fun `home cache entries written before video support still parse`() = runTest {
        val context = mockk<Context>()
        every { context.cacheDir } returns temporaryFolder.root

        // A pre-video cache file: no videoUrl anywhere; blank product videoUrl
        // from an even older normalization bug must collapse to null.
        File(temporaryFolder.root, "reflex-catalog-home.v1.json").writeText(
            """
            {
              "savedAtMillis": ${System.currentTimeMillis()},
              "catalog": {
                "featuredProducts": [
                  {
                    "id": "legacy",
                    "name": "Legacy",
                    "description": "",
                    "price": 99000,
                    "videoUrl": "  "
                  }
                ],
                "campaign": {
                  "title": "OLD COVER",
                  "imageUrl": "https://cdn.example.invalid/old.jpg"
                },
                "takeover": {
                  "title": "OLD DROP",
                  "imageUrl": "https://cdn.example.invalid/old-takeover.jpg"
                }
              }
            }
            """.trimIndent()
        )

        Executors.newSingleThreadExecutor().asCoroutineDispatcher().use { dispatcher ->
            val cache = CatalogDiskCache(context, dispatcher)
            val loaded = requireNotNull(cache.loadHomeCatalog(60000)).value

            assertNull(loaded.featuredProducts.single().videoUrl)
            assertEquals("OLD COVER", requireNotNull(loaded.campaign).title)
            assertNull(loaded.campaign?.videoUrl)
            assertEquals("OLD DROP", requireNotNull(loaded.takeover).title)
            assertNull(loaded.takeover?.videoUrl)
        }
    }
}
