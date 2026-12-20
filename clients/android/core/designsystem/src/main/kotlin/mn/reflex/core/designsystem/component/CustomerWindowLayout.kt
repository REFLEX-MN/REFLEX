package mn.reflex.core.designsystem.component

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.SubcomposeLayout
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInWindow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import kotlin.math.roundToInt
import kotlinx.coroutines.flow.collect

/** Window coordinates supplied by the app. No device names or vendor APIs. */
data class CustomerFold(val bounds: IntRect, val horizontal: Boolean)

val LocalCustomerFold = staticCompositionLocalOf<CustomerFold?> { null }
val LocalCustomerWindowSize = staticCompositionLocalOf { IntSize.Zero }

internal data class ProductPanes(val media: IntRect?, val details: IntRect)

internal data class ProductScrollGeometry(val split: Boolean, val galleryHeight: Int)

// A null details offset means the user was still looking at the stacked gallery.
internal data class ProductScrollAnchor(val detailsOffset: Int? = null, val galleryFraction: Float = 0f)

internal fun productScrollAnchor(
    geometry: ProductScrollGeometry,
    scrollOffset: Int,
    previous: ProductScrollAnchor
): ProductScrollAnchor = when {
    geometry.split && scrollOffset == 0 && previous.detailsOffset == null -> previous
    geometry.split -> ProductScrollAnchor(detailsOffset = scrollOffset)
    scrollOffset >= geometry.galleryHeight -> ProductScrollAnchor(detailsOffset = scrollOffset - geometry.galleryHeight)
    else -> ProductScrollAnchor(galleryFraction = scrollOffset.toFloat() / geometry.galleryHeight)
}

internal fun productScrollOffset(anchor: ProductScrollAnchor, geometry: ProductScrollGeometry): Int =
    if (geometry.split) anchor.detailsOffset ?: 0
    else anchor.detailsOffset?.let { geometry.galleryHeight + it }
        ?: (geometry.galleryHeight * anchor.galleryFraction).roundToInt()

/** Capture before scroll measurement can clamp the old offset. No snapshot state is written here. */
internal class ProductScrollHandoffState(
    initialGeometry: ProductScrollGeometry? = null,
    initialAnchor: ProductScrollAnchor = ProductScrollAnchor()
) {
    // Identity distinguishes pending restores even when a resize returns to the same geometry.
    class Handoff(val geometry: ProductScrollGeometry, val anchor: ProductScrollAnchor, val restore: Boolean)

    private var anchor = initialAnchor
    private var current = initialGeometry?.let { Handoff(it, initialAnchor, restore = false) }
    private var restoring = false

    fun beforeMeasure(geometry: ProductScrollGeometry, scrollOffset: (split: Boolean) -> Int): Handoff {
        val previous = current
        if (previous?.geometry == geometry) return previous
        // A second resize must keep the anchor from before the first pending restore.
        if (previous != null && !restoring) {
            anchor = productScrollAnchor(
                previous.geometry, scrollOffset(previous.geometry.split), anchor
            )
        }
        return Handoff(geometry, anchor, restore = previous != null).also {
            current = it
            restoring = it.restore
        }
    }

    fun restoreOffset(handoff: Handoff): Int? =
        if (current === handoff && restoring) productScrollOffset(handoff.anchor, handoff.geometry) else null

    fun onRestored(handoff: Handoff, offset: Int): ProductScrollAnchor? {
        if (current !== handoff) return null
        restoring = false
        return onScrolled(handoff, offset)
    }

    fun onScrolled(handoff: Handoff, offset: Int): ProductScrollAnchor? {
        if (current !== handoff || restoring) return null
        anchor = productScrollAnchor(handoff.geometry, offset, anchor)
        return anchor
    }
}

internal fun foldPanes(size: IntSize, origin: IntOffset, fold: CustomerFold?, clearance: Int): List<IntRect> {
    val full = IntRect(IntOffset.Zero, size)
    if (fold == null) return listOf(full)
    val bounds = fold.bounds.translate(-origin)
    if (fold.horizontal) {
        if (bounds.bottom < 0 || bounds.top > size.height || bounds.right <= 0 || bounds.left >= size.width) return listOf(full)
        return listOf(
            IntRect(0, 0, size.width, (bounds.top - clearance).coerceIn(0, size.height)),
            IntRect(0, (bounds.bottom + clearance).coerceIn(0, size.height), size.width, size.height)
        )
    }
    if (bounds.right < 0 || bounds.left > size.width || bounds.bottom <= 0 || bounds.top >= size.height) return listOf(full)
    return listOf(
        IntRect(0, 0, (bounds.left - clearance).coerceIn(0, size.width), size.height),
        IntRect((bounds.right + clearance).coerceIn(0, size.width), 0, size.width, size.height)
    )
}

internal fun safePane(panes: List<IntRect>, horizontal: Boolean): IntRect =
    // Prefer the lower pane for forms in tabletop posture when it has room.
    if (horizontal && panes.size == 2 && panes[1].height >= panes[0].height) panes[1]
    else panes.maxBy { it.width.toLong() * it.height }

internal fun productPanes(size: IntSize, panes: List<IntRect>, horizontal: Boolean, minPane: Int, wideWidth: Int): ProductPanes {
    if (panes.size == 2) {
        val fits = if (horizontal) panes.all { it.height >= minPane }
            else panes.all { it.width >= minPane }
        return if (fits) ProductPanes(panes[0], panes[1])
        else ProductPanes(null, safePane(panes, horizontal))
    }
    val full = IntRect(IntOffset.Zero, size)
    return if (size.width >= wideWidth && size.height >= minPane) {
        val middle = size.width / 2
        ProductPanes(IntRect(0, 0, middle, size.height), IntRect(middle, 0, size.width, size.height))
    } else ProductPanes(null, full)
}

/** Keep a single composition while its measured bounds move into a safe pane. */
@Composable
fun CustomerSafePane(
    modifier: Modifier = Modifier,
    spanFold: Boolean = false,
    content: @Composable BoxScope.() -> Unit
) {
    val fold = LocalCustomerFold.current
    var origin by remember { mutableStateOf(IntOffset.Zero) }
    Layout(
        content = { Box(Modifier.clipToBounds()) { content() } },
        modifier = modifier.onGloballyPositioned {
            val position = it.positionInWindow()
            origin = IntOffset(position.x.roundToInt(), position.y.roundToInt())
        }
    ) { measurables, constraints ->
        val size = IntSize(constraints.maxWidth, constraints.maxHeight)
        val panes = foldPanes(size, origin, fold.takeUnless { spanFold }, 8.dp.roundToPx())
        val pane = safePane(panes, fold?.horizontal == true)
        val child = measurables.single().measure(Constraints.fixed(pane.width, pane.height))
        layout(size.width, size.height) { child.place(pane.left, pane.top) }
    }
}

/** Keep all five tabs in order while leaving a vertical hinge clear. */
@Composable
fun CustomerNavigationRow(modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    val fold = LocalCustomerFold.current?.takeUnless { it.horizontal }
    var origin by remember { mutableStateOf(IntOffset.Zero) }
    Layout(content = content, modifier = modifier.onGloballyPositioned {
        val position = it.positionInWindow()
        origin = IntOffset(position.x.roundToInt(), position.y.roundToInt())
    }) { children, constraints ->
        val panes = foldPanes(IntSize(constraints.maxWidth, 1), origin, fold, 8.dp.roundToPx())
            .filter { it.width > 0 }
            .ifEmpty { listOf(IntRect(0, 0, constraints.maxWidth, 1)) }
        val firstCount = if (panes.size == 2) {
            (children.size * panes[0].width / (panes[0].width + panes[1].width)).coerceIn(1, children.size - 1)
        } else children.size
        val positions = children.indices.map { index ->
            val first = index < firstCount
            val pane = if (first) panes.first() else panes.last()
            val count = if (first) firstCount else children.size - firstCount
            val localIndex = if (first) index else index - firstCount
            val left = pane.left + pane.width * localIndex / count
            val right = pane.left + pane.width * (localIndex + 1) / count
            left to children[index].measure(constraints.copy(minWidth = right - left, maxWidth = right - left))
        }
        layout(constraints.maxWidth, positions.maxOf { it.second.height }) {
            positions.forEach { (left, tab) -> tab.place(left, 0) }
        }
    }
}

/** Stacked phone content, side-by-side wide content, or media above a tabletop hinge. */
@Composable
fun CustomerProductLayout(
    modifier: Modifier = Modifier,
    scrollModifier: Modifier = Modifier,
    header: @Composable () -> Unit = {},
    media: @Composable () -> Unit,
    details: @Composable () -> Unit,
    actions: @Composable () -> Unit
) {
    val fold = LocalCustomerFold.current
    var origin by remember { mutableStateOf(IntOffset.Zero) }
    val pageScroll = rememberScrollState()
    val detailScroll = rememberScrollState()
    val actionScroll = rememberScrollState()
    var previousSplit by rememberSaveable { mutableStateOf<Boolean?>(null) }
    var previousGalleryHeight by rememberSaveable { mutableIntStateOf(0) }
    var savedDetailsOffset by rememberSaveable { mutableStateOf<Int?>(null) }
    var savedGalleryFraction by rememberSaveable { mutableFloatStateOf(0f) }
    val scrollHandoff = remember {
        ProductScrollHandoffState(
            previousSplit?.let { ProductScrollGeometry(it, previousGalleryHeight) },
            ProductScrollAnchor(savedDetailsOffset, savedGalleryFraction)
        )
    }
    SubcomposeLayout(modifier.fillMaxSize().onGloballyPositioned {
        val position = it.positionInWindow()
        origin = IntOffset(position.x.roundToInt(), position.y.roundToInt())
    }) { constraints ->
        val size = IntSize(constraints.maxWidth, constraints.maxHeight)
        val panes = productPanes(
            size, foldPanes(size, origin, fold, 8.dp.roundToPx()), fold?.horizontal == true,
            minPane = 160.dp.roundToPx(), wideWidth = 720.dp.roundToPx()
        )
        val split = panes.media != null
        val actionPane = panes.details
        // A short lower pane still exposes every action through its own scroll area.
        val footer = subcompose("actions") {
            Box(Modifier.clipToBounds().verticalScroll(actionScroll)) { actions() }
        }.single().measure(Constraints(maxWidth = actionPane.width, maxHeight = actionPane.height / 2))
        val bodyHeight = (actionPane.height - footer.height).coerceAtLeast(0)
        val headerPane = panes.media ?: actionPane
        val navigation = subcompose("header") {
            Box(Modifier.clipToBounds()) { header() }
        }.single().measure(Constraints(maxWidth = headerPane.width, maxHeight = if (split) headerPane.height else bodyHeight))
        val galleryHeight = if (split) 0 else minOf(
            (actionPane.width / .75f).roundToInt(), (bodyHeight * .55f).roundToInt()
        )
        val scrollGeometry = ProductScrollGeometry(split, galleryHeight)
        val handoff = scrollHandoff.beforeMeasure(scrollGeometry) { sourceSplit ->
            if (sourceSplit) detailScroll.value else pageScroll.value
        }
        val body = subcompose("body") {
            LaunchedEffect(handoff) {
                val activeScroll = if (split) detailScroll else pageScroll
                if (handoff.restore) {
                    // Let the destination scroll node publish its measured range.
                    withFrameNanos { }
                    activeScroll.scroll {
                        // Check after acquiring the scroll mutation, since it may have suspended.
                        val offset = scrollHandoff.restoreOffset(handoff) ?: return@scroll
                        scrollBy((offset - activeScroll.value).toFloat())
                    }
                }
                val anchor = scrollHandoff.onRestored(handoff, activeScroll.value) ?: return@LaunchedEffect
                previousSplit = split
                previousGalleryHeight = galleryHeight
                savedDetailsOffset = anchor.detailsOffset
                savedGalleryFraction = anchor.galleryFraction
                snapshotFlow { activeScroll.value }.collect { offset ->
                    val scrolledAnchor = scrollHandoff.onScrolled(handoff, offset) ?: return@collect
                    savedDetailsOffset = scrolledAnchor.detailsOffset
                    savedGalleryFraction = scrolledAnchor.galleryFraction
                }
            }
            Layout(
                content = {
                    Box(Modifier.clipToBounds()) { media() }
                    Box(Modifier.clipToBounds().then(if (split) scrollModifier.verticalScroll(detailScroll) else Modifier)) { details() }
                },
                modifier = Modifier.clipToBounds().then(if (split) Modifier else scrollModifier.verticalScroll(pageScroll))
            ) { children, _ ->
                val mediaPane = panes.media
                if (mediaPane != null) {
                    val gallery = children[0].measure(Constraints.fixed(mediaPane.width, mediaPane.height))
                    val info = children[1].measure(Constraints.fixed(actionPane.width, bodyHeight))
                    layout(size.width, size.height) {
                        gallery.place(mediaPane.left, mediaPane.top)
                        info.place(actionPane.left, actionPane.top)
                    }
                } else {
                    val gallery = children[0].measure(Constraints.fixed(actionPane.width, galleryHeight))
                    val info = children[1].measure(Constraints(maxWidth = actionPane.width))
                    layout(actionPane.width, gallery.height + info.height) {
                        gallery.place(0, 0)
                        info.place(0, gallery.height)
                    }
                }
            }
        }.single().measure(if (split) Constraints.fixed(size.width, size.height) else Constraints.fixed(actionPane.width, bodyHeight))
        layout(size.width, size.height) {
            body.place(if (split) 0 else actionPane.left, if (split) 0 else actionPane.top)
            footer.place(actionPane.left, actionPane.bottom - footer.height)
            navigation.place(headerPane.left, headerPane.top)
        }
    }
}
