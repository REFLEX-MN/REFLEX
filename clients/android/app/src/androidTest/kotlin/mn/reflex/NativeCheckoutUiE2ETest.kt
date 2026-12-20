package mn.reflex

import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isEnabled
import androidx.compose.ui.test.isDisplayed
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.printToString
import androidx.compose.ui.test.swipeUp
import androidx.test.core.app.ActivityScenario
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.FirebaseFirestore
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.tasks.await
import mn.reflex.core.data.security.EncryptedPreferencesFactory
import mn.reflex.core.data.local.UserPreferencesDataStore
import mn.reflex.core.data.session.CheckoutSessionStore
import mn.reflex.core.network.NetworkModule
import mn.reflex.core.network.QaEnvironment
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class NativeCheckoutUiE2ETest {
    @get:Rule
    val compose = createEmptyComposeRule()

    private val context: Context = ApplicationProvider.getApplicationContext()
    private val auth by lazy { FirebaseAuth.getInstance() }
    private val httpClient by lazy { NetworkModule.provideOkHttpClient() }

    @Test
    fun phase1SignedOutGuestUsesNativeCartOtpAndInvoiceScreens() {
        createNativeInvoice(cancelAndReplace = false)
    }

    @Test
    fun phase3CancellationRestocksAndCreatesFreshInvoice() {
        createNativeInvoice(cancelAndReplace = true)
    }

    @Test
    fun phase4CommittedResponseLossRetainsNativeRetryKey() {
        createNativeInvoice(cancelAndReplace = false, dropResponse = true)
    }

    @Test
    fun phase5RelaunchRetriesLostResponseAndPaysSameOrder() {
        resumePickupAndPay(expectLostResponse = true)
    }

    private fun createNativeInvoice(cancelAndReplace: Boolean, dropResponse: Boolean = false) {
        assertTrue(QaEnvironment.enabled)
        val phone = when {
            dropResponse -> "88001526"
            cancelAndReplace -> "88001527"
            else -> "88001517"
        }
        assertEquals(null, auth.currentUser)
        assertEquals(null, CheckoutSessionStore(context).pendingSession.value)
        val preferences = UserPreferencesDataStore(context, kotlinx.coroutines.Dispatchers.IO)
        runBlocking {
            assertEquals("", preferences.lastCheckoutPhone.first())
            assertEquals("", preferences.lastVerifiedCheckoutPhoneUserId.first())
        }
        assertTrue(get("${QaEnvironment.backendUrl}/v1/catalog/products/qa-dress").contains("qa-dress"))
        assertEquals("qa-dress", ReflexDeepLinkParser.productId("reflex://product/qa-dress"))
        val initialStock = productStock()

        val intent = Intent(Intent.ACTION_VIEW, Uri.parse("reflex://product/qa-dress"), context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        ActivityScenario.launch<MainActivity>(intent).use { scenario ->
            waitForTag("product-scroll")
            waitForTag("product-size-M-selected")
            scrollToAndClick("product-color-black")
            waitForTag("product-color-black-selected")
            compose.onNodeWithTag("product-add-to-cart").performClick()
            compose.waitUntil(10_000) {
                compose.onAllNodes(hasText("Сагсанд нэмэгдлээ"), useUnmergedTree = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
            scenario.onActivity { activity -> activity.onBackPressedDispatcher.onBackPressed() }
            waitForTag("bottom-nav-Сагс")
            compose.onNodeWithTag("bottom-nav-Сагс").performClick()
            waitForTag("cart-checkout")
            compose.onNodeWithTag("cart-change-delivery").performClick()
            compose.onNodeWithTag("cart-select-pickup").performClick()
            waitForTag("cart-delivery-pickup")
            compose.onNodeWithTag("cart-checkout").performClick()

            waitForTag("checkout-recipient")
            compose.onNodeWithTag("checkout-recipient").performClick()
            waitForTag("checkout-phone")
            compose.onNodeWithTag("checkout-phone").performTextInput(phone)
            waitForEnabledTag("checkout-send-otp")
            compose.onNodeWithTag("checkout-send-otp").performClick()
            val code = waitForVerificationCode("+976$phone")
            waitForTag("checkout-otp")
            compose.onNodeWithTag("checkout-otp").performTextInput(code)
            waitForEnabledTag("checkout-verify-otp")
            compose.onNodeWithTag("checkout-verify-otp").performClick()
            compose.waitUntil(20_000) {
                compose.onAllNodes(hasTestTag("checkout-otp"), useUnmergedTree = true).fetchSemanticsNodes().isEmpty() &&
                    compose.onAllNodes(hasText("Баталгаажсан"), useUnmergedTree = true).fetchSemanticsNodes().isNotEmpty()
            }
            assertNotNull("Guest OTP did not establish an authenticated user", auth.currentUser)
            val verifiedUid = requireNotNull(auth.currentUser).uid
            if (dropResponse) setResponseDrop(true)
            waitForEnabledTag("checkout-pay")
            compose.onNodeWithTag("checkout-pay").performScrollTo().performClick()
            if (dropResponse) {
                waitForText("Сервертэй холбогдож чадсангүй")
                assertEquals(null, CheckoutSessionStore(context).pendingSession.value)
                val drops = JSONObject(get("${QaEnvironment.backendUrl}/qa/dropped-checkouts")).getJSONArray("entries")
                assertTrue("The real checkout response was not truncated", drops.length() > 0)
                val committed = drops.getJSONObject(drops.length() - 1)
                val orderId = committed.getString("orderId")
                val key = committed.getString("key")
                assertEquals(key, pendingRequestKey())
                assertEquals(initialStock - 1, productStock())
                assertOrderOwner(orderId, verifiedUid)
                context.getSharedPreferences("android_qa_native_ui", Context.MODE_PRIVATE).edit()
                    .putString("uid", verifiedUid)
                    .putString("order_id", orderId)
                    .putString("invoice_id", committed.getString("invoiceId"))
                    .putString("request_key", key)
                    .putLong("stock_after_reservation", initialStock - 1)
                    .commit()
                reportQaEvidence("ANDROID_UI_DROPPED_ORDER=$orderId")
                reportQaEvidence("ANDROID_UI_DROPPED_KEY=$key")
                return@use
            }
            waitForTag("qpay-payment-screen", 30_000)

            val session = CheckoutSessionStore(context).pendingSession.value
            assertNotNull("Native checkout did not persist its invoice", session)
            session ?: return@use
            assertEquals("pickup", session.deliveryOption)
            assertEquals(verifiedUid, requireNotNull(auth.currentUser).uid)
            assertOrderOwner(session.orderId, verifiedUid)
            assertEquals(initialStock - 1, productStock())
            if (cancelAndReplace) {
                val originalKey = pendingRequestKey()
                compose.onNodeWithContentDescription("Хаах").performClick()
                waitForTag("checkout-pay")
                compose.waitUntil(20_000) { CheckoutSessionStore(context).pendingSession.value == null }
                assertEquals(initialStock, productStock())
                val cancelled = runBlocking {
                    FirebaseFirestore.getInstance().collection("orders").document(session.orderId).get().await()
                }
                assertEquals("cancelled", cancelled.getString("status"))
                waitForEnabledTag("checkout-pay")
                compose.onNodeWithTag("checkout-pay").performScrollTo().performClick()
                waitForTag("qpay-payment-screen", 30_000)
                val replacement = requireNotNull(CheckoutSessionStore(context).pendingSession.value)
                assertNotEquals(session.orderId, replacement.orderId)
                assertNotEquals(session.invoice.invoiceId, replacement.invoice.invoiceId)
                assertNotEquals(originalKey, pendingRequestKey())
                assertEquals(verifiedUid, requireNotNull(auth.currentUser).uid)
                assertOrderOwner(replacement.orderId, verifiedUid)
                assertEquals(initialStock - 1, productStock())
                markPaid(replacement.invoice.invoiceId)
                waitForTag("order-confirmation-screen", 30_000)
                assertEquals(initialStock - 1, productStock())
                reportQaEvidence("ANDROID_UI_CANCELLED_ORDER=${session.orderId}")
                reportQaEvidence("ANDROID_UI_REPLACEMENT_ORDER=${replacement.orderId}")
                return@use
            }
            context.getSharedPreferences("android_qa_native_ui", Context.MODE_PRIVATE).edit()
                .putString("uid", verifiedUid)
                .putString("order_id", session.orderId)
                .putString("invoice_id", session.invoice.invoiceId)
                .commit()
            reportQaEvidence("ANDROID_UI_ORDER=${session.orderId}")
            reportQaEvidence("ANDROID_UI_INVOICE=${session.invoice.invoiceId}")
        }
    }

    @Test
    fun phase2RelaunchKeepsPickupAndReachesPaidOrderScreen() {
        resumePickupAndPay(expectLostResponse = false)
    }

    private fun resumePickupAndPay(expectLostResponse: Boolean) {
        val expected = context.getSharedPreferences("android_qa_native_ui", Context.MODE_PRIVATE)
        val expectedOrder = requireNotNull(expected.getString("order_id", null))
        val expectedInvoice = requireNotNull(expected.getString("invoice_id", null))
        val expectedUid = requireNotNull(expected.getString("uid", null))
        assertEquals(expectedUid, requireNotNull(auth.currentUser).uid)
        assertOrderOwner(expectedOrder, expectedUid)
        if (expectLostResponse) {
            assertEquals(null, CheckoutSessionStore(context).pendingSession.value)
            assertEquals(expected.getString("request_key", null), pendingRequestKey())
            setResponseDrop(false)
        }

        ActivityScenario.launch(MainActivity::class.java).use {
            waitForTag("bottom-nav-Сагс")
            compose.onNodeWithTag("bottom-nav-Сагс").performClick()
            waitForTag("cart-checkout")
            waitForTag("cart-delivery-pickup")
            compose.onNodeWithTag("cart-checkout").performClick()
            waitForEnabledTag("checkout-pay")
            waitForTag("checkout-delivery-pickup")
            compose.onNodeWithTag("checkout-pay").performScrollTo().performClick()
            waitForTag("qpay-payment-screen", 30_000)

            val restored = requireNotNull(CheckoutSessionStore(context).pendingSession.value)
            assertEquals(expectedOrder, restored.orderId)
            assertEquals(expectedInvoice, restored.invoice.invoiceId)
            if (expectLostResponse) {
                assertEquals(expected.getString("request_key", null), pendingRequestKey())
                assertEquals(expected.getLong("stock_after_reservation", -1), productStock())
            }
            markPaid(expectedInvoice)
            waitForTag("order-confirmation-screen", 30_000)
            compose.onNodeWithText("Захиалга амжилттай!", useUnmergedTree = true).assertIsDisplayed()
            compose.onNodeWithText("ДУУСГАХ").performClick()
            waitForTag("bottom-nav-Профайл")
            compose.onNodeWithTag("bottom-nav-Профайл").performClick()
            waitForText("Захиалгууд")
            compose.onNodeWithText("Захиалгууд").performClick()
            val shortOrderId = "#${expectedOrder.take(8).uppercase()}"
            waitForText(shortOrderId)
            compose.onNodeWithText(shortOrderId).assertIsDisplayed().performClick()
            waitForText("QA Dress")
            compose.onNodeWithText("QA Dress").assertIsDisplayed()
            compose.onNodeWithText(shortOrderId).assertIsDisplayed()
            waitForText("Төлсөн дүн")
            assertEquals(expectedUid, requireNotNull(auth.currentUser).uid)
            if (expectLostResponse) {
                assertEquals(expected.getLong("stock_after_reservation", -1), productStock())
                reportQaEvidence("ANDROID_UI_DROPPED_RECOVERED_ORDER=$expectedOrder")
            }
            reportQaEvidence("ANDROID_UI_HISTORY_ORDER=$expectedOrder")
        }
    }

    private fun waitForText(text: String) {
        compose.waitUntil(20_000) {
            compose.onAllNodes(hasText(text), useUnmergedTree = true).fetchSemanticsNodes().isNotEmpty()
        }
    }

    private fun pendingRequestKey(): String {
        val preferences = EncryptedPreferencesFactory.create(context, "checkout_session_secure")
        return JSONObject(requireNotNull(preferences.getString("pending_request", null))).getString("idempotencyKey")
    }

    private fun assertOrderOwner(orderId: String, uid: String) = runBlocking {
        val order = FirebaseFirestore.getInstance().collection("orders").document(orderId).get().await()
        assertEquals(uid, order.getString("userId"))
    }

    private fun productStock(): Long = runBlocking {
        val product = FirebaseFirestore.getInstance().collection("products").document("qa-dress").get().await()
        requireNotNull(product.getLong("stock.M"))
    }

    private fun waitForTag(tag: String, timeoutMs: Long = 20_000) {
        try {
            compose.waitUntil(timeoutMs) {
                compose.onAllNodes(hasTestTag(tag), useUnmergedTree = true).fetchSemanticsNodes().isNotEmpty()
            }
        } catch (error: Throwable) {
            throw AssertionError("Missing Compose tag $tag. Tree:\n${compose.onRoot(useUnmergedTree = true).printToString()}", error)
        }
    }

    private fun scrollToAndClick(tag: String) {
        repeat(5) {
            if (!compose.onNodeWithTag(tag).isDisplayed()) {
                compose.onNodeWithTag("product-scroll").performTouchInput {
                    swipeUp(startY = height * 0.75f, endY = height * 0.35f, durationMillis = 1_000)
                }
                compose.waitForIdle()
            }
        }
        try {
            compose.waitUntil(5_000) { compose.onNodeWithTag(tag).isDisplayed() }
        } catch (error: Throwable) {
            throw AssertionError("Tag $tag did not become visible after scrolling. Tree:\n${compose.onRoot(useUnmergedTree = true).printToString()}", error)
        }
        compose.onNodeWithTag(tag).assertIsDisplayed().performClick()
    }

    private fun waitForEnabledTag(tag: String, timeoutMs: Long = 20_000) {
        compose.waitUntil(timeoutMs) {
            compose.onAllNodes(hasTestTag(tag).and(isEnabled()), useUnmergedTree = true)
                .fetchSemanticsNodes().isNotEmpty()
        }
    }

    private fun waitForVerificationCode(phone: String): String {
        repeat(40) {
            val response = get("http://${QaEnvironment.host}:19099/emulator/v1/projects/${QaEnvironment.projectId}/verificationCodes")
            val codes = JSONObject(response).optJSONArray("verificationCodes")
            for (index in (codes?.length() ?: 0) - 1 downTo 0) {
                val entry = codes?.getJSONObject(index) ?: continue
                if (entry.optString("phoneNumber") == phone) return entry.getString("code")
            }
            Thread.sleep(250)
        }
        error("No local OTP for $phone")
    }

    private fun markPaid(invoiceId: String) {
        val request = Request.Builder()
            .url("http://${QaEnvironment.host}:18790/qa/pay")
            .post(JSONObject(mapOf("invoice_id" to invoiceId)).toString().toRequestBody("application/json".toMediaType()))
            .build()
        httpClient.newCall(request).execute().use { assertTrue("Local QPay payment control failed", it.isSuccessful) }
    }

    private fun setResponseDrop(enabled: Boolean) {
        val request = Request.Builder()
            .url("${QaEnvironment.backendUrl}/qa/drop-checkout-responses")
            .post(JSONObject(mapOf("enabled" to enabled)).toString().toRequestBody("application/json".toMediaType()))
            .build()
        httpClient.newCall(request).execute().use { assertTrue("Local response-drop control failed", it.isSuccessful) }
    }

    private fun get(url: String): String {
        val response = httpClient.newCall(Request.Builder().url(url).get().build()).execute()
        response.use {
            assertTrue("QA endpoint failed: $url", it.isSuccessful)
            return requireNotNull(it.body).string()
        }
    }
}
