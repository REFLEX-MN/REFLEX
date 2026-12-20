package mn.reflex.core.data.backend

import io.mockk.every
import io.mockk.mockk
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.runTest
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import mn.reflex.core.domain.model.CampaignLinkType
import mn.reflex.core.domain.model.ProductSize
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class CatalogProductsApiClientTest {

    @Test
    fun `fetch products categories product and search use iOS public catalog endpoints`() = runTest {
        val backendEnvironment = mockk<BackendEnvironment>()
        val requestedUrls = mutableListOf<String>()
        val acceptHeaders = mutableListOf<String?>()
        val httpClient = OkHttpClient.Builder()
            .addInterceptor { chain ->
                requestedUrls += chain.request().url.encodedPath + querySuffix(chain.request().url.encodedQuery)
                acceptHeaders += chain.request().header("Accept")
                val body = when (chain.request().url.encodedPath) {
                    "/api/v1/catalog/categories" -> categoriesPayloadJson
                    "/api/v1/catalog/campaigns" -> campaignsPayloadJson
                    "/api/v1/catalog/products/product-one" -> productPayloadJson("product-one")
                    else -> productsPayloadJson
                }
                Response.Builder()
                    .request(chain.request())
                    .protocol(Protocol.HTTP_1_1)
                    .code(200)
                    .message("OK")
                    .body(body.toResponseBody("application/json".toMediaType()))
                    .build()
            }
            .build()

        every { backendEnvironment.baseUrl } returns "https://example.com/api"

        val client = CatalogProductsApiClient(
            httpClient = httpClient,
            backendEnvironment = backendEnvironment,
            ioDispatcher = StandardTestDispatcher(testScheduler)
        )

        val products = client.fetchProducts()
        val categories = client.fetchCategories()
        val campaigns = client.fetchCampaigns()
        val product = client.fetchProduct("product-one")
        val searchResults = client.searchProducts("dress")

        assertEquals(
            listOf(
                "/api/v1/catalog/products?limit=500",
                "/api/v1/catalog/categories",
                "/api/v1/catalog/campaigns",
                "/api/v1/catalog/products/product-one",
                "/api/v1/search?q=dress"
            ),
            requestedUrls
        )
        assertEquals(List(5) { "application/json" }, acceptHeaders)
        assertEquals(listOf("product-one"), products.map { it.id })
        assertEquals(1704067200000L, products.single().createdAt)
        assertEquals(2, products.single().stock?.get(ProductSize.M))
        assertFalse(products.single().hasDiscount)
        assertEquals(listOf("dresses"), categories.map { it.id })
        assertEquals("hero-sale", campaigns.single().id)
        assertEquals("ҮЗЭХ", campaigns.single().ctaText)
        assertEquals(CampaignLinkType.EXTERNAL, campaigns.single().linkType)
        assertEquals("product-one", product.id)
        assertTrue(searchResults.single().hasDiscount.not())
    }

    @Test
    fun `shop stats, sale end and write time are optional`() = runTest {
        val payload = """[
          {"id":"new","name":"New","price":100000,"salePrice":80000,"soldCount":340,"ratingAvg":4.8,"ratingCount":126,
           "saleEndsAt":"2030-01-01T00:00:00.000Z","updatedAt":"2026-11-13T00:00:00.000Z"},
          {"id":"old","name":"Old","price":100000,"salePrice":80000}
        ]"""
        val client = CatalogProductsApiClient(
            httpClient = OkHttpClient.Builder().addInterceptor { chain ->
                Response.Builder().request(chain.request()).protocol(Protocol.HTTP_1_1).code(200).message("OK")
                    .body(payload.toResponseBody("application/json".toMediaType())).build()
            }.build(),
            backendEnvironment = mockk { every { baseUrl } returns "https://example.com/api" },
            ioDispatcher = StandardTestDispatcher(testScheduler)
        )

        val (fresh, old) = client.fetchProducts()

        assertEquals(340, fresh.soldCount)
        assertEquals("★4.8 (126) · 340 зарагдсан", fresh.statsLine)
        assertEquals(1893456000000L, fresh.saleEndsAtMillis)
        assertEquals(1794528000000L, fresh.updatedAtMillis)
        assertTrue(fresh.hasDiscount)
        assertEquals(0, old.soldCount)
        assertEquals(null, old.saleEndsAtMillis)
        assertEquals(null, old.updatedAtMillis)
        assertTrue(old.hasDiscount)
    }

    private fun querySuffix(encodedQuery: String?): String = encodedQuery?.let { "?$it" }.orEmpty()

    private val productsPayloadJson = """
        [
          {
            "id": "product-one",
            "name": "Dress",
            "description": "Main catalog item",
            "price": 120000,
            "salePrice": 0,
            "images": [
              {
                "url": "https://cdn.example.invalid/product.jpg",
                "thumbnailUrl": "https://cdn.example.invalid/product-thumb.jpg",
                "sortOrder": 0
              }
            ],
            "sizes": ["M"],
            "stock": {"M": 2},
            "featured": true,
            "isNewArrival": false,
            "status": "active",
            "createdAt": "2024-01-01T00:00:00.000Z",
            "updatedAt": "2024-01-02T00:00:00.000Z"
          }
        ]
    """.trimIndent()

    private fun productPayloadJson(id: String) = """
        {
          "id": "$id",
          "name": "Dress",
          "description": "Single catalog item",
          "price": 120000,
          "salePrice": 0,
          "images": [],
          "sizes": ["M"],
          "stock": {"M": 1},
          "featured": true,
          "isNewArrival": false,
          "status": "active",
          "createdAt": "2024-01-01T00:00:00.000Z",
          "updatedAt": "2024-01-02T00:00:00.000Z"
        }
    """.trimIndent()

    private val categoriesPayloadJson = """
        [
          {
            "id": "dresses",
            "name": "ДААШИНЗ",
            "icon": "tshirt",
            "imageUrl": "https://cdn.example.invalid/dresses.jpg",
            "sortOrder": 3
          }
        ]
    """.trimIndent()

    private val campaignsPayloadJson = """
        [
          {
            "id": "hero-sale",
            "title": "Sale",
            "subtitle": "Public catalog campaign",
            "imageUrl": "",
            "videoUrl": null,
            "ctaText": null,
            "linkType": "url",
            "linkId": null,
            "externalUrl": "https://reflex.example/sale",
            "isActive": true,
            "sortOrder": 2
          }
        ]
    """.trimIndent()
}
