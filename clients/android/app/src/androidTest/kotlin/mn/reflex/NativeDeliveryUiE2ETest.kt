package mn.reflex

import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertTextEquals
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDisplayed
import androidx.compose.ui.test.isEnabled
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.printToString
import androidx.compose.ui.test.swipeUp
import androidx.test.core.app.ActivityScenario
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.DocumentSnapshot
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.Source
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.tasks.await
import mn.reflex.core.data.local.CartDataStore
import mn.reflex.core.data.local.UserPreferencesDataStore
import mn.reflex.core.data.session.CheckoutSessionStore
import mn.reflex.core.network.NetworkModule
import mn.reflex.core.network.QaEnvironment
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Runner contract:
 * 1. Start from cleared app data and fresh QA fixtures, then run phase1 only.
 * 2. Force-stop mn.reflex.qa without clearing data, then run phase2 only.
 * 3. Without clearing app data, run phase3 to switch accounts through Profile.
 * 4. Clear app data, then run wrongAccountOtp only using its distinct phones.
 *
 * Each method must be a separate instrumentation invocation. A force-stop also
 * stops the instrumentation process, so phase1 and phase2 cannot share a run.
 */
@RunWith(AndroidJUnit4::class)
class NativeDeliveryUiE2ETest {
    @get:Rule
    val compose = createEmptyComposeRule()

    private val context: Context = ApplicationProvider.getApplicationContext()
    private val auth by lazy { FirebaseAuth.getInstance() }
    private val firestore by lazy { FirebaseFirestore.getInstance() }
    private val httpClient by lazy { NetworkModule.provideOkHttpClient() }
    private val preferences by lazy { UserPreferencesDataStore(context, Dispatchers.IO) }

    @Test
    fun phase1FreshGuestCompletesNativeDeliveryOtpAndCreatesInvoice() {
        requireQaStack()
        assertEquals(null, auth.currentUser)
        assertEquals(null, CheckoutSessionStore(context).pendingSession.value)

        ActivityScenario.launch<MainActivity>(productIntent()).use { scenario ->
            addQaDressToCart(color = "red")
            openCartCheckout(scenario)
            fillDeliveryAddress()
            verifyCheckoutPhone("88001521")

            waitForEnabledTag("checkout-pay")
            compose.onNodeWithTag("checkout-pay").performClick()
            waitForTag("qpay-payment-screen", 30_000)

            val session = requireNotNull(CheckoutSessionStore(context).pendingSession.value)
            val uid = requireNotNull(auth.currentUser).uid
            val order = order(session.orderId)
            assertEquals(uid, order.getString("userId"))
            assertEquals("delivery", order.getString("deliveryOption"))
            assertEquals("red", orderItem(order)["color"])
            assertDeliveryAddress(order)

            runBlocking {
                assertEquals("88001521", preferences.lastCheckoutPhone.first())
                assertEquals("Баянзүрх", preferences.lastCheckoutDistrict.first())
                assertEquals(1, preferences.lastCheckoutDistrictId.first())
                assertEquals("2-р хороо", preferences.lastCheckoutKhoroo.first())
                assertEquals(12, preferences.lastCheckoutHorooId.first())
                assertEquals("QA 24-р байр", preferences.lastCheckoutBuilding.first())
                assertEquals("2-р орц, 5 давхар, 18 тоот", preferences.lastCheckoutApartment.first())
            }

            state.edit()
                .putString("uid", uid)
                .putString("order_id", session.orderId)
                .putString("invoice_id", session.invoice.invoiceId)
                .commit()
            reportQaEvidence("ANDROID_DELIVERY_UI_ORDER=${session.orderId}")
            reportQaEvidence("ANDROID_DELIVERY_UI_INVOICE=${session.invoice.invoiceId}")
        }
    }

    @Test
    fun phase2AfterExternalForceStopRestoresAddressColorAndPaidOrderHistory() {
        requireQaStack()
        val expectedUid = requireNotNull(state.getString("uid", null))
        val expectedOrderId = requireNotNull(state.getString("order_id", null))
        val expectedInvoiceId = requireNotNull(state.getString("invoice_id", null))
        assertEquals(expectedUid, requireNotNull(auth.currentUser).uid)

        runBlocking {
            assertEquals("red", CartDataStore(context).cartItems.first().single().color)
            assertEquals("Баянзүрх", preferences.lastCheckoutDistrict.first())
            assertEquals("2-р хороо", preferences.lastCheckoutKhoroo.first())
            assertEquals("QA 24-р байр", preferences.lastCheckoutBuilding.first())
            assertEquals("2-р орц, 5 давхар, 18 тоот", preferences.lastCheckoutApartment.first())
        }

        ActivityScenario.launch(MainActivity::class.java).use {
            waitForTag("bottom-nav-Сагс")
            compose.onNodeWithTag("bottom-nav-Сагс").performClick()
            waitForText("M размер · red")
            compose.onNodeWithText("M размер · red").assertIsDisplayed()
            waitForTag("cart-delivery-delivery")
            compose.onNodeWithTag("cart-checkout").performClick()
            waitForTag("checkout-delivery-delivery")

            bringIntoView(hasTestTag("checkout-address"))
            compose.onNodeWithTag("checkout-address").performClick()
            waitForText("Баянзүрх")
            waitForText("2-р хороо")
            assertCheckoutFieldValue(0, "Байр, гудамж", "QA 24-р байр")
            assertCheckoutFieldValue(1, "Орц", "2")
            assertCheckoutFieldValue(2, "Давхар", "5")
            assertCheckoutFieldValue(3, "Тоот", "18")
            waitForEnabledTag("checkout-pay")
            compose.onNodeWithTag("checkout-pay").performClick()
            waitForTag("qpay-payment-screen", 30_000)

            val restored = requireNotNull(CheckoutSessionStore(context).pendingSession.value)
            assertEquals(expectedOrderId, restored.orderId)
            assertEquals(expectedInvoiceId, restored.invoice.invoiceId)
            assertEquals("delivery", restored.deliveryOption)
            markPaid(expectedInvoiceId)
            waitForTag("order-confirmation-screen", 30_000)
            compose.onNodeWithText("Захиалга амжилттай!", useUnmergedTree = true).assertIsDisplayed()
            compose.onNodeWithText("ДУУСГАХ").performClick()
            waitForTag("bottom-nav-Профайл")
            compose.onNodeWithTag("bottom-nav-Профайл").performClick()
            waitForText("Захиалгууд")
            compose.onNodeWithText("Захиалгууд").performClick()
            val shortOrderId = "#${expectedOrderId.take(8).uppercase()}"
            waitForText(shortOrderId)
            compose.onNodeWithText(shortOrderId).performClick()
            waitForText("QA Dress")
            compose.onNodeWithText(shortOrderId).assertIsDisplayed()
            waitForText("Төлсөн дүн")
            assertEquals(expectedUid, requireNotNull(auth.currentUser).uid)
            assertEquals(expectedUid, order(expectedOrderId).getString("userId"))
            reportQaEvidence("ANDROID_DELIVERY_UI_HISTORY_ORDER=$expectedOrderId")
        }
    }

    @Test
    fun phase3ProfileAccountSwitchIsolatesPaidOrderHistory() {
        requireQaStack()
        val accountAUid = requireNotNull(state.getString("uid", null))
        val accountAOrderId = requireNotNull(state.getString("order_id", null))
        val accountAShortOrderId = "#${accountAOrderId.take(8).uppercase()}"
        assertEquals(accountAUid, requireNotNull(auth.currentUser).uid)
        val accountAOrder = order(accountAOrderId)
        assertEquals(accountAUid, accountAOrder.getString("userId"))
        assertEquals("paid", accountAOrder.getString("paymentStatus"))

        ActivityScenario.launch<MainActivity>(productIntent()).use { scenario ->
            waitForTag("product-scroll")
            scenario.onActivity { activity -> activity.onBackPressedDispatcher.onBackPressed() }
            waitForTag("bottom-nav-Профайл")
            compose.onNodeWithTag("bottom-nav-Профайл").performClick()
            waitForText("Захиалгууд")
            compose.onNodeWithText("Захиалгууд").performClick()
            waitForText(accountAShortOrderId)
            compose.onNodeWithText(accountAShortOrderId).assertIsDisplayed()
            scenario.onActivity { activity -> activity.onBackPressedDispatcher.onBackPressed() }
            bringIntoView(hasText("Гарах"))
            compose.onNodeWithText("Гарах").performClick()
            compose.waitUntil(20_000) { auth.currentUser == null }
            waitForText("Нэвтрэх")
            compose.waitUntil(20_000) {
                CheckoutSessionStore(context).pendingSession.value == null && runBlocking {
                    UserPreferencesDataStore(context, Dispatchers.IO)
                        .lastVerifiedCheckoutPhoneUserId.first().isEmpty()
                }
            }
            assertEquals(null, auth.currentUser)
            assertEquals(null, CheckoutSessionStore(context).pendingSession.value)
            runBlocking {
                assertTrue("Logout must clear the account cart", CartDataStore(context).cartItems.first().isEmpty())
                val cleared = UserPreferencesDataStore(context, Dispatchers.IO)
                assertEquals("", cleared.lastCheckoutPhone.first())
                assertEquals("", cleared.lastVerifiedCheckoutPhone.first())
                assertEquals(0L, cleared.lastVerifiedCheckoutPhoneAtMs.first())
                assertEquals("", cleared.lastVerifiedCheckoutPhoneUserId.first())
                assertEquals("", cleared.lastCheckoutDistrict.first())
                assertEquals(null, cleared.lastCheckoutDistrictId.first())
                assertEquals("", cleared.lastCheckoutKhoroo.first())
                assertEquals(null, cleared.lastCheckoutHorooId.first())
                assertEquals("", cleared.lastCheckoutBuilding.first())
                assertEquals("", cleared.lastCheckoutApartment.first())
            }

            val invoicesBefore = qpayInvoices()
            scenario.onActivity { activity ->
                activity.startActivity(productIntent().setFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP))
            }
            addQaDressToCart(color = "black")
            openCartCheckout(scenario)
            fillDeliveryAddress()
            verifyCheckoutPhone("88001524")
            val accountBUid = requireNotNull(auth.currentUser).uid
            assertNotEquals("Checkout must sign in the new account", accountAUid, accountBUid)
            assertEquals("+97688001524", requireNotNull(auth.currentUser).phoneNumber)
            waitForEnabledTag("checkout-pay")
            compose.onNodeWithTag("checkout-pay").performClick()
            waitForTag("qpay-payment-screen", 30_000)
            val session = requireNotNull(CheckoutSessionStore(context).pendingSession.value)
            assertNotEquals(accountAOrderId, session.orderId)
            assertEquals(setOf(session.invoice.invoiceId), qpayInvoices() - invoicesBefore)
            val accountBOrder = order(session.orderId)
            assertEquals(accountBUid, accountBOrder.getString("userId"))
            assertEquals("delivery", accountBOrder.getString("deliveryOption"))
            assertEquals("black", orderItem(accountBOrder)["color"])
            assertDeliveryAddress(accountBOrder)

            markPaid(session.invoice.invoiceId)
            waitForTag("order-confirmation-screen", 30_000)
            compose.onNodeWithText("Захиалга амжилттай!", useUnmergedTree = true).assertIsDisplayed()
            compose.onNodeWithText("ДУУСГАХ").performClick()
            waitForTag("bottom-nav-Профайл")
            compose.onNodeWithTag("bottom-nav-Профайл").performClick()
            waitForText("Захиалгууд")
            compose.onNodeWithText("Захиалгууд").performClick()
            val accountBShortOrderId = "#${session.orderId.take(8).uppercase()}"
            assertNotEquals(accountAShortOrderId, accountBShortOrderId)
            waitForText(accountBShortOrderId)
            compose.onNodeWithText(accountBShortOrderId).assertIsDisplayed()
            assertTrue(
                "Account B history must not contain account A's paid order",
                compose.onAllNodes(hasText(accountAShortOrderId), useUnmergedTree = true)
                    .fetchSemanticsNodes().isEmpty()
            )
            val accountBOrderIds = runBlocking {
                firestore.collection("orders").whereEqualTo("userId", accountBUid)
                    .get(Source.SERVER).await().documents.map { it.id }.toSet()
            }
            assertEquals(setOf(session.orderId), accountBOrderIds)
            compose.onNodeWithText(accountBShortOrderId).performClick()
            waitForText("QA Dress")
            compose.onNodeWithText(accountBShortOrderId).assertIsDisplayed()
            waitForText("Төлсөн дүн")
            assertEquals(accountBUid, requireNotNull(auth.currentUser).uid)
            assertEquals("paid", order(session.orderId).getString("paymentStatus"))
            reportQaEvidence("ANDROID_DELIVERY_UI_ACCOUNT_SWITCH_UID=$accountBUid")
            reportQaEvidence("ANDROID_DELIVERY_UI_ACCOUNT_SWITCH_ORDER=${session.orderId}")
        }
    }

    @Test
    fun wrongAccountOtpKeepsSignedInUidAndCreatesNoInvoice() {
        requireQaStack()
        assertEquals(null, auth.currentUser)
        val invoicesBefore = qpayInvoices()

        ActivityScenario.launch<MainActivity>(productIntent()).use { scenario ->
            addQaDressToCart(color = "black")
            openCartCheckout(scenario)
            fillDeliveryAddress()
            verifyCheckoutPhone("88001522")
            val originalUid = requireNotNull(auth.currentUser).uid

            replaceTaggedText("checkout-phone", "88001523")
            waitForEnabledTag("checkout-send-otp")
            compose.onNodeWithTag("checkout-send-otp").performClick()
            val wrongAccountCode = waitForVerificationCode("+97688001523")
            waitForTag("checkout-otp")
            compose.onNodeWithTag("checkout-otp").performTextInput(wrongAccountCode)
            waitForEnabledTag("checkout-verify-otp")
            compose.onNodeWithTag("checkout-verify-otp").performClick()
            waitForText("Код буруу байна")

            waitForEnabledTag("checkout-pay")
            compose.onNodeWithTag("checkout-pay").performClick()
            waitForText("Дугаараа баталгаажуулна уу")

            assertEquals(originalUid, requireNotNull(auth.currentUser).uid)
            assertEquals(null, CheckoutSessionStore(context).pendingSession.value)
            assertEquals(invoicesBefore, qpayInvoices())
            assertFalse(hasTag("qpay-payment-screen"))
            reportQaEvidence("ANDROID_DELIVERY_UI_WRONG_ACCOUNT_UID=$originalUid")
        }
    }

    private val state
        get() = context.getSharedPreferences("android_qa_native_delivery_ui", Context.MODE_PRIVATE)

    private fun requireQaStack() {
        assertTrue("Instrumentation must use the isolated QA build", QaEnvironment.enabled)
        assertEquals("demo-reflex-release-qa", QaEnvironment.projectId)
        assertEquals("10.0.2.2", QaEnvironment.host)
        assertTrue(QaEnvironment.backendUrl.startsWith("http://10.0.2.2:"))
    }

    private fun productIntent() = Intent(
        Intent.ACTION_VIEW,
        Uri.parse("reflex://product/qa-dress"),
        context,
        MainActivity::class.java
    ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)

    private fun addQaDressToCart(color: String) {
        waitForTag("product-scroll")
        waitForTag("product-size-M-selected")
        scrollProductToAndClick("product-color-$color")
        waitForTag("product-color-$color-selected")
        scrollProductToAndClick("product-add-to-cart")
        waitForText("Сагсанд нэмэгдлээ", 10_000)
    }

    private fun openCartCheckout(scenario: ActivityScenario<MainActivity>) {
        scenario.onActivity { activity -> activity.onBackPressedDispatcher.onBackPressed() }
        waitForTag("bottom-nav-Сагс")
        compose.onNodeWithTag("bottom-nav-Сагс").performClick()
        waitForTag("cart-delivery-delivery")
        compose.onNodeWithTag("cart-checkout").performClick()
        waitForTag("checkout-delivery-delivery")
    }

    private fun fillDeliveryAddress() {
        bringIntoView(hasTestTag("checkout-address"))
        compose.onNodeWithTag("checkout-address").performClick()
        clickCheckoutText("Дүүрэг сонгох")
        waitForText("Баянзүрх")
        compose.onNodeWithText("Баянзүрх").performClick()
        clickCheckoutText("Хороо сонгох")
        waitForText("2-р хороо")
        compose.onNodeWithText("2-р хороо").performClick()
        enterCheckoutField(0, "Байр, гудамж", "QA 24-р байр")
        enterCheckoutField(1, "Орц", "2")
        enterCheckoutField(2, "Давхар", "5")
        enterCheckoutField(3, "Тоот", "18")
    }

    private fun verifyCheckoutPhone(phone: String) {
        if (!hasTag("checkout-phone")) {
            bringIntoView(hasTestTag("checkout-recipient"))
            compose.onNodeWithTag("checkout-recipient").performClick()
        }
        bringIntoView(hasTestTag("checkout-phone"))
        compose.onNodeWithTag("checkout-phone").performTextInput(phone)
        waitForEnabledTag("checkout-send-otp")
        compose.onNodeWithTag("checkout-send-otp").performClick()
        val code = waitForVerificationCode("+976$phone")
        waitForTag("checkout-otp")
        compose.onNodeWithTag("checkout-otp").performTextInput(code)
        waitForEnabledTag("checkout-verify-otp")
        compose.onNodeWithTag("checkout-verify-otp").performClick()
        compose.waitUntil(20_000) {
            !hasTag("checkout-otp") &&
                compose.onAllNodes(hasText("Баталгаажсан"), useUnmergedTree = true)
                    .fetchSemanticsNodes().isNotEmpty()
        }
        assertNotNull("OTP did not establish a Firebase user", auth.currentUser)
    }

    private fun clickCheckoutText(text: String) {
        bringIntoView(hasText(text))
        compose.onNodeWithText(text).performClick()
    }

    private fun enterCheckoutField(index: Int, title: String, value: String) {
        bringIntoView(hasText(title))
        compose.onAllNodes(hasSetTextAction(), useUnmergedTree = true)[index].performTextInput(value)
    }

    private fun assertCheckoutFieldValue(index: Int, title: String, value: String) {
        bringIntoView(hasText(title))
        compose.onAllNodes(hasSetTextAction(), useUnmergedTree = true)[index].assertTextEquals(value)
    }

    private fun replaceTaggedText(tag: String, value: String) {
        bringIntoView(hasTestTag(tag))
        compose.onNodeWithTag(tag).performTextReplacement(value)
    }

    private fun bringIntoView(matcher: SemanticsMatcher) {
        try {
            compose.waitUntil(20_000) {
                compose.onAllNodes(matcher, useUnmergedTree = true).fetchSemanticsNodes().isNotEmpty()
            }
            val node = compose.onNode(matcher, useUnmergedTree = true)
            if (!node.isDisplayed()) node.performScrollTo()
            compose.waitUntil(5_000) { node.isDisplayed() }
        } catch (error: Throwable) {
            throw AssertionError(
                "Node did not become visible through semantic scrolling: $matcher\n${compose.onRoot(useUnmergedTree = true).printToString()}",
                error
            )
        }
    }

    private fun scrollProductToAndClick(tag: String) {
        repeat(5) {
            if (!hasDisplayedTag(tag)) {
                compose.onNodeWithTag("product-scroll").performTouchInput {
                    swipeUp(startY = height * 0.75f, endY = height * 0.35f, durationMillis = 1_000)
                }
                compose.waitForIdle()
            }
        }
        compose.onNodeWithTag(tag).assertIsDisplayed().performClick()
    }

    private fun waitForTag(tag: String, timeoutMs: Long = 20_000) {
        try {
            compose.waitUntil(timeoutMs) { hasTag(tag) }
        } catch (error: Throwable) {
            throw AssertionError("Missing Compose tag $tag. Tree:\n${compose.onRoot(useUnmergedTree = true).printToString()}", error)
        }
    }

    private fun waitForText(text: String, timeoutMs: Long = 20_000) {
        compose.waitUntil(timeoutMs) {
            compose.onAllNodes(hasText(text), useUnmergedTree = true).fetchSemanticsNodes().isNotEmpty()
        }
    }

    private fun waitForEnabledTag(tag: String, timeoutMs: Long = 20_000) {
        bringIntoView(hasTestTag(tag))
        compose.waitUntil(timeoutMs) {
            compose.onAllNodes(hasTestTag(tag).and(isEnabled()), useUnmergedTree = true)
                .fetchSemanticsNodes().isNotEmpty()
        }
    }

    private fun hasTag(tag: String): Boolean =
        compose.onAllNodes(hasTestTag(tag), useUnmergedTree = true).fetchSemanticsNodes().isNotEmpty()

    private fun hasDisplayedTag(tag: String): Boolean =
        hasTag(tag) && compose.onNodeWithTag(tag).isDisplayed()

    private fun waitForVerificationCode(phone: String): String {
        repeat(40) {
            val response = get("http://${QaEnvironment.host}:19099/emulator/v1/projects/${QaEnvironment.projectId}/verificationCodes")
            val codes = JSONObject(response).optJSONArray("verificationCodes")
            for (index in (codes?.length() ?: 0) - 1 downTo 0) {
                val entry = codes?.getJSONObject(index)
                if (entry?.optString("phoneNumber") == phone) return entry.getString("code")
            }
            Thread.sleep(250)
        }
        error("No local OTP for $phone")
    }

    private fun order(orderId: String): DocumentSnapshot = runBlocking {
        firestore.collection("orders").document(orderId).get().await()
    }

    private fun orderItem(order: DocumentSnapshot): Map<String, Any?> {
        @Suppress("UNCHECKED_CAST")
        return (requireNotNull(order.get("items")) as List<Map<String, Any?>>).single()
    }

    private fun assertDeliveryAddress(order: DocumentSnapshot) {
        @Suppress("UNCHECKED_CAST")
        val address = requireNotNull(order.get("deliveryAddress")) as Map<String, Any?>
        assertEquals("Баянзүрх", address["district"])
        assertEquals(1L, address["districtId"])
        assertEquals("2-р хороо", address["khoroo"])
        assertEquals(12L, address["horooId"])
        assertEquals("QA 24-р байр", address["building"])
        assertEquals("2-р орц, 5 давхар, 18 тоот", address["apartment"])
        assertEquals("Улаанбаатар, Баянзүрх, 2-р хороо, QA 24-р байр, 2-р орц, 5 давхар, 18 тоот", address["formatted"])
    }

    private fun qpayInvoices(): Set<String> {
        val entries = JSONArray(get("http://${QaEnvironment.host}:18790/qa/invoices"))
        return buildSet {
            for (index in 0 until entries.length()) add(entries.getJSONObject(index).getString("id"))
        }
    }

    private fun markPaid(invoiceId: String) {
        val request = Request.Builder()
            .url("http://${QaEnvironment.host}:18790/qa/pay")
            .post(JSONObject(mapOf("invoice_id" to invoiceId)).toString().toRequestBody("application/json".toMediaType()))
            .build()
        httpClient.newCall(request).execute().use {
            assertTrue("Local QPay payment control failed", it.isSuccessful)
        }
    }

    private fun get(url: String): String {
        val response = httpClient.newCall(Request.Builder().url(url).get().build()).execute()
        response.use {
            assertTrue("QA endpoint failed: $url", it.isSuccessful)
            return requireNotNull(it.body).string()
        }
    }
}
