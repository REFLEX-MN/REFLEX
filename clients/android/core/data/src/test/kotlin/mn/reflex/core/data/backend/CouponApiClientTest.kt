package mn.reflex.core.data.backend

import com.google.android.gms.tasks.Tasks
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.auth.FirebaseUser
import com.google.firebase.auth.GetTokenResult
import io.mockk.coEvery
import io.mockk.every
import io.mockk.mockk
import io.mockk.mockkStatic
import io.mockk.unmockkStatic
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.runTest
import mn.reflex.core.domain.model.CouponClaimStatus
import mn.reflex.core.network.firebase.appCheckToken
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class CouponApiClientTest {
    @Test
    fun `claim posts an empty body without a JSON content type`() = runTest {
        mockkStatic("mn.reflex.core.network.firebase.AppCheckTokenKt")
        try {
            coEvery { appCheckToken(any()) } returns null
            val requests = mutableListOf<Request>()
            val client = CouponApiClient(
                auth = auth(),
                httpClient = OkHttpClient.Builder().addInterceptor { chain ->
                    requests += chain.request()
                    Response.Builder().request(chain.request()).protocol(Protocol.HTTP_1_1).code(200).message("OK")
                        .body("""{"id":"c1","title":"5k","type":"amount_off","amount":5000,"minSubtotal":50000,"claimStatus":"claimed","soldOut":false}"""
                            .toResponseBody("application/json".toMediaType()))
                        .build()
                }.build(),
                backendEnvironment = mockk { every { baseUrl } returns "http://10.0.2.2:18787" },
                ioDispatcher = StandardTestDispatcher(testScheduler)
            )

            val claimed = client.claim("c1")

            val request = requests.single()
            assertEquals("POST", request.method)
            assertEquals("/v1/coupons/c1/claim", request.url.encodedPath)
            assertEquals(0L, request.body?.contentLength())
            // Fastify answers 400 FST_ERR_CTP_EMPTY_JSON_BODY to an empty JSON body.
            assertNull(request.body?.contentType())
            assertEquals("Bearer user-token", request.header("Authorization"))
            assertNotNull(request.header("Idempotency-Key"))
            assertEquals(CouponClaimStatus.CLAIMED, claimed.claimStatus)
        } finally {
            unmockkStatic("mn.reflex.core.network.firebase.AppCheckTokenKt")
        }
    }

    private fun auth(): FirebaseAuth {
        val auth = mockk<FirebaseAuth>()
        val user = mockk<FirebaseUser>()
        val token = mockk<GetTokenResult>()
        every { auth.currentUser } returns user
        every { user.getIdToken(any()) } returns Tasks.forResult(token)
        every { token.token } returns "user-token"
        return auth
    }
}
