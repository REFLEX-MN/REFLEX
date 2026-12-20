package mn.reflex

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.sp
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.window.layout.FoldingFeature
import androidx.window.layout.WindowInfoTracker
import kotlinx.coroutines.flow.map
import mn.reflex.core.designsystem.component.CustomerFold
import mn.reflex.core.designsystem.component.LocalCustomerFold
import mn.reflex.core.designsystem.component.LocalCustomerWindowSize
import dagger.hilt.android.AndroidEntryPoint
import mn.reflex.core.designsystem.component.ReflexWordmark
import mn.reflex.core.designsystem.theme.ReflexColors
import mn.reflex.core.designsystem.theme.ReflexTheme
import mn.reflex.navigation.ReflexNavHost

/**
 * Main Activity - Single Activity architecture.
 * Hosts the Compose navigation graph.
 */
@AndroidEntryPoint
class MainActivity : ComponentActivity() {
    private var pendingHomeDeepLink by mutableStateOf(false)
    private var pendingProductDeepLinkId by mutableStateOf<String?>(null)
    private var pendingCategoryDeepLinkId by mutableStateOf<String?>(null)
    private var pendingCollectionDeepLinkId by mutableStateOf<String?>(null)
    private var pendingOrderNotificationId by mutableStateOf<String?>(null)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState?.containsKey(PENDING_LINKS_SAVED) == true) {
            pendingHomeDeepLink = savedInstanceState.getBoolean(PENDING_HOME)
            pendingProductDeepLinkId = savedInstanceState.getString(PENDING_PRODUCT)
            pendingCategoryDeepLinkId = savedInstanceState.getString(PENDING_CATEGORY)
            pendingCollectionDeepLinkId = savedInstanceState.getString(PENDING_COLLECTION)
            pendingOrderNotificationId = savedInstanceState.getString(PENDING_ORDER)
        } else {
            pendingHomeDeepLink = ReflexDeepLinkParser.isHome(rawDeepLink(intent))
            pendingCollectionDeepLinkId = ReflexDeepLinkParser.collectionId(rawDeepLink(intent))
            pendingProductDeepLinkId = extractProductDeepLink(intent)
            pendingCategoryDeepLinkId = if (pendingProductDeepLinkId == null) extractCategoryDeepLink(intent) else null
            pendingOrderNotificationId = extractOrderNotificationTarget(intent)
            if (pendingOrderNotificationId != null) {
                OrderUpdateBadgeStore.markUnread(
                    applicationContext,
                    pendingOrderNotificationId.takeUnless { it == "orders" }
                )
            }
        }

        // Enable edge-to-edge display
        enableEdgeToEdge()

        setContent {
            val foldFlow = remember {
                WindowInfoTracker.getOrCreate(this@MainActivity).windowLayoutInfo(this@MainActivity).map { info ->
                    info.displayFeatures.filterIsInstance<FoldingFeature>()
                        .firstOrNull { it.isSeparating || it.occlusionType == FoldingFeature.OcclusionType.FULL }
                        ?.let { feature ->
                            val bounds = feature.bounds
                            CustomerFold(
                                IntRect(bounds.left, bounds.top, bounds.right, bounds.bottom),
                                horizontal = feature.orientation == FoldingFeature.Orientation.HORIZONTAL
                            )
                        }
                }
            }
            val fold by foldFlow.collectAsStateWithLifecycle(initialValue = null)
            BoxWithConstraints(Modifier.fillMaxSize()) {
                CompositionLocalProvider(
                    LocalCustomerFold provides fold,
                    LocalCustomerWindowSize provides IntSize(constraints.maxWidth, constraints.maxHeight)
                ) {
                    ReflexTheme {
                        var showLaunchCover by remember { mutableStateOf(true) }
                        val updateRequired by AppConfigMonitor.updateRequired.collectAsState()

                        LaunchedEffect(Unit) {
                            withFrameNanos { }
                            showLaunchCover = false
                        }

                        Box(
                            modifier = Modifier
                                .fillMaxSize()
                                .background(ReflexColors.BackgroundPrimary)
                        ) {
                            if (updateRequired) {
                                UpdateRequiredScreen()
                            } else {
                                ReflexNavHost(
                                    pendingHomeDeepLink = pendingHomeDeepLink,
                                    onConsumeHomeDeepLink = { pendingHomeDeepLink = false },
                                    pendingProductDeepLinkId = pendingProductDeepLinkId,
                                    onConsumeProductDeepLink = { pendingProductDeepLinkId = null },
                                    pendingCategoryDeepLinkId = pendingCategoryDeepLinkId,
                                    onConsumeCategoryDeepLink = { pendingCategoryDeepLinkId = null },
                                    pendingCollectionDeepLinkId = pendingCollectionDeepLinkId,
                                    onConsumeCollectionDeepLink = { pendingCollectionDeepLinkId = null },
                                    pendingOrderDeepLinkId = pendingOrderNotificationId,
                                    onConsumeOrderDeepLink = { pendingOrderNotificationId = null }
                                )
                            }

                            // Launch D: static black splash with the wordmark, simple
                            // fade into home on the first frame. No choreography.
                            AnimatedVisibility(
                                visible = showLaunchCover,
                                enter = fadeIn(animationSpec = tween(durationMillis = 0)),
                                exit = fadeOut(animationSpec = tween(durationMillis = 180)),
                                modifier = Modifier.fillMaxSize()
                            ) {
                                Box(
                                    modifier = Modifier
                                        .fillMaxSize()
                                        .background(ReflexColors.BackgroundPrimary),
                                    contentAlignment = Alignment.Center
                                ) {
                                    ReflexWordmark(fontSize = 40.sp)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        // Save the pending values even when empty, so a consumed launch intent cannot replay.
        outState.putBoolean(PENDING_LINKS_SAVED, true)
        outState.putBoolean(PENDING_HOME, pendingHomeDeepLink)
        outState.putString(PENDING_PRODUCT, pendingProductDeepLinkId)
        outState.putString(PENDING_CATEGORY, pendingCategoryDeepLinkId)
        outState.putString(PENDING_COLLECTION, pendingCollectionDeepLinkId)
        outState.putString(PENDING_ORDER, pendingOrderNotificationId)
        super.onSaveInstanceState(outState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        pendingHomeDeepLink = ReflexDeepLinkParser.isHome(rawDeepLink(intent))
        if (pendingHomeDeepLink) {
            pendingProductDeepLinkId = null
            pendingCategoryDeepLinkId = null
            pendingCollectionDeepLinkId = null
            pendingOrderNotificationId = null
            return
        }
        ReflexDeepLinkParser.collectionId(rawDeepLink(intent))?.let {
            pendingCollectionDeepLinkId = it
            pendingProductDeepLinkId = null
            pendingCategoryDeepLinkId = null
            pendingOrderNotificationId = null
            return
        }
        val productDeepLinkId = extractProductDeepLink(intent)
        if (productDeepLinkId != null) {
            pendingProductDeepLinkId = productDeepLinkId
        } else {
            extractCategoryDeepLink(intent)?.let { pendingCategoryDeepLinkId = it }
        }
        extractOrderNotificationTarget(intent)?.let {
            pendingOrderNotificationId = it
            OrderUpdateBadgeStore.markUnread(
                applicationContext,
                it.takeUnless { target -> target == "orders" }
            )
        }
    }

    private companion object {
        const val PENDING_LINKS_SAVED = "customer.pendingLinksSaved"
        const val PENDING_HOME = "customer.pendingHome"
        const val PENDING_PRODUCT = "customer.pendingProduct"
        const val PENDING_CATEGORY = "customer.pendingCategory"
        const val PENDING_COLLECTION = "customer.pendingCollection"
        const val PENDING_ORDER = "customer.pendingOrder"
    }

    private fun extractProductDeepLink(intent: Intent?): String? {
        val extras = intent?.extras
        return ReflexDeepLinkParser.productId(
            rawUrl = rawDeepLink(intent),
            notificationType = notificationType(extras),
            productId = extras?.stringValue("productId", "product_id", "relatedProductId", "related_product_id")
        )
    }

    private fun extractCategoryDeepLink(intent: Intent?): String? {
        val extras = intent?.extras
        return ReflexDeepLinkParser.categoryId(
            rawUrl = rawDeepLink(intent),
            notificationType = notificationType(extras),
            categoryId = extras?.stringValue("categoryId", "category_id", "relatedCategoryId", "related_category_id")
        )
    }

    private fun extractOrderNotificationTarget(intent: Intent?): String? {
        val extras = intent?.extras
        return ReflexDeepLinkParser.orderTarget(
            rawUrl = rawDeepLink(intent),
            notificationType = notificationType(extras),
            orderId = extras?.stringValue("orderId", "order_id", "relatedOrderId", "related_order_id")
        )
    }

    private fun rawDeepLink(intent: Intent?): String? {
        val extras = intent?.extras
        return intent?.data?.toString()
            ?: extras?.stringValue("deepLink", "deep_link")
    }

    private fun notificationType(extras: Bundle?): String? =
        extras?.stringValue("type", "notification_type")

    private fun Bundle.stringValue(vararg keys: String): String? =
        keys.firstNotNullOfOrNull { key ->
            getString(key)?.trim()?.takeIf { it.isNotBlank() }
        }
}
