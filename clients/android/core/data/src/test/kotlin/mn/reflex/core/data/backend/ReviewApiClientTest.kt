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
import okio.Buffer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class ReviewApiClientTest {

    @Test
    fun `submit review uses backend path and retries with fresh auth token`() = runTest {
        val auth = mockk<FirebaseAuth>()
        val user = mockk<FirebaseUser>()
        val backendEnvironment = mockk<BackendEnvironment>()
        val requestCount = AtomicInteger(0)
        val authorizationHeaders = mutableListOf<String?>()
        val requestedPaths = mutableListOf<String>()
        val requestBodies = mutableListOf<String>()
        val httpClient = OkHttpClient.Builder()
            .addInterceptor { chain ->
                val request = chain.request()
                authorizationHeaders += request.header("Authorization")
                requestedPaths += request.url.encodedPath
                requestBodies += request.bodyString()
                val responseCode = if (requestCount.getAndIncrement() == 0) 401 else 200
                val responseBody = if (responseCode == 401) {
                    """{"error":"expired","code":"unauthorized"}"""
                } else {
                    """
                    {
                      "id": "review_user-1_product-1",
                      "productId": "product-1",
                      "userId": "user-1",
                      "userName": "Tester",
                      "rating": 5,
                      "title": "Good",
                      "comment": "Nice fit",
                      "status": "pending",
                      "isVerifiedPurchase": true,
                      "createdAt": "2026-05-31T00:00:00.000Z",
                      "updatedAt": "2026-05-31T00:00:00.000Z"
                    }
                    """.trimIndent()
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

        val client = ReviewApiClient(
            auth = auth,
            httpClient = httpClient,
            backendEnvironment = backendEnvironment,
            ioDispatcher = StandardTestDispatcher(testScheduler)
        )

        val review = client.submitProductReview(
            productId = "product-1",
            userName = "Tester",
            rating = 5,
            title = " Good ",
            comment = " Nice fit "
        )

        assertEquals("review_user-1_product-1", review.id)
        assertEquals("product-1", review.productId)
        assertEquals("user-1", review.userId)
        assertEquals(5, review.rating)
        assertTrue(review.isVerifiedPurchase)
        assertEquals(listOf("/api/v1/reviews", "/api/v1/reviews"), requestedPaths)
        assertEquals(listOf("Bearer cached-token", "Bearer fresh-token"), authorizationHeaders)
        assertEquals(2, requestCount.get())
        assertTrue(requestBodies.last().contains(""""productId":"product-1""""))
        assertTrue(requestBodies.last().contains(""""userName":"Tester""""))
        assertTrue(requestBodies.last().contains(""""rating":5"""))
        assertTrue(requestBodies.last().contains(""""title":"Good""""))
        assertTrue(requestBodies.last().contains(""""comment":"Nice fit""""))
        assertFalse(requestBodies.last().contains("userId"))
        assertFalse(requestBodies.last().contains("isVerifiedPurchase"))
        verify(exactly = 1) { user.getIdToken(false) }
        verify(exactly = 1) { user.getIdToken(true) }
    }

    private fun tokenResult(tokenValue: String): GetTokenResult {
        return mockk<GetTokenResult> {
            every { token } returns tokenValue
        }
    }

    private fun okhttp3.Request.bodyString(): String {
        val body = body ?: return ""
        val buffer = Buffer()
        body.writeTo(buffer)
        return buffer.readUtf8()
    }
}
