package mn.reflex.core.data.backend

import com.google.android.gms.tasks.Tasks
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.auth.FirebaseUser
import com.google.firebase.auth.GetTokenResult
import io.mockk.every
import io.mockk.mockk
import io.mockk.verify
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.runTest
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.Assert.assertEquals
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class CustomerOrderApiClientTest {

    @Test
    fun `hide order retries once with refreshed token after unauthorized response`() = runTest {
        val auth = mockk<FirebaseAuth>()
        val user = mockk<FirebaseUser>()
        val backendEnvironment = mockk<BackendEnvironment>()
        val requestCount = AtomicInteger(0)
        val authorizationHeaders = mutableListOf<String?>()
        val httpClient = OkHttpClient.Builder()
            .addInterceptor { chain ->
                authorizationHeaders += chain.request().header("Authorization")
                val responseCode = if (requestCount.getAndIncrement() == 0) 401 else 200
                val responseBody = if (responseCode == 401) {
                    """{"error":"expired","code":"unauthorized"}"""
                } else {
                    """{"ok":true}"""
                }

                Response.Builder()
                    .request(chain.request())
                    .protocol(Protocol.HTTP_1_1)
                    .code(responseCode)
                    .message(if (responseCode == 200) "OK" else "Unauthorized")
                    .body(responseBody.toResponseBody("application/json".toMediaType()))
                    .build()
            }
            .build()

        every { backendEnvironment.baseUrl } returns "https://example.com"
        every { auth.currentUser } returns user
        every { user.getIdToken(false) } returns Tasks.forResult(tokenResult("cached-token"))
        every { user.getIdToken(true) } returns Tasks.forResult(tokenResult("fresh-token"))

        val client = CustomerOrderApiClient(
            auth = auth,
            httpClient = httpClient,
            backendEnvironment = backendEnvironment,
            ioDispatcher = StandardTestDispatcher(testScheduler)
        )

        client.hideOrderFromHistory("order-1")

        assertEquals(
            listOf("Bearer cached-token", "Bearer fresh-token"),
            authorizationHeaders
        )
        assertEquals(2, requestCount.get())
        verify(exactly = 1) { user.getIdToken(false) }
        verify(exactly = 1) { user.getIdToken(true) }
    }

    @Test
    fun `restore order posts to unarchive endpoint`() = runTest {
        val auth = mockk<FirebaseAuth>()
        val user = mockk<FirebaseUser>()
        val backendEnvironment = mockk<BackendEnvironment>()
        var requestedPath: String? = null
        val httpClient = OkHttpClient.Builder()
            .addInterceptor { chain ->
                requestedPath = chain.request().url.encodedPath
                Response.Builder()
                    .request(chain.request())
                    .protocol(Protocol.HTTP_1_1)
                    .code(200)
                    .message("OK")
                    .body("""{"ok":true}""".toResponseBody("application/json".toMediaType()))
                    .build()
            }
            .build()

        every { backendEnvironment.baseUrl } returns "https://example.com"
        every { auth.currentUser } returns user
        every { user.getIdToken(false) } returns Tasks.forResult(tokenResult("cached-token"))

        val client = CustomerOrderApiClient(
            auth = auth,
            httpClient = httpClient,
            backendEnvironment = backendEnvironment,
            ioDispatcher = StandardTestDispatcher(testScheduler)
        )

        client.restoreOrderToHistory("order-1")

        assertEquals("/v1/orders/order-1/unarchive", requestedPath)
    }

    private fun tokenResult(tokenValue: String): GetTokenResult {
        return mockk<GetTokenResult> {
            every { token } returns tokenValue
        }
    }
}
