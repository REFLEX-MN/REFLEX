package mn.reflex.core.network.qpay

import com.google.android.gms.tasks.Tasks
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.auth.FirebaseUser
import com.google.firebase.auth.GetTokenResult
import io.mockk.coEvery
import io.mockk.every
import io.mockk.mockk
import io.mockk.mockkStatic
import io.mockk.unmockkStatic
import java.io.IOException
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import mn.reflex.core.domain.model.CouponErrorCode
import mn.reflex.core.domain.model.CouponException
import mn.reflex.core.domain.model.QPayCheckoutItemRequest
import mn.reflex.core.domain.model.StructuredDeliveryAddress
import mn.reflex.core.network.firebase.appCheckToken
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import okio.Buffer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

class QPayCheckoutRequestTest {
    @Test
    fun `delivery retries keep identical request bytes after a lost response for both address forms`() = runTest {
        mockkStatic("mn.reflex.core.network.firebase.AppCheckTokenKt")
        try {
            coEvery { appCheckToken(any()) } returns "test-app-check"
            val structured = StructuredDeliveryAddress("QA district", 1, "QA khoroo", 10, "QA building", "QA apartment")
            for (address in listOf(structured, null)) {
                val requests = mutableListOf<String>()
                val client = QPayDataSource(auth(), OkHttpClient.Builder().addInterceptor { chain ->
                    val request = chain.request()
                    val buffer = Buffer()
                    request.body!!.writeTo(buffer)
                    requests += buffer.readUtf8()
                    assertEquals("delivery-retry-key", request.header("Idempotency-Key"))
                    if (requests.size == 1) throw IOException("Synthetic lost checkout response")
                    Response.Builder().request(request).protocol(Protocol.HTTP_1_1).code(200).message("OK")
                        .body("""{"id":"order","subtotal":20000,"deliveryFee":6000,"total":26000,"status":"pending","paymentStatus":"pending","paymentSession":{"invoiceId":"invoice"}}""".toResponseBody("application/json".toMediaType()))
                        .build()
                }.build())
                repeat(2) { attempt ->
                    try {
                        client.createCheckoutSession(listOf(QPayCheckoutItemRequest("dress", "M", 1)), "delivery", structured.deliveryAddress, address, "note", "delivery-retry-key")
                        assertEquals(1, attempt)
                    } catch (error: IllegalStateException) {
                        assertEquals(0, attempt)
                        assertTrue(generateSequence<Throwable>(error) { it.cause }.any {
                            it is IOException && it.message == "Synthetic lost checkout response"
                        })
                    }
                }
                assertEquals(2, requests.size)
                assertEquals(requests[0], requests[1])
                val requestAddress = Json.parseToJsonElement(requests[0]).jsonObject.getValue("deliveryAddress").jsonObject
                assertEquals("CD8751FD-C881-F776-8E38-8D7AEE0E4690", requestAddress.getValue("id").jsonPrimitive.content)
            }
        } finally {
            unmockkStatic("mn.reflex.core.network.firebase.AppCheckTokenKt")
        }
    }

    @Test
    fun `different delivery address contents change request bytes and address identity`() = runTest {
        mockkStatic("mn.reflex.core.network.firebase.AppCheckTokenKt")
        try {
            coEvery { appCheckToken(any()) } returns "test-app-check"
            val structured = StructuredDeliveryAddress("QA district", 1, "QA khoroo", 10, "QA building", "QA apartment")
            for (structuredForm in listOf(true, false)) {
                val requests = mutableListOf<String>()
                val client = QPayDataSource(auth(), OkHttpClient.Builder().addInterceptor { chain ->
                    val request = chain.request()
                    val buffer = Buffer()
                    request.body!!.writeTo(buffer)
                    requests += buffer.readUtf8()
                    Response.Builder().request(request).protocol(Protocol.HTTP_1_1).code(200).message("OK")
                        .body("""{"id":"order","subtotal":20000,"deliveryFee":6000,"total":26000,"status":"pending","paymentStatus":"pending","paymentSession":{"invoiceId":"invoice"}}""".toResponseBody("application/json".toMediaType()))
                        .build()
                }.build())
                for (address in listOf(structured, structured.copy(apartment = "different apartment"))) {
                    client.createCheckoutSession(listOf(QPayCheckoutItemRequest("dress", "M", 1)), "delivery", address.deliveryAddress, address.takeIf { structuredForm }, null, "key")
                }
                assertNotEquals(requests[0], requests[1])
                val addresses = requests.map { Json.parseToJsonElement(it).jsonObject.getValue("deliveryAddress").jsonObject }
                assertNotEquals(addresses[0].getValue("id"), addresses[1].getValue("id"))
            }
        } finally {
            unmockkStatic("mn.reflex.core.network.firebase.AppCheckTokenKt")
        }
    }

    @Test
    fun `only a definite recovery conflict authorizes discarding the checkout key`() = runTest {
        mockkStatic("mn.reflex.core.network.firebase.AppCheckTokenKt")
        try {
            coEvery { appCheckToken(any()) } returns "test-app-check"
            val cases = listOf(409 to "checkout_recovery_required", 409 to "idempotency_payload_mismatch", 500 to "checkout_recovery_required", 503 to "qpay_invoice_failed")
            for ((status, code) in cases) {
                val client = QPayDataSource(auth(), OkHttpClient.Builder().addInterceptor { chain ->
                    Response.Builder().request(chain.request()).protocol(Protocol.HTTP_1_1).code(status).message("Synthetic error")
                        .body("""{"code":"$code","error":"Synthetic error"}""".toResponseBody("application/json".toMediaType()))
                        .build()
                }.build())
                try {
                    client.createCheckoutSession(listOf(QPayCheckoutItemRequest("dress", "M", 1)), "pickup", "", null, null, "key")
                    fail("Expected checkout failure")
                } catch (error: IllegalStateException) {
                    assertEquals(status == 409 && code == "checkout_recovery_required", error is CheckoutRecoveryRequiredException)
                }
            }
        } finally {
            unmockkStatic("mn.reflex.core.network.firebase.AppCheckTokenKt")
        }
    }

    @Test
    fun `actual checkout request sends selected color and preserves retry key`() = runTest {
        mockkStatic("mn.reflex.core.network.firebase.AppCheckTokenKt")
        try {
            coEvery { appCheckToken(any()) } returns "test-app-check"
            val client = QPayDataSource(auth(), OkHttpClient.Builder().addInterceptor { chain ->
                val request = chain.request()
                val buffer = Buffer()
                request.body!!.writeTo(buffer)
                val items = Json.parseToJsonElement(buffer.readUtf8()).jsonObject.getValue("items").jsonArray
                assertEquals("Хар", items[0].jsonObject.getValue("color").jsonPrimitive.content)
                assertFalse(items[1].jsonObject.containsKey("color"))
                assertEquals("retry-key", request.header("Idempotency-Key"))
                assertEquals("test-app-check", request.header("X-Firebase-AppCheck"))
                Response.Builder().request(request).protocol(Protocol.HTTP_1_1).code(200).message("OK")
                    .body("""{"id":"order","subtotal":20000,"deliveryFee":0,"total":20000,"status":"pending","paymentStatus":"pending","paymentSession":{"invoiceId":"invoice"}}""".toResponseBody("application/json".toMediaType()))
                    .build()
            }.build())
            val session = client.createCheckoutSession(
                listOf(QPayCheckoutItemRequest("dress", "M", 1, "Хар"), QPayCheckoutItemRequest("other", "M", 1)),
                "pickup", "", null, null, "retry-key"
            )
            assertEquals("order", session.orderId)
        } finally {
            unmockkStatic("mn.reflex.core.network.firebase.AppCheckTokenKt")
        }
    }

    @Test
    fun `normal checkout still requires App Check`() = runTest {
        mockkStatic("mn.reflex.core.network.firebase.AppCheckTokenKt")
        try {
            coEvery { appCheckToken(any()) } returns null
            val client = QPayDataSource(auth(), OkHttpClient.Builder().addInterceptor {
                error("An unattested checkout must not reach HTTP")
            }.build())
            try {
                client.createCheckoutSession(listOf(QPayCheckoutItemRequest("dress", "M", 1)), "pickup", "", null, null, "key")
                fail("Expected App Check rejection")
            } catch (expected: IllegalStateException) {
                assertEquals("Аппын баталгаажуулалт амжилтгүй боллоо", expected.message)
            }
        } finally {
            unmockkStatic("mn.reflex.core.network.firebase.AppCheckTokenKt")
        }
    }

    @Test
    fun `checkout body without coupons is byte-identical to before and adds couponIds only when given`() = runTest {
        mockkStatic("mn.reflex.core.network.firebase.AppCheckTokenKt")
        try {
            coEvery { appCheckToken(any()) } returns "test-app-check"
            val bodies = mutableListOf<String>()
            val client = QPayDataSource(auth(), OkHttpClient.Builder().addInterceptor { chain ->
                val buffer = Buffer()
                chain.request().body!!.writeTo(buffer)
                bodies += buffer.readUtf8()
                Response.Builder().request(chain.request()).protocol(Protocol.HTTP_1_1).code(200).message("OK")
                    .body("""{"id":"order","subtotal":20000,"deliveryFee":0,"total":20000,"status":"pending","paymentStatus":"pending","paymentSession":{"invoiceId":"invoice"}}""".toResponseBody("application/json".toMediaType()))
                    .build()
            }.build())
            val items = listOf(QPayCheckoutItemRequest("dress", "M", 1, "Хар"))
            client.createCheckoutSession(items, "pickup", "", null, "note", "key")
            client.createCheckoutSession(items, "pickup", "", null, "note", "key", couponIds = emptyList())
            client.createCheckoutSession(items, "pickup", "", null, "note", "key", couponIds = listOf("c1", "c2"))

            // The pre-coupon app sent exactly these bytes; saved checkout keys depend on them.
            val legacy = """{"items":[{"productId":"dress","size":"M","quantity":1,"color":"Хар"}],"deliveryOption":"pickup","notes":"note"}"""
            assertEquals(legacy, bodies[0])
            assertEquals(legacy, bodies[1])
            assertEquals(legacy.dropLast(1) + ""","couponIds":["c1","c2"]}""", bodies[2])
        } finally {
            unmockkStatic("mn.reflex.core.network.firebase.AppCheckTokenKt")
        }
    }

    @Test
    fun `cancel requests recheck both newly paid and already cancelled paid orders`() = runTest {
        mockkStatic("mn.reflex.core.network.firebase.AppCheckTokenKt")
        try {
            coEvery { appCheckToken(any()) } returns "test-app-check"
            for ((code, body) in listOf(
                409 to """{"code":"order_already_paid"}""",
                200 to """{"id":"order","subtotal":20000,"deliveryFee":0,"total":20000,"status":"cancelled","paymentStatus":"paid"}"""
            )) {
                val client = QPayDataSource(auth(), OkHttpClient.Builder().addInterceptor { chain ->
                    Response.Builder().request(chain.request()).protocol(Protocol.HTTP_1_1).code(code).message("Test")
                        .body(body.toResponseBody("application/json".toMediaType())).build()
                }.build())
                val failure = runCatching { client.cancelCheckout("order") }.exceptionOrNull()
                assertTrue(failure is OrderAlreadyPaidException)
            }
        } finally {
            unmockkStatic("mn.reflex.core.network.firebase.AppCheckTokenKt")
        }
    }

    @Test
    fun `earlier order and coupon codes map to typed errors`() = runTest {
        mockkStatic("mn.reflex.core.network.firebase.AppCheckTokenKt")
        try {
            coEvery { appCheckToken(any()) } returns "test-app-check"
            fun failWith(body: String): Throwable {
                val client = QPayDataSource(auth(), OkHttpClient.Builder().addInterceptor { chain ->
                    Response.Builder().request(chain.request()).protocol(Protocol.HTTP_1_1).code(409).message("Conflict")
                        .body(body.toResponseBody("application/json".toMediaType())).build()
                }.build())
                return runCatching {
                    kotlinx.coroutines.runBlocking {
                        client.createCheckoutSession(listOf(QPayCheckoutItemRequest("dress", "M", 1)), "pickup", "", null, null, "key")
                    }
                }.exceptionOrNull() ?: error("Expected checkout failure")
            }
            val paid = failWith("""{"code":"earlier_order_paid","error":"x","details":{"orderId":"order-a"}}""")
            assertEquals("order-a", (paid as EarlierOrderPaidException).orderId)
            assertTrue(failWith("""{"code":"earlier_order_unresolved","error":"x","details":{"orderId":"order-a"}}""") is CheckoutBusyException)
            assertTrue(failWith("""{"code":"checkout_in_progress","error":"x"}""") is CheckoutBusyException)
            // No order id to open: falls back to the backend message.
            assertEquals("x", failWith("""{"code":"earlier_order_paid","error":"x"}""").message)
            CouponErrorCode.entries.forEach { code ->
                val error = failWith("""{"code":"${code.rawValue}","error":"server text","details":{"couponId":"c1"}}""")
                assertEquals(code, (error as CouponException).code)
                assertEquals(code.message, error.message)
            }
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
        every { token.token } returns "test-user-token"
        return auth
    }
}
