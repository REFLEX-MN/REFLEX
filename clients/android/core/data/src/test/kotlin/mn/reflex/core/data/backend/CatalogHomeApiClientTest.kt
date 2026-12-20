package mn.reflex.core.data.backend

import io.mockk.every
import io.mockk.mockk
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.runTest
import mn.reflex.core.domain.model.CampaignLinkType
import mn.reflex.core.domain.model.Category
import mn.reflex.core.domain.model.FeaturedLinkMode
import mn.reflex.core.domain.model.HomeSectionLayoutSetting
import mn.reflex.core.domain.model.HomeSectionLinkMode
import mn.reflex.core.domain.model.ProductSize
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class CatalogHomeApiClientTest {

    @Test
    fun `fetch home catalog decodes iOS public home payload shape`() = runTest {
        val backendEnvironment = mockk<BackendEnvironment>()
        val requestedPaths = mutableListOf<String>()
        val acceptHeaders = mutableListOf<String?>()
        val httpClient = OkHttpClient.Builder()
            .addInterceptor { chain ->
                requestedPaths += chain.request().url.encodedPath
                acceptHeaders += chain.request().header("Accept")
                Response.Builder()
                    .request(chain.request())
                    .protocol(Protocol.HTTP_1_1)
                    .code(200)
                    .message("OK")
                    .body(homePayloadJson.toResponseBody("application/json".toMediaType()))
                    .build()
            }
            .build()

        every { backendEnvironment.baseUrl } returns "https://example.com/api"

        val client = CatalogHomeApiClient(
            httpClient = httpClient,
            backendEnvironment = backendEnvironment,
            ioDispatcher = StandardTestDispatcher(testScheduler)
        )

        val catalog = client.fetchHomeCatalog()

        assertEquals(listOf("/api/v1/catalog/home"), requestedPaths)
        assertEquals(listOf("application/json"), acceptHeaders)
        assertEquals(listOf("hero-1"), catalog.campaigns.map { it.id })
        assertEquals("", catalog.campaigns.first().imageUrl)
        assertEquals(CampaignLinkType.EXTERNAL, catalog.campaigns.first().linkType)
        assertEquals("https://example.com/promo", catalog.campaigns.first().externalUrl)
        assertEquals("featured-zero", catalog.featuredProducts.single().id)
        assertFalse(catalog.featuredProducts.single().hasDiscount)
        assertEquals(3, catalog.featuredProducts.single().stock?.get(ProductSize.M))
        assertNull(catalog.featuredProducts.single().displaySalePrice)
        assertEquals("sale-valid", catalog.saleProducts.single().id)
        assertTrue(catalog.saleProducts.single().hasDiscount)
        assertEquals("section-1", catalog.homeSections.single().id)
        assertEquals(HomeSectionLayoutSetting.SHOWCASE, catalog.homeSections.single().layout)
        assertEquals(HomeSectionLinkMode.CATEGORY, catalog.homeSections.single().linkMode)
        assertEquals("section-product", catalog.homeSections.single().products.single().id)
        assertEquals("dresses", catalog.categories.single().id)
        assertEquals(FeaturedLinkMode.CUSTOM, catalog.homeSettings.featuredLinkMode)
        assertEquals(Category.ALL_ID, catalog.homeSettings.featuredCustomCategoryId)
        assertEquals("iOS Trend", catalog.homeSettings.featuredHeader)
        assertEquals("settings-section", catalog.homeSettings.homeSections.single().id)
        // v2.1 fields are absent from this payload: both must stay null.
        assertNull(catalog.campaign)
        assertNull(catalog.takeover)
        // videoUrl is absent everywhere in this legacy payload: stays null.
        assertNull(catalog.featuredProducts.single().videoUrl)
        assertNull(catalog.campaigns.first().videoUrl)
    }

    @Test
    fun `campaign and active takeover fields decode with epoch endsAt`() = runTest {
        val catalog = fetchCatalog(
            """
            {
              "campaign": {
                "title": "RETRO RUNNERS",
                "kicker": "Намар 2026",
                "imageUrl": "https://cdn.example.invalid/campaign.jpg",
                "videoUrl": "https://cdn.example.invalid/campaign.mp4",
                "deepLink": "https://shop.example.invalid/category/shoes"
              },
              "takeover": {
                "active": true,
                "title": "MIDNIGHT DROP",
                "subtitle": "Шөнийн цуглуулга",
                "imageUrl": "https://cdn.example.invalid/takeover.jpg",
                "videoUrl": "https://cdn.example.invalid/takeover.mp4",
                "deepLink": "https://shop.example.invalid/product/drop-1",
                "endsAt": 1789671600000
              }
            }
            """.trimIndent()
        )

        val campaign = requireNotNull(catalog.campaign)
        assertEquals("RETRO RUNNERS", campaign.title)
        assertEquals("Намар 2026", campaign.kicker)
        assertEquals("https://cdn.example.invalid/campaign.jpg", campaign.imageUrl)
        assertEquals("https://cdn.example.invalid/campaign.mp4", campaign.videoUrl)
        assertEquals("https://shop.example.invalid/category/shoes", campaign.deepLink)

        val takeover = requireNotNull(catalog.takeover)
        assertEquals("MIDNIGHT DROP", takeover.title)
        assertEquals("Шөнийн цуглуулга", takeover.subtitle)
        assertEquals("https://cdn.example.invalid/takeover.jpg", takeover.imageUrl)
        assertEquals("https://cdn.example.invalid/takeover.mp4", takeover.videoUrl)
        assertEquals(1789671600000L, takeover.endsAtMillis)
    }

    @Test
    fun `blank video urls collapse to null across products campaigns and covers`() = runTest {
        val catalog = fetchCatalog(
            """
            {
              "campaigns": [
                {
                  "id": "hero-1",
                  "title": "Hero",
                  "imageUrl": "https://cdn.example.invalid/hero.jpg",
                  "videoUrl": "  "
                }
              ],
              "featuredProducts": [
                {
                  "id": "blank-video",
                  "name": "Blank video",
                  "price": 120000,
                  "videoUrl": "   "
                },
                {
                  "id": "with-video",
                  "name": "With video",
                  "price": 120000,
                  "videoUrl": "https://cdn.example.invalid/product.mp4"
                }
              ],
              "campaign": {
                "title": "Cover",
                "imageUrl": "https://cdn.example.invalid/cover.jpg",
                "videoUrl": ""
              },
              "takeover": {
                "active": true,
                "title": "DROP",
                "imageUrl": "https://cdn.example.invalid/takeover.jpg",
                "videoUrl": " "
              }
            }
            """.trimIndent()
        )

        assertNull(catalog.campaigns.single().videoUrl)
        assertNull(catalog.featuredProducts.first { it.id == "blank-video" }.videoUrl)
        assertEquals(
            "https://cdn.example.invalid/product.mp4",
            catalog.featuredProducts.first { it.id == "with-video" }.videoUrl
        )
        assertNull(requireNotNull(catalog.campaign).videoUrl)
        assertNull(requireNotNull(catalog.takeover).videoUrl)
    }

    @Test
    fun `takeover accepts ISO endsAt and optional fields stay null`() = runTest {
        val catalog = fetchCatalog(
            """
            {
              "takeover": {
                "active": true,
                "title": "DROP",
                "imageUrl": "https://cdn.example.invalid/takeover.jpg",
                "endsAt": "2026-09-15T18:00:00Z"
              }
            }
            """.trimIndent()
        )

        val takeover = requireNotNull(catalog.takeover)
        assertNull(takeover.subtitle)
        assertNull(takeover.deepLink)
        assertEquals(1789495200000L, takeover.endsAtMillis)
    }

    @Test
    fun `broken campaign and inactive or incomplete takeover collapse to null`() = runTest {
        val catalog = fetchCatalog(
            """
            {
              "campaign": { "title": "  ", "imageUrl": "https://cdn.example.invalid/x.jpg" },
              "takeover": {
                "active": false,
                "title": "DROP",
                "imageUrl": "https://cdn.example.invalid/takeover.jpg"
              }
            }
            """.trimIndent()
        )
        assertNull(catalog.campaign)
        assertNull(catalog.takeover)

        val missingImage = fetchCatalog(
            """
            {
              "campaign": { "title": "Cover" },
              "takeover": { "active": true, "title": "DROP", "endsAt": "not-a-date" }
            }
            """.trimIndent()
        )
        assertNull(missingImage.campaign)
        assertNull(missingImage.takeover)
    }

    private fun kotlinx.coroutines.test.TestScope.buildClient(payload: String): CatalogHomeApiClient {
        val backendEnvironment = mockk<BackendEnvironment>()
        every { backendEnvironment.baseUrl } returns "https://example.com/api"
        val httpClient = OkHttpClient.Builder()
            .addInterceptor { chain ->
                Response.Builder()
                    .request(chain.request())
                    .protocol(Protocol.HTTP_1_1)
                    .code(200)
                    .message("OK")
                    .body(payload.toResponseBody("application/json".toMediaType()))
                    .build()
            }
            .build()
        return CatalogHomeApiClient(
            httpClient = httpClient,
            backendEnvironment = backendEnvironment,
            ioDispatcher = StandardTestDispatcher(testScheduler)
        )
    }

    private suspend fun kotlinx.coroutines.test.TestScope.fetchCatalog(payload: String) =
        buildClient(payload).fetchHomeCatalog()

    private val homePayloadJson = """
        {
          "campaigns": [
            {
              "id": "hero-1",
              "title": "Шинэ улирал",
              "subtitle": "Curated",
              "imageUrl": "",
              "linkType": "url",
              "externalUrl": "https://example.com/promo",
              "sortOrder": 1
            }
          ],
          "featuredProducts": [
            {
              "id": "featured-zero",
              "name": "Zero sale",
              "price": 120000,
              "salePrice": 0,
              "images": [
                {
                  "url": "https://cdn.example.invalid/featured.jpg",
                  "thumbnailUrl": "https://cdn.example.invalid/featured-thumb.jpg",
                  "sortOrder": 0
                }
              ],
              "sizes": ["M"],
              "stock": {"M": 3},
              "featured": true,
              "isNewArrival": false,
              "status": "active"
            }
          ],
          "newArrivals": [
            {
              "id": "new-valid",
              "name": "New valid",
              "price": 99000,
              "images": [],
              "sizes": [],
              "featured": false,
              "isNewArrival": true,
              "status": "active"
            }
          ],
          "saleProducts": [
            {
              "id": "sale-valid",
              "name": "Sale valid",
              "price": 120000,
              "salePrice": 90000,
              "images": [],
              "sizes": [],
              "featured": false,
              "isNewArrival": false,
              "status": "active"
            }
          ],
          "homeSections": [
            {
              "id": "section-1",
              "title": "Admin section",
              "kind": "manual",
              "productIds": ["section-product"],
              "linkMode": "category",
              "linkCategoryId": "dresses",
              "layout": "showcase",
              "isVisible": true,
              "sortOrder": 0,
              "products": [
                {
                  "id": "section-product",
                  "name": "Section product",
                  "price": 88000,
                  "images": [],
                  "sizes": [],
                  "featured": false,
                  "isNewArrival": false,
                  "status": "active"
                }
              ]
            }
          ],
          "categories": [
            {
              "id": "dresses",
              "name": "ДААШИНЗ",
              "icon": "tshirt",
              "imageUrl": "https://cdn.example.invalid/dresses.jpg",
              "sortOrder": 3
            }
          ],
          "homeSettings": {
            "featuredHeader": "iOS Trend",
            "featuredProductIds": ["featured-zero"],
            "featuredLinkMode": "custom_products",
            "featuredCustomCategoryId": null,
            "showFeaturedSection": true,
            "showNewArrivalsSection": true,
            "showSaleSection": true,
            "showRecentlyViewedSection": true,
            "homeSections": [
              {
                "id": "settings-section",
                "title": "Settings section",
                "kind": "manual",
                "productIds": ["section-product"],
                "linkMode": "category",
                "linkCategoryId": "dresses",
                "layout": "horizontal",
                "isVisible": true,
                "sortOrder": 0
              }
            ]
          }
        }
    """.trimIndent()
}
