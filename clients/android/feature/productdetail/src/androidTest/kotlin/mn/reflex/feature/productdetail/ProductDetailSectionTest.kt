package mn.reflex.feature.productdetail

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.test.ext.junit.runners.AndroidJUnit4
import mn.reflex.core.domain.model.Product
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class ProductDetailSectionTest {

    @get:Rule
    val composeRule = createComposeRule()

    @Test
    fun collapsibleDetailSection_collapsedByDefault_andTogglesOpenAndClosed() {
        composeRule.mainClock.autoAdvance = true
        var expanded by mutableStateOf(false)
        composeRule.setContent {
            CollapsibleDetailSection(
                title = "ДЭЛГЭРЭНГҮЙ",
                summary = "Дэлгэрэнгүй мэдээлэл үзэх",
                expanded = expanded,
                onExpandedChange = { expanded = it },
                headerTag = ProductDetailTestTags.DESCRIPTION_HEADER,
                contentTag = ProductDetailTestTags.DESCRIPTION_CONTENT
            ) {
                androidx.compose.material3.Text("Body")
            }
        }

        composeRule.assertNodeWithTagDoesNotExist(ProductDetailTestTags.DESCRIPTION_CONTENT)
        composeRule.onNodeWithTag(ProductDetailTestTags.DESCRIPTION_HEADER).performClick()
        composeRule.waitForIdle()
        composeRule.runOnIdle {
            assertTrue(expanded)
        }
        composeRule.onNodeWithTag(ProductDetailTestTags.DESCRIPTION_HEADER).performClick()
        composeRule.waitForIdle()
        composeRule.runOnIdle {
            assertTrue(!expanded)
        }
    }

    @Test
    fun recommendationsSection_notRendered_whenRecommendationsEmpty() {
        composeRule.mainClock.autoAdvance = true
        composeRule.setContent {
            RecommendationsCollapsibleSection(
                recommendations = emptyList(),
                expanded = false,
                onExpandedChange = {},
                onProductClick = {}
            )
        }

        composeRule.assertNodeWithTagDoesNotExist(ProductDetailTestTags.RECOMMENDATIONS_HEADER)
        composeRule.assertNodeWithTagDoesNotExist(ProductDetailTestTags.RECOMMENDATIONS_CONTENT)
    }

    @Test
    fun recommendationsSection_collapsedByDefault_whenRecommendationsExist() {
        composeRule.mainClock.autoAdvance = true
        var expanded by mutableStateOf(false)
        composeRule.setContent {
            RecommendationsCollapsibleSection(
                recommendations = Product.samples.take(1),
                expanded = expanded,
                onExpandedChange = { expanded = it },
                onProductClick = {}
            )
        }

        composeRule.onNodeWithTag(ProductDetailTestTags.RECOMMENDATIONS_HEADER).assertIsDisplayed()
        composeRule.assertNodeWithTagDoesNotExist(ProductDetailTestTags.RECOMMENDATIONS_CONTENT)
        composeRule.onNodeWithTag(ProductDetailTestTags.RECOMMENDATIONS_HEADER).performClick()
        composeRule.waitForIdle()
        composeRule.runOnIdle {
            assertTrue(expanded)
        }
    }

    @Test
    fun reviewSection_showsWriteReviewCta_whenHeaderHidden_forEligibleUser() {
        var onWriteReviewCalled = false
        composeRule.setContent {
            ReviewSection(
                uiState = ProductDetailUiState(
                    isAuthenticated = true,
                    hasReviewed = false
                ),
                showHeader = false,
                onWriteReview = { onWriteReviewCalled = true }
            )
        }

        composeRule.onNodeWithText("Сэтгэгдэл бичих").assertIsDisplayed().performClick()
        composeRule.runOnIdle {
            assertTrue(onWriteReviewCalled)
        }
    }

    @Test
    fun writeReviewSheet_usesIosMatchedLabelsAndPlaceholders() {
        composeRule.setContent {
            WriteReviewSheetContent(
                rating = 0,
                onRatingChange = {},
                title = "",
                onTitleChange = {},
                comment = "",
                onCommentChange = {},
                isSubmitting = false,
                isVerifiedPurchase = false,
                onSubmit = {},
                onDismiss = {}
            )
        }

        composeRule.onNodeWithText("Сэтгэгдэл бичих").assertIsDisplayed()
        composeRule.onNodeWithText("Бүтээгдэхүүнийг үнэлнэ үү").assertIsDisplayed()
        composeRule.onNodeWithText("Гарчиг (заавал биш)").assertIsDisplayed()
        composeRule.onNodeWithText("Товч дүгнэлт...").assertIsDisplayed()
        composeRule.onNodeWithText("Сэтгэгдэл (заавал биш)").assertIsDisplayed()
        composeRule.onNodeWithText("0/500").assertIsDisplayed()
        composeRule.onNodeWithText("ИЛГЭЭХ").assertIsDisplayed()
    }
}

private fun androidx.compose.ui.test.junit4.ComposeContentTestRule.assertNodeWithTagDoesNotExist(tag: String) {
    assertTrue(onAllNodesWithTag(tag).fetchSemanticsNodes().isEmpty())
}
