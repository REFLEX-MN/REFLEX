package mn.reflex.core.network.algolia

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.runTest
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import okio.Buffer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class AlgoliaDataSourceTest {

    @Test
    fun `search fetches config and maps Algolia hits`() = runTest {
        val requestedPaths = mutableListOf<String>()
        val requestedHosts = mutableListOf<String>()
        val algoliaHeaders = mutableMapOf<String, String?>()
        val algoliaBodies = mutableListOf<String>()
        val httpClient = OkHttpClient.Builder()
            .addInterceptor { chain ->
                val request = chain.request()
                requestedPaths += request.url.encodedPath
                requestedHosts += request.url.host

                val body = if (request.url.encodedPath.endsWith("/v1/search/config")) {
                    searchConfigJson
                } else {
                    algoliaHeaders["appId"] = request.header("X-Algolia-Application-Id")
                    algoliaHeaders["apiKey"] = request.header("X-Algolia-API-Key")
                    val buffer = Buffer()
                    request.body?.writeTo(buffer)
                    algoliaBodies += buffer.readUtf8()
                    algoliaResponseJson
                }

                Response.Builder()
                    .request(request)
                    .protocol(Protocol.HTTP_1_1)
                    .code(200)
                    .message("OK")
                    .body(body.toResponseBody("application/json".toMediaType()))
                    .build()
            }
            .build()
        val dataSource = AlgoliaDataSource(
            httpClient = httpClient,
            ioDispatcher = StandardTestDispatcher(testScheduler)
        )

        val products = dataSource.search("dress")

        assertTrue(requestedPaths.first().endsWith("/v1/search/config"))
        assertEquals("appa-dsn.algolia.net", requestedHosts.last())
        assertEquals("APPA", algoliaHeaders["appId"])
        assertEquals("KEY_A", algoliaHeaders["apiKey"])
        assertTrue(algoliaBodies.single().contains("\"query\":\"dress\""))
        assertEquals(listOf("product-one"), products.map { it.id })
        assertEquals("Dress", products.single().name)
        assertEquals(120000L, products.single().price)
        assertEquals(99000L, products.single().salePrice)
        assertEquals("https://cdn.example.invalid/product.jpg", products.single().primaryImage?.url)
        assertEquals("https://cdn.example.invalid/product-thumb.jpg", products.single().primaryImage?.thumbnailUrl)
        assertTrue(products.single().isNewArrival)
        assertFalse(products.any { it.id == "inactive-product" })
    }

    private val searchConfigJson = """
        {
          "appId": "APPA",
          "searchApiKey": "KEY_A",
          "indexName": "products"
        }
    """.trimIndent()

    private val algoliaResponseJson = """
        {
          "hits": [
            {
              "objectID": "product-one",
              "name": "Dress",
              "description": "Main catalog item",
              "price": 120000,
              "salePrice": 99000,
              "images": [
                {
                  "url": "https://cdn.example.invalid/product.jpg",
                  "thumbnailUrl": "https://cdn.example.invalid/product-thumb.jpg",
                  "sortOrder": 0
                }
              ],
              "sizes": ["M"],
              "featured": true,
              "isNew": true,
              "active": true,
              "categoryId": "dresses"
            },
            {
              "objectID": "inactive-product",
              "name": "Inactive",
              "description": "",
              "price": 1,
              "images": [],
              "sizes": [],
              "active": false
            }
          ],
          "nbHits": 2,
          "page": 0,
          "nbPages": 1,
          "hitsPerPage": 50,
          "processingTimeMS": 1,
          "query": "dress"
        }
    """.trimIndent()
}
