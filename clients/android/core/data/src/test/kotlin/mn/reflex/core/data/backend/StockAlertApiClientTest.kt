package mn.reflex.core.data.backend

import com.google.android.gms.tasks.Tasks
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.auth.FirebaseUser
import com.google.firebase.auth.GetTokenResult
import io.mockk.every
import io.mockk.mockk
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.runTest
import mn.reflex.core.domain.model.ProductSize
import mn.reflex.core.domain.model.StockAlertStatus
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class StockAlertApiClientTest {

    @Test
    fun `fetch alerts decodes new status fields defensively`() = runTest {
        // One triggered alert, one legacy alert without the new fields, one
        // triggered alert with a garbage timestamp, one unknown size (dropped).
        val body = """
            [
              {"productId":"boot","size":"L","status":"triggered","triggeredAt":"2026-09-01T10:00:00.000Z"},
              {"productId":"sneaker","size":"M"},
              {"productId":"cap","size":"ONE","status":"triggered","triggeredAt":"not-a-date"},
              {"productId":"mystery","size":"XXXXXXL","status":"active"}
            ]
        """.trimIndent()
        val client = clientReturning(body, StandardTestDispatcher(testScheduler))

        val alerts = client.fetchAlerts()

        assertEquals(3, alerts.size)

        val triggered = alerts.first { it.productId == "boot" }
        assertEquals(StockAlertStatus.TRIGGERED, triggered.status)
        assertEquals(ProductSize.L, triggered.size)
        assertEquals(1_788_256_800_000L, triggered.triggeredAtMillis)

        // Missing status decodes as an armed alert (backward compat).
        val legacy = alerts.first { it.productId == "sneaker" }
        assertEquals(StockAlertStatus.ACTIVE, legacy.status)
        assertNull(legacy.triggeredAtMillis)

        // Unparseable triggeredAt degrades to null instead of failing the list.
        val garbageTimestamp = alerts.first { it.productId == "cap" }
        assertEquals(StockAlertStatus.TRIGGERED, garbageTimestamp.status)
        assertNull(garbageTimestamp.triggeredAtMillis)
    }

    private fun clientReturning(
        responseBody: String,
        ioDispatcher: kotlinx.coroutines.CoroutineDispatcher
    ): StockAlertApiClient {
        val auth = mockk<FirebaseAuth>()
        val user = mockk<FirebaseUser>()
        val tokenResult = mockk<GetTokenResult> { every { token } returns "token" }
        every { auth.currentUser } returns user
        every { user.getIdToken(any()) } returns Tasks.forResult(tokenResult)

        val backendEnvironment = mockk<BackendEnvironment> {
            every { baseUrl } returns "https://example.com/api"
        }
        val httpClient = OkHttpClient.Builder()
            .addInterceptor { chain ->
                Response.Builder()
                    .request(chain.request())
                    .protocol(Protocol.HTTP_1_1)
                    .code(200)
                    .message("OK")
                    .body(responseBody.toResponseBody("application/json".toMediaType()))
                    .build()
            }
            .build()

        return StockAlertApiClient(
            auth = auth,
            httpClient = httpClient,
            backendEnvironment = backendEnvironment,
            ioDispatcher = ioDispatcher
        )
    }
}
