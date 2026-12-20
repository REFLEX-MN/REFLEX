package mn.reflex.core.network.firebase

import com.google.firebase.firestore.FirebaseFirestore
import io.mockk.mockk
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.runTest
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class FirestoreDeliveryMetadataDataSourceTest {

    @Test
    fun `boxfox metadata uses same backend path as iOS`() = runTest {
        val requestedPaths = mutableListOf<String>()
        val acceptHeaders = mutableListOf<String?>()
        val httpClient = OkHttpClient.Builder()
            .addInterceptor { chain ->
                val request = chain.request()
                requestedPaths += request.url.encodedPath
                acceptHeaders += request.header("Accept")

                Response.Builder()
                    .request(request)
                    .protocol(Protocol.HTTP_1_1)
                    .code(200)
                    .message("OK")
                    .body(metadataJson.toResponseBody("application/json".toMediaType()))
                    .build()
            }
            .build()
        val dataSource = FirestoreDeliveryMetadataDataSource(
            firestore = mockk<FirebaseFirestore>(),
            httpClient = httpClient,
            ioDispatcher = StandardTestDispatcher(testScheduler)
        )

        val metadata = dataSource.getBoxfoxGeoMetadata()

        assertTrue(requestedPaths.single().endsWith("/v1/delivery/metadata/boxfox"))
        assertEquals(listOf("application/json"), acceptHeaders)
        assertEquals(listOf("Баянгол"), metadata.districts.map { it.name })
        assertEquals(listOf("1-р хороо"), metadata.horoos.map { it.name })
        assertEquals(3, metadata.horoos.single().duuregId)
    }

    private val metadataJson = """
        {
          "duuregList": [
            {
              "id": 3,
              "code": "00001",
              "name": "Баянгол"
            }
          ],
          "horooList": [
            {
              "id": 8,
              "code": "00008",
              "name": "1-р хороо",
              "duuregId": 3
            }
          ]
        }
    """.trimIndent()
}
