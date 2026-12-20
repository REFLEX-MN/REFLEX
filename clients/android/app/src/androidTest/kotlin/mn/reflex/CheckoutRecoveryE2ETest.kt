package mn.reflex

import android.app.Activity
import android.content.Context
import androidx.test.core.app.ActivityScenario
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.FirebaseFirestore
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import java.io.IOException
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.tasks.await
import mn.reflex.core.data.session.CheckoutSessionStore
import mn.reflex.core.domain.model.QPayCheckoutItemRequest
import mn.reflex.core.network.NetworkModule
import mn.reflex.core.network.QaEnvironment
import mn.reflex.core.network.firebase.FirebaseAuthDataSource
import mn.reflex.core.network.qpay.QPayDataSource
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class CheckoutRecoveryE2ETest {
    private val checkoutFingerprint = "qa-dress|M|1|black|pickup"
    private val context: Context = ApplicationProvider.getApplicationContext()
    private val auth by lazy { FirebaseAuth.getInstance() }
    private val firestore by lazy { FirebaseFirestore.getInstance() }
    private val httpClient: OkHttpClient by lazy { NetworkModule.provideOkHttpClient() }

    @Before
    fun requireIsolatedQaBuild() {
        assertTrue("Instrumentation must run only in the emulator-isolated QA build", QaEnvironment.enabled)
        assertEquals("demo-reflex-release-qa", QaEnvironment.projectId)
        assertEquals("10.0.2.2", QaEnvironment.host)
        assertTrue(QaEnvironment.backendUrl.startsWith("http://10.0.2.2:"))
    }

    @Test
    fun phase1GuestOtpCreatesCheckoutAndPersistsRecoveryState() {
        runBlocking {
        val store = CheckoutSessionStore(context)
        store.clear()
        auth.signOut()
        val phone = "88001515"
        assertEquals(null, auth.currentUser)

        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            val activity = currentActivity(scenario)
            val authDataSource = FirebaseAuthDataSource(auth, firestore)
            sendOtp(authDataSource, activity, phone)
            val guest = authDataSource.verifyCheckoutOtp(phone, waitForVerificationCode("+976$phone"))
            assertEquals(guest.id, auth.currentUser?.uid)
            assertEquals(phone, guest.phone)

            sendOtp(authDataSource, activity, phone)
            val reauthenticated = authDataSource.verifyCheckoutOtp(
                phone,
                waitForVerificationCode("+976$phone")
            )
            assertEquals("Checkout reauthentication changed the Firebase UID", guest.id, reauthenticated.id)
            assertEquals(guest.id, auth.currentUser?.uid)

            proveCommittedResponseDropUsesOneOrderAndReservation()

            val requestKey = store.pendingRequestKey(checkoutFingerprint)
            val checkout = QPayDataSource(auth, httpClient).createCheckoutSession(
                items = listOf(QPayCheckoutItemRequest("qa-dress", "M", 1, "black")),
                deliveryOption = "pickup",
                deliveryAddress = "",
                structuredDelivery = null,
                notes = null,
                idempotencyKey = requestKey
            )
            assertEquals(requestKey, CheckoutSessionStore(context).pendingRequestKey(checkoutFingerprint))
            assertTrue(checkout.orderId.isNotBlank())
            assertTrue(checkout.invoice.invoiceId.isNotBlank())
            assertTrue(checkout.total > 0)
            assertTrue(
                store.setPendingSession(
                    orderId = checkout.orderId,
                    invoice = checkout.invoice,
                    amount = checkout.total,
                    deliveryOption = "pickup",
                    itemCount = 1,
                    requestKey = requestKey
                )
            )
            assertEquals("pickup", CheckoutSessionStore(context).pendingSession.value?.deliveryOption)
            context.getSharedPreferences("android_qa_e2e", Context.MODE_PRIVATE).edit()
                .putString("request_key", requestKey)
                .putString("order_id", checkout.orderId)
                .putString("invoice_id", checkout.invoice.invoiceId)
                .commit()
            reportQaEvidence("ANDROID_QA_ORDER=${checkout.orderId}")
            reportQaEvidence("ANDROID_QA_INVOICE=${checkout.invoice.invoiceId}")
            reportQaEvidence("ANDROID_QA_KEY=$requestKey")
        }
        }
    }

    @Test
    fun phase2RelaunchRestoresCheckoutAndRecoversPaidState() {
        runBlocking {
        assertNotNull("Firebase Auth session did not survive app force-stop", auth.currentUser)
        val restored = CheckoutSessionStore(context).pendingSession.value
        assertNotNull("Pending checkout did not survive app force-stop", restored)
        restored ?: return@runBlocking
        val evidence = context.getSharedPreferences("android_qa_e2e", Context.MODE_PRIVATE)
        assertEquals("pickup", restored.deliveryOption)
        assertEquals(evidence.getString("order_id", null), restored.orderId)
        assertEquals(evidence.getString("invoice_id", null), restored.invoice.invoiceId)
        assertEquals(
            evidence.getString("request_key", null),
            CheckoutSessionStore(context).pendingRequestKey(checkoutFingerprint)
        )

        val status = QPayDataSource(auth, httpClient).getCheckoutStatus(restored.orderId)
        assertEquals(restored.orderId, status.orderId)
        assertEquals(restored.invoice.invoiceId, status.invoiceId)
        assertTrue("Paid QPay state was not recovered after relaunch", status.isPaid)
        assertFalse("Recovered payment amount must be positive", (status.paidAmount ?: 0) <= 0)

        val originalUid = requireNotNull(auth.currentUser).uid
        auth.signOut()
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            val otherPhone = "88001516"
            val authDataSource = FirebaseAuthDataSource(auth, firestore)
            sendOtp(authDataSource, currentActivity(scenario), otherPhone)
            val other = authDataSource.verifyCheckoutOtp(otherPhone, waitForVerificationCode("+976$otherPhone"))
            assertFalse("Isolation check reused the checkout owner", other.id == originalUid)
            val denialStatus = AtomicInteger()
            val observingClient = httpClient.newBuilder().addInterceptor { chain ->
                chain.proceed(chain.request()).also { response -> denialStatus.set(response.code) }
            }.build()
            val denied = runCatching {
                QPayDataSource(auth, observingClient).getCheckoutStatus(restored.orderId)
            }
            assertTrue("Another account could read the terminal checkout", denied.isFailure)
            assertEquals("Cross-account rejection must come from the backend, not a network failure", 403, denialStatus.get())
            reportQaEvidence("ANDROID_QA_CROSS_ACCOUNT_STATUS=${denialStatus.get()}")
        }
            reportQaEvidence("ANDROID_QA_RECOVERED_ORDER=${status.orderId}")
        }
    }

    private suspend fun proveCommittedResponseDropUsesOneOrderAndReservation() {
        val beforeStock = productStock("qa-skirt")
        val beforeInvoices = qpayInvoices()
        val requestKey = UUID.randomUUID().toString()
        val responseDrop = IOException("QA dropped the committed checkout response")
        val droppingClient = httpClient.newBuilder()
            .addInterceptor { chain ->
                val response = chain.proceed(chain.request())
                if (chain.request().url.encodedPath.endsWith("/v1/orders/checkout/qpay") && response.isSuccessful) {
                    response.body?.bytes()
                    response.close()
                    throw responseDrop
                }
                response
            }
            .build()
        val dropped = runCatching {
            QPayDataSource(auth, droppingClient).createCheckoutSession(
                items = listOf(QPayCheckoutItemRequest("qa-skirt", "M", 1, "black")),
                deliveryOption = "pickup",
                deliveryAddress = "",
                structuredDelivery = null,
                notes = null,
                idempotencyKey = requestKey
            )
        }
        assertTrue("The QA client did not drop the committed response", dropped.isFailure)
        assertTrue("Failure was not the injected post-commit response loss", dropped.exceptionOrNull()?.cause === responseDrop)

        val retry = QPayDataSource(auth, httpClient).createCheckoutSession(
            items = listOf(QPayCheckoutItemRequest("qa-skirt", "M", 1, "black")),
            deliveryOption = "pickup",
            deliveryAddress = "",
            structuredDelivery = null,
            notes = null,
            idempotencyKey = requestKey
        )
        val repeated = QPayDataSource(auth, httpClient).createCheckoutSession(
            items = listOf(QPayCheckoutItemRequest("qa-skirt", "M", 1, "black")),
            deliveryOption = "pickup",
            deliveryAddress = "",
            structuredDelivery = null,
            notes = null,
            idempotencyKey = requestKey
        )
        assertEquals(retry.orderId, repeated.orderId)
        assertEquals(retry.invoice.invoiceId, repeated.invoice.invoiceId)
        assertEquals(beforeStock - 1, productStock("qa-skirt"))
        val newInvoices = qpayInvoices() - beforeInvoices
        assertEquals(setOf(retry.invoice.invoiceId), newInvoices)
        reportQaEvidence("ANDROID_QA_DROPPED_ORDER=${retry.orderId}")
        reportQaEvidence("ANDROID_QA_DROPPED_INVOICE=${retry.invoice.invoiceId}")
        reportQaEvidence("ANDROID_QA_DROPPED_KEY=$requestKey")
    }

    private fun sendOtp(dataSource: FirebaseAuthDataSource, activity: Activity, phone: String) {
        val callback = CountDownLatch(1)
        var sendSucceeded = false
        var sendError: String? = null
        dataSource.sendOtp(phone, activity) { success, error, _ ->
            sendSucceeded = success
            sendError = error
            callback.countDown()
        }
        assertTrue("Phone Auth emulator did not answer", callback.await(20, TimeUnit.SECONDS))
        assertTrue("Phone Auth emulator rejected OTP request: $sendError", sendSucceeded)
    }

    private fun currentActivity(scenario: ActivityScenario<MainActivity>): Activity {
        val latch = CountDownLatch(1)
        var activity: Activity? = null
        scenario.onActivity {
            activity = it
            latch.countDown()
        }
        assertTrue("MainActivity did not start", latch.await(10, TimeUnit.SECONDS))
        return requireNotNull(activity)
    }

    private fun waitForVerificationCode(phoneNumber: String): String {
        val endpoint = "http://${QaEnvironment.host}:19099/emulator/v1/projects/${QaEnvironment.projectId}/verificationCodes"
        repeat(40) {
            val response = httpClient.newCall(Request.Builder().url(endpoint).get().build()).execute()
            response.use {
                if (it.isSuccessful) {
                    val entries = JSONObject(it.body?.string().orEmpty()).optJSONArray("verificationCodes")
                    for (index in (entries?.length() ?: 0) - 1 downTo 0) {
                        val entry = entries?.getJSONObject(index) ?: continue
                        if (entry.optString("phoneNumber") == phoneNumber) {
                            return entry.getString("code")
                        }
                    }
                }
            }
            Thread.sleep(250)
        }
        error("Phone Auth emulator did not expose an OTP for $phoneNumber")
    }

    private fun qpayInvoices(): Set<String> {
        val entries = getJsonArray("http://${QaEnvironment.host}:18790/qa/invoices")
        return buildSet {
            for (index in 0 until entries.length()) add(entries.getJSONObject(index).getString("id"))
        }
    }

    private suspend fun productStock(productId: String): Long {
        val snapshot = firestore.collection("products").document(productId).get().await()
        @Suppress("UNCHECKED_CAST")
        val stock = snapshot.get("stock") as? Map<String, Number>
        return requireNotNull(stock?.get("M")).toLong()
    }

    private fun getJson(url: String): JSONObject {
        val response = httpClient.newCall(Request.Builder().url(url).get().build()).execute()
        response.use {
            assertTrue("QA endpoint failed: $url (${it.code})", it.isSuccessful)
            return JSONObject(requireNotNull(it.body).string())
        }
    }

    private fun getJsonArray(url: String): JSONArray {
        val response = httpClient.newCall(Request.Builder().url(url).get().build()).execute()
        response.use {
            assertTrue("QA endpoint failed: $url (${it.code})", it.isSuccessful)
            return JSONArray(requireNotNull(it.body).string())
        }
    }
}
