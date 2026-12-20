package mn.reflex.core.designsystem.component

import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class CustomerWindowLayoutTest {
    @Test
    fun phoneWithoutFoldUsesOneStackedPane() {
        val size = IntSize(360, 680)
        val panes = foldPanes(size, IntOffset.Zero, null, 8)

        assertEquals(listOf(IntRect(0, 0, 360, 680)), panes)
        assertNull(productPanes(size, panes, false, 160, 720).media)
    }

    @Test
    fun wideWindowWithoutFoldSplitsAtLocalWidth() {
        val size = IntSize(800, 600)
        val panes = productPanes(size, foldPanes(size, IntOffset.Zero, null, 8), false, 160, 720)

        assertEquals(IntRect(0, 0, 400, 600), panes.media)
        assertEquals(IntRect(400, 0, 800, 600), panes.details)
    }

    @Test
    fun tabletopKeepsMediaAboveAndControlsBelowEvenAZeroHeightCrease() {
        val size = IntSize(360, 680)
        val fold = CustomerFold(IntRect(0, 340, 360, 340), horizontal = true)
        val panes = productPanes(size, foldPanes(size, IntOffset.Zero, fold, 8), true, 160, 720)

        assertEquals(IntRect(0, 0, 360, 332), panes.media)
        assertEquals(IntRect(0, 348, 360, 680), panes.details)
    }

    @Test
    fun occludingVerticalHingeRemainsOutsideBothPanes() {
        val size = IntSize(800, 600)
        val fold = CustomerFold(IntRect(390, 0, 410, 600), horizontal = false)
        val panes = productPanes(size, foldPanes(size, IntOffset.Zero, fold, 8), false, 160, 720)

        assertEquals(IntRect(0, 0, 382, 600), panes.media)
        assertEquals(IntRect(418, 0, 800, 600), panes.details)
    }

    @Test
    fun foldCoordinatesAccountForInsetsAndNestedPaneOrigin() {
        val fold = CustomerFold(IntRect(0, 340, 800, 360), horizontal = true)
        val panes = foldPanes(IntSize(360, 500), IntOffset(100, 40), fold, 8)

        assertEquals(IntRect(0, 0, 360, 292), panes[0])
        assertEquals(IntRect(0, 328, 360, 500), panes[1])
    }

    @Test
    fun shortLowerPaneFallsBackToScrollableStackAboveHinge() {
        val size = IntSize(360, 410)
        val fold = CustomerFold(IntRect(0, 340, 360, 340), horizontal = true)
        val panes = productPanes(size, foldPanes(size, IntOffset.Zero, fold, 8), true, 160, 720)

        assertNull(panes.media)
        assertEquals(IntRect(0, 0, 360, 332), panes.details)
    }

    @Test
    fun narrowSideFallsBackToLargerPaneWithoutCrossingHinge() {
        val size = IntSize(500, 600)
        val fold = CustomerFold(IntRect(100, 0, 110, 600), horizontal = false)
        val panes = productPanes(size, foldPanes(size, IntOffset.Zero, fold, 8), false, 160, 720)

        assertNull(panes.media)
        assertEquals(IntRect(118, 0, 500, 600), panes.details)
    }

    @Test
    fun foldOutsideResizedWindowDoesNotSplitIt() {
        val size = IntSize(360, 280)
        val fold = CustomerFold(IntRect(0, 340, 360, 340), horizontal = true)

        assertEquals(listOf(IntRect(0, 0, 360, 280)), foldPanes(size, IntOffset.Zero, fold, 8))
    }

    @Test
    fun formsPreferLowerPaneWhenBothHalvesHaveTheSameRoom() {
        val panes = listOf(IntRect(0, 0, 360, 332), IntRect(0, 348, 360, 680))

        assertEquals(panes[1], safePane(panes, horizontal = true))
    }

    @Test
    fun offCenterTabletopSheetHostStartsBelowTheHinge() {
        val fold = CustomerFold(IntRect(0, 250, 360, 250), horizontal = true)
        val pane = safePane(foldPanes(IntSize(360, 680), IntOffset.Zero, fold, 8), true)

        assertEquals(IntRect(0, 258, 360, 680), pane)
        assertEquals(422, pane.height)
    }

    @Test
    fun sheetHostUsesUpperPaneWhenKeyboardConsumesLowerPane() {
        val fold = CustomerFold(IntRect(0, 250, 360, 250), horizontal = true)
        val pane = safePane(foldPanes(IntSize(360, 360), IntOffset.Zero, fold, 8), true)

        assertEquals(IntRect(0, 0, 360, 242), pane)
    }

    @Test
    fun sheetHostCanStartToTheRightOfAVerticalHinge() {
        val fold = CustomerFold(IntRect(250, 0, 270, 680), horizontal = false)
        val pane = safePane(foldPanes(IntSize(800, 680), IntOffset.Zero, fold, 8), false)

        assertEquals(IntRect(278, 0, 800, 680), pane)
    }

    @Test
    fun crossingWideBreakpointChangesOnlyThePaneArrangement() {
        val narrow = IntSize(719, 680)
        val wide = IntSize(720, 680)

        assertNull(productPanes(narrow, foldPanes(narrow, IntOffset.Zero, null, 8), false, 160, 720).media)
        assertEquals(
            IntRect(0, 0, 360, 680),
            productPanes(wide, foldPanes(wide, IntOffset.Zero, null, 8), false, 160, 720).media
        )
    }

    @Test
    fun stackedDetailsOffsetExcludesGalleryWhenMovingToSplit() {
        val stacked = ProductScrollGeometry(split = false, galleryHeight = 320)
        val split = ProductScrollGeometry(split = true, galleryHeight = 0)
        val anchor = productScrollAnchor(stacked, 500, ProductScrollAnchor())

        assertEquals(ProductScrollAnchor(detailsOffset = 180), anchor)
        assertEquals(180, productScrollOffset(anchor, split))
        assertEquals(500, productScrollOffset(anchor, stacked))
    }

    @Test
    fun returningToStackAddsTheNewGalleryHeightToTheDetailsOffset() {
        val split = ProductScrollGeometry(split = true, galleryHeight = 0)
        val anchor = productScrollAnchor(split, 180, ProductScrollAnchor(detailsOffset = 80))

        assertEquals(420, productScrollOffset(anchor, ProductScrollGeometry(split = false, galleryHeight = 240)))
    }

    @Test
    fun galleryTopRoundTripDoesNotJumpToDetails() {
        val stacked = ProductScrollGeometry(split = false, galleryHeight = 320)
        val split = ProductScrollGeometry(split = true, galleryHeight = 0)
        val before = productScrollAnchor(stacked, 0, ProductScrollAnchor())
        val after = productScrollAnchor(split, productScrollOffset(before, split), before)

        assertNull(after.detailsOffset)
        assertEquals(0, productScrollOffset(after, stacked))
    }

    @Test
    fun partiallyScrolledGalleryKeepsItsFractionWhenItsHeightChanges() {
        val stacked = ProductScrollGeometry(split = false, galleryHeight = 320)
        val split = ProductScrollGeometry(split = true, galleryHeight = 0)
        val before = productScrollAnchor(stacked, 160, ProductScrollAnchor())
        val after = productScrollAnchor(split, 0, before)

        assertEquals(120, productScrollOffset(after, ProductScrollGeometry(split = false, galleryHeight = 240)))
    }

    @Test
    fun detailsTopRoundTripDoesNotReturnToGalleryTop() {
        val stacked = ProductScrollGeometry(split = false, galleryHeight = 320)
        val split = ProductScrollGeometry(split = true, galleryHeight = 0)
        val before = productScrollAnchor(stacked, 320, ProductScrollAnchor())
        val after = productScrollAnchor(split, 0, before)

        assertEquals(320, productScrollOffset(after, stacked))
    }

    @Test
    fun scrollingSplitDetailsThenReturningToTopChoosesDetailsAnchor() {
        val split = ProductScrollGeometry(split = true, galleryHeight = 0)
        val scrolled = productScrollAnchor(split, 80, ProductScrollAnchor(galleryFraction = .5f))
        val top = productScrollAnchor(split, 0, scrolled)

        assertEquals(320, productScrollOffset(top, ProductScrollGeometry(split = false, galleryHeight = 320)))
    }

    @Test
    fun sameModeResizeUsesTheAnchorFromBeforeMeasurementClampsTheScroll() {
        val original = ProductScrollGeometry(split = false, galleryHeight = 440)
        val resized = ProductScrollGeometry(split = false, galleryHeight = 300)
        val state = ProductScrollHandoffState()
        var pageOffset = 620
        val first = state.beforeMeasure(original) { pageOffset }
        state.onRestored(first, pageOffset)

        val handoff = state.beforeMeasure(resized) { pageOffset }
        // The new scroll node measures 1,000px of details in an 800px viewport before the effect runs.
        pageOffset = pageOffset.coerceAtMost(1000 + resized.galleryHeight - 800)

        assertEquals(500, pageOffset)
        assertNull(state.onScrolled(first, pageOffset))
        assertNull(state.onScrolled(handoff, pageOffset))
        assertEquals(480, state.restoreOffset(handoff))
        assertEquals(ProductScrollAnchor(detailsOffset = 180), state.onRestored(handoff, 480))
    }

    @Test
    fun rapidResizesKeepTheOriginalAnchorAndRejectOldRestoresEvenWhenGeometryRepeats() {
        val original = ProductScrollGeometry(split = false, galleryHeight = 440)
        val state = ProductScrollHandoffState(initialGeometry = original)
        var pageOffset = 620
        val firstResize = state.beforeMeasure(ProductScrollGeometry(false, 300)) { pageOffset }
        pageOffset = 500 // Measurement already clamped the active ScrollState.

        val secondResize = state.beforeMeasure(ProductScrollGeometry(false, 240)) { pageOffset }
        assertEquals(420, state.restoreOffset(secondResize))
        val latestResize = state.beforeMeasure(ProductScrollGeometry(false, 300)) { pageOffset }

        // An old coroutine may acquire its scroll mutation after its geometry appears again.
        assertNull(state.restoreOffset(firstResize))
        assertNull(state.onRestored(firstResize, 480))
        assertNull(state.restoreOffset(secondResize))
        assertEquals(480, state.restoreOffset(latestResize))
        assertEquals(ProductScrollAnchor(detailsOffset = 180), state.onRestored(latestResize, 480))
    }

    @Test
    fun galleryTopAndPartialGallerySurviveSplitHandoffs() {
        val stacked = ProductScrollGeometry(split = false, galleryHeight = 440)
        val split = ProductScrollGeometry(split = true, galleryHeight = 0)
        val resizedStack = ProductScrollGeometry(split = false, galleryHeight = 300)
        for ((pageOffset, expectedOffset) in listOf(0 to 0, 220 to 150)) {
            val state = ProductScrollHandoffState(initialGeometry = stacked)
            val toSplit = state.beforeMeasure(split) { pageOffset }
            assertEquals(0, state.restoreOffset(toSplit))
            state.onRestored(toSplit, 0)

            val toStack = state.beforeMeasure(resizedStack) { sourceSplit -> if (sourceSplit) 0 else pageOffset }

            assertEquals(expectedOffset, state.restoreOffset(toStack))
        }
    }

    @Test
    fun returningFromSplitUsesScrolledDetailsInsteadOfTheInactivePageOffset() {
        val state = ProductScrollHandoffState(initialGeometry = ProductScrollGeometry(false, 440))
        val split = state.beforeMeasure(ProductScrollGeometry(true, 0)) { sourceSplit -> if (sourceSplit) 0 else 620 }
        assertEquals(180, state.restoreOffset(split))
        state.onRestored(split, 180)
        state.onScrolled(split, 260)

        val stacked = state.beforeMeasure(ProductScrollGeometry(false, 300)) { sourceSplit ->
            if (sourceSplit) 260 else 500
        }

        assertEquals(560, state.restoreOffset(stacked))
    }
}
