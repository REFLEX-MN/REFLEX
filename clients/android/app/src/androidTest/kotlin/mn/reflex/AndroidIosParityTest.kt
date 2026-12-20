package mn.reflex

import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.test.core.app.ActivityScenario
import androidx.test.core.app.ApplicationProvider
import androidx.test.platform.app.InstrumentationRegistry
import mn.reflex.core.network.QaEnvironment
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import java.io.File

/** Exercises the customer navigation and captures native UI against the local QA catalog. */
class AndroidIosParityTest {
    @get:Rule val compose = createEmptyComposeRule()
    private val context = ApplicationProvider.getApplicationContext<android.content.Context>()

    @Test fun preorderPickupConfirmsBeforeCheckout() {
        assertTrue(QaEnvironment.enabled)
        // This product is seeded only in demo-reflex-release-qa by the parity runner.
        val intent = Intent(Intent.ACTION_VIEW, Uri.parse("reflex://product/qa-parity-preorder"), context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        ActivityScenario.launch<MainActivity>(intent).use {
            waitTag("product-size-M-selected")
            selectBlack()
            capture("preorder-product")
            compose.onNodeWithTag("product-pickup").performClick()
            waitText("Үргэлжлүүлэх")
            compose.onNodeWithTag("checkout-pay").assertDoesNotExist()
            capture("preorder-confirm")
            compose.onNodeWithText("Үргэлжлүүлэх").performClick()
            waitTag("checkout-delivery-pickup")
            capture("preorder-pickup")
        }
    }

    @Test fun directPurchaseUsesSavedDeliveryAndExplicitPickup() {
        assertTrue(QaEnvironment.enabled)
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            fun product() {
                tab("Дэлгүүр")
                compose.waitUntil(30_000) {
                    compose.onAllNodes(hasText("QA CATEGORY", substring = true) or hasText("QA Dress"))
                        .fetchSemanticsNodes().isNotEmpty()
                }
                if (compose.onAllNodes(hasText("QA CATEGORY", substring = true)).fetchSemanticsNodes().isNotEmpty()) {
                    compose.onNodeWithText("QA CATEGORY", substring = true).performClick()
                }
                waitText("QA Dress")
                compose.onNodeWithText("QA Dress").performClick()
                waitTag("product-size-M-selected")
                if (compose.onAllNodes(hasTestTag("product-color-black")).fetchSemanticsNodes().isNotEmpty()) {
                    selectBlack()
                }
                waitTag("product-color-black-selected")
            }
            fun back() = scenario.onActivity { it.onBackPressedDispatcher.onBackPressed() }

            product()
            compose.onNodeWithTag("product-add-to-cart").performClick()
            waitText("Сагсанд нэмэгдлээ")
            back()
            tab("Сагс")
            waitTag("cart-change-delivery")
            compose.onNodeWithTag("cart-change-delivery").performClick()
            compose.onNodeWithText("Хүргэлт · 6,000₮").performClick()
            waitTag("cart-delivery-delivery")
            product()
            capture("direct-product")
            compose.onNodeWithTag("product-pickup").performClick()
            waitTag("checkout-delivery-pickup")
            compose.onNodeWithTag("checkout-address").assertTextContains("ДЭЛГҮҮРЭЭС АВАХ")
            compose.onNodeWithText("Хаягаа оруулна уу").assertDoesNotExist()
            capture("direct-pickup")
            back()
            waitTag("product-buy-now")
            compose.onNodeWithTag("product-buy-now").performClick()
            waitTag("checkout-delivery-delivery")
            compose.onNodeWithTag("checkout-address").assertExists()
            capture("direct-delivery")
            back()
            back()
            tab("Сагс")
            waitTag("cart-change-delivery")
            compose.onNodeWithText("QA Dress").assertExists()
            compose.onNodeWithTag("cart-change-delivery").performClick()
            compose.onNodeWithTag("cart-select-pickup").performClick()
            waitTag("cart-delivery-pickup")
            product()
            compose.onNodeWithTag("product-buy-now").performClick()
            waitTag("checkout-delivery-pickup")
            capture("direct-saved-pickup")
        }
    }

    @Test fun browseSaveCartAndCheckout() {
        assertTrue(QaEnvironment.enabled)
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            waitTag("bottom-nav-Нүүр")
            waitText("QA Coat")
            capture("home")
            tab("Дэлгүүр")
            waitText("QA CATEGORY")
            capture("shop")
            compose.onNodeWithText("QA CATEGORY", substring = true).performClick()
            waitText("QA Dress")
            capture("category")
            compose.onNodeWithText("QA Dress").performClick()
            waitTag("product-scroll")
            capture("product")
            compose.onNodeWithTag("product-size-M-selected").assertExists()
            selectBlack()
            capture("product-options")
            compose.onNodeWithTag("product-add-to-cart").performClick()
            waitText("Сагсанд нэмэгдлээ")
            scenario.onActivity { it.onBackPressedDispatcher.onBackPressed() }
            tab("Сагс")
            waitTag("cart-checkout")
            capture("cart")
            compose.onNodeWithTag("cart-checkout").performClick()
            waitTag("checkout-pay")
            capture("checkout")
            compose.onNodeWithTag("checkout-recipient").performClick()
            waitTag("checkout-phone")
            capture("checkout-recipient")
            scenario.onActivity { it.onBackPressedDispatcher.onBackPressed() }
            tab("Хайх")
            capture("search")
            tab("Профайл")
            waitText("Тавтай морил")
            capture("profile")
            compose.onNodeWithText("Нэвтрэх").performClick()
            waitText("Утасны дугаараа оруулна уу")
            capture("login")
            compose.onNodeWithContentDescription("Хаах").performClick()
            waitText("Тавтай морил")
            compose.onNodeWithText("Хадгалсан").performClick()
            capture("favorites-empty")
            scenario.onActivity { it.onBackPressedDispatcher.onBackPressed() }
            compose.onNodeWithText("Тохиргоо").performClick()
            waitText("Мэдэгдэл")
            capture("settings")
            compose.onNodeWithText("Цагаан").performClick()
            capture("settings-light")
            compose.onNodeWithText("Хар").performClick()
            scenario.onActivity { it.onBackPressedDispatcher.onBackPressed() }
            compose.onNodeWithText("Хаяг").performClick()
            waitText("Дүүрэг")
            capture("address")
        }
    }

    private fun selectBlack() {
        // The color row is horizontally scrollable; scroll its vertical parent first.
        compose.onNodeWithTag("product-scroll").performTouchInput { swipeUp() }
        compose.onNodeWithTag("product-color-black").assertIsDisplayed().performClick()
        waitTag("product-color-black-selected")
    }

    private fun tab(label: String) {
        waitTag("bottom-nav-$label")
        compose.onNodeWithTag("bottom-nav-$label").performClick()
        compose.waitForIdle()
    }
    private fun waitTag(tag: String) = compose.waitUntil(30_000) {
        compose.onAllNodes(hasTestTag(tag), useUnmergedTree = true).fetchSemanticsNodes().isNotEmpty()
    }
    private fun waitText(text: String) = compose.waitUntil(30_000) {
        compose.onAllNodes(hasText(text, substring = true), useUnmergedTree = true).fetchSemanticsNodes().isNotEmpty()
    }
    private fun capture(name: String) {
        compose.waitForIdle()
        // Allow Coil to finish loading the local fixture after navigation settles.
        Thread.sleep(3500)
        compose.mainClock.advanceTimeBy(1500)
        compose.waitForIdle()
        compose.onAllNodes(isRoot()).onLast().captureToImage()
        Thread.sleep(500)
        val directory = File(context.getExternalFilesDir(null), "parity").apply { mkdirs() }
        val bitmap = InstrumentationRegistry.getInstrumentation().uiAutomation.takeScreenshot()
        File(directory, "android-$name.png").outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
        bitmap.recycle()
    }
}
