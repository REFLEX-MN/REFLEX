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
class AccountApiClientTest {

    @Test
    fun `delete account uses iOS backend path and retries with fresh auth token`() = runTest {
        val auth = mockk<FirebaseAuth>()
        val user = mockk<FirebaseUser>()
        val backendEnvironment = mockk<BackendEnvironment>()
        val requestCount = AtomicInteger(0)
        val authorizationHeaders = mutableListOf<String?>()
        val requestMethods = mutableListOf<String>()
        val requestedPaths = mutableListOf<String>()
        val httpClient = OkHttpClient.Builder()
            .addInterceptor { chain ->
                val request = chain.request()
                authorizationHeaders += request.header("Authorization")
                requestMethods += request.method
                requestedPaths += request.url.encodedPath
                val responseCode = if (requestCount.getAndIncrement() == 0) 401 else 200
                val responseBody = if (responseCode == 401) {
                    """{"error":"expired","code":"unauthorized"}"""
                } else {
                    """{"ok":true}"""
                }

                Response.Builder()
                    .request(request)
                    .protocol(Protocol.HTTP_1_1)
                    .code(responseCode)
                    .message(if (responseCode == 200) "OK" else "Unauthorized")
                    .body(responseBody.toResponseBody("application/json".toMediaType()))
                    .build()
            }
            .build()

        every { backendEnvironment.baseUrl } returns "https://example.com/api"
        every { auth.currentUser } returns user
        every { user.getIdToken(false) } returns Tasks.forResult(tokenResult("cached-token"))
        every { user.getIdToken(true) } returns Tasks.forResult(tokenResult("fresh-token"))

        val client = AccountApiClient(
            auth = auth,
            httpClient = httpClient,
            backendEnvironment = backendEnvironment,
            ioDispatcher = StandardTestDispatcher(testScheduler)
        )

        client.deleteAccount()

        assertEquals(listOf("/api/v1/me", "/api/v1/me"), requestedPaths)
        assertEquals(listOf("DELETE", "DELETE"), requestMethods)
        assertEquals(listOf("Bearer cached-token", "Bearer fresh-token"), authorizationHeaders)
        assertEquals(2, requestCount.get())
        verify(exactly = 1) { user.getIdToken(false) }
        verify(exactly = 1) { user.getIdToken(true) }
    }

    private fun tokenResult(tokenValue: String): GetTokenResult {
        return mockk<GetTokenResult> {
            every { token } returns tokenValue
        }
    }
}
