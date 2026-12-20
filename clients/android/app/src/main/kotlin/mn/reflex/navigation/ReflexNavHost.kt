package mn.reflex.navigation

import androidx.compose.animation.AnimatedContentTransitionScope
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.layout.imePadding
import mn.reflex.core.designsystem.component.CustomerSafePane
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.navigation.NavHostController
import androidx.navigation.NavGraph.Companion.findStartDestination
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import androidx.navigation.toRoute
import mn.reflex.core.domain.model.DeliveryOption
import mn.reflex.core.domain.model.ExternalLinkPolicy
import mn.reflex.core.domain.model.ExternalLinkValidationResult
import mn.reflex.feature.auth.AuthScreen
import mn.reflex.feature.auth.AuthViewModel
import mn.reflex.feature.cart.CartScreen
import mn.reflex.feature.cart.CartViewModel
import mn.reflex.feature.checkout.CheckoutScreen
import mn.reflex.feature.checkout.CheckoutViewModel
import mn.reflex.feature.checkout.OrderConfirmationScreen
import mn.reflex.feature.checkout.QPayPaymentScreen
import mn.reflex.feature.checkout.QPayPaymentViewModel
import mn.reflex.feature.favorites.FavoritesScreen
import mn.reflex.feature.favorites.FavoritesViewModel
import mn.reflex.feature.home.CollectionScreen
import mn.reflex.feature.home.CollectionViewModel
import mn.reflex.feature.home.HomeScreen
import mn.reflex.feature.home.HomeViewModel
import mn.reflex.feature.productdetail.ProductDetailScreen
import mn.reflex.feature.productdetail.ProductDetailViewModel
import mn.reflex.feature.profile.ContactScreen
import mn.reflex.feature.profile.SavedAddressScreen
import mn.reflex.feature.profile.SavedAddressViewModel
import mn.reflex.feature.profile.AddressesScreen
import mn.reflex.feature.profile.AddressesViewModel
import mn.reflex.feature.profile.EditProfileScreen
import mn.reflex.feature.profile.EditProfileViewModel
import mn.reflex.feature.profile.HelpScreen
import mn.reflex.feature.profile.NotificationSettingsScreen
import mn.reflex.feature.profile.NotificationSettingsViewModel
import mn.reflex.feature.profile.OrderDetailScreen
import mn.reflex.feature.profile.OrderDetailViewModel
import mn.reflex.feature.profile.OrderLookupScreen
import mn.reflex.feature.profile.OrderLookupViewModel
import mn.reflex.feature.profile.PrivacyPolicyScreen
import mn.reflex.feature.profile.SettingsScreen
import mn.reflex.feature.profile.ProfileScreen
import mn.reflex.feature.profile.ProfileViewModel
import mn.reflex.feature.profile.TermsScreen
import mn.reflex.feature.shop.ShopMenuScreen
import mn.reflex.feature.shop.SearchScreen
import mn.reflex.feature.shop.ShopScreen
import mn.reflex.feature.shop.ShopViewModel
import mn.reflex.core.designsystem.theme.ReflexColors
import mn.reflex.core.designsystem.theme.ReflexTheme
import mn.reflex.ui.ReflexBottomBar
import mn.reflex.AppShellViewModel
import mn.reflex.BuildConfig
import mn.reflex.OrderUpdateBadgeStore
import mn.reflex.ReflexDeepLinkParser
import mn.reflex.service.DeviceTokenRegistrar

private const val ScreenPushDurationMillis = 250
private const val TabBarVisibilityDurationMillis = 200
private const val OwningTabRouteKey = "owningTabRoute"

private val TopLevelTabRoutes = setOf(
    HomeRoute::class.qualifiedName,
    ShopRoute::class.qualifiedName,
    SearchRoute::class.qualifiedName,
    CartRoute::class.qualifiedName,
    ProfileRoute::class.qualifiedName
).filterNotNull()

private val BottomBarSurfaceRoutes = setOf(
    ProductDetailRoute::class.qualifiedName,
    HomeRoute::class.qualifiedName,
    CollectionRoute::class.qualifiedName,
    ShopRoute::class.qualifiedName,
    CategoryRoute::class.qualifiedName,
    SearchRoute::class.qualifiedName,
    CartRoute::class.qualifiedName,
    CheckoutRoute::class.qualifiedName,
    FavoritesRoute::class.qualifiedName,
    ProfileRoute::class.qualifiedName,
    OrderLookupRoute::class.qualifiedName,
    OrderDetailRoute::class.qualifiedName,
    HelpRoute::class.qualifiedName,
    ContactRoute::class.qualifiedName,
    TermsRoute::class.qualifiedName,
    PrivacyPolicyRoute::class.qualifiedName,
    EditProfileRoute::class.qualifiedName,
    AddressesRoute::class.qualifiedName,
    NotificationSettingsRoute::class.qualifiedName,
    SettingsRoute::class.qualifiedName
).filterNotNull()

private fun String?.matchesRoute(routeName: String): Boolean =
    this?.startsWith(routeName) == true

private fun String?.isTopLevelTabRoute(): Boolean =
    TopLevelTabRoutes.any { matchesRoute(it) }

private fun String?.isBottomBarSurfaceRoute(): Boolean =
    BottomBarSurfaceRoutes.any { matchesRoute(it) }

private fun shouldSwapInPlace(initialRoute: String?, targetRoute: String?): Boolean =
    targetRoute.isTopLevelTabRoute() && initialRoute.isBottomBarSurfaceRoute()

internal fun selectedBottomBarRouteFor(currentRoute: String?, owningTabRoute: String?): String? = when {
    currentRoute.matchesRoute(HomeRoute::class.qualifiedName ?: "") ||
        currentRoute.matchesRoute(CollectionRoute::class.qualifiedName ?: "") -> HomeRoute::class.qualifiedName
    currentRoute.matchesRoute(ShopRoute::class.qualifiedName ?: "") ||
        currentRoute.matchesRoute(CategoryRoute::class.qualifiedName ?: "") -> ShopRoute::class.qualifiedName
    currentRoute.matchesRoute(SearchRoute::class.qualifiedName ?: "") -> SearchRoute::class.qualifiedName
    currentRoute.matchesRoute(CartRoute::class.qualifiedName ?: "") ||
        currentRoute.matchesRoute(CheckoutRoute::class.qualifiedName ?: "") -> CartRoute::class.qualifiedName
    currentRoute.matchesRoute(ProfileRoute::class.qualifiedName ?: "") ||
        currentRoute.matchesRoute(OrderLookupRoute::class.qualifiedName ?: "") ||
        currentRoute.matchesRoute(OrderDetailRoute::class.qualifiedName ?: "") ||
        currentRoute.matchesRoute(HelpRoute::class.qualifiedName ?: "") ||
        currentRoute.matchesRoute(ContactRoute::class.qualifiedName ?: "") ||
        currentRoute.matchesRoute(TermsRoute::class.qualifiedName ?: "") ||
        currentRoute.matchesRoute(PrivacyPolicyRoute::class.qualifiedName ?: "") ||
        currentRoute.matchesRoute(EditProfileRoute::class.qualifiedName ?: "") ||
        currentRoute.matchesRoute(AddressesRoute::class.qualifiedName ?: "") ||
        currentRoute.matchesRoute(NotificationSettingsRoute::class.qualifiedName ?: "") ||
        currentRoute.matchesRoute(SettingsRoute::class.qualifiedName ?: "") -> ProfileRoute::class.qualifiedName
    currentRoute.matchesRoute(FavoritesRoute::class.qualifiedName ?: "") ||
        currentRoute.matchesRoute(ProductDetailRoute::class.qualifiedName ?: "") ->
        owningTabRoute?.takeIf { it in TopLevelTabRoutes } ?: ShopRoute::class.qualifiedName
    else -> null
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ReflexNavHost(
    modifier: Modifier = Modifier,
    navController: NavHostController = rememberNavController(),
    pendingHomeDeepLink: Boolean = false,
    onConsumeHomeDeepLink: () -> Unit = {},
    pendingProductDeepLinkId: String? = null,
    onConsumeProductDeepLink: () -> Unit = {},
    pendingCategoryDeepLinkId: String? = null,
    onConsumeCategoryDeepLink: () -> Unit = {},
    pendingCollectionDeepLinkId: String? = null,
    onConsumeCollectionDeepLink: () -> Unit = {},
    pendingOrderDeepLinkId: String? = null,
    onConsumeOrderDeepLink: () -> Unit = {}
) {
    val shellViewModel: AppShellViewModel = hiltViewModel()
    val isOnline by shellViewModel.isOnline.collectAsState()
    val cartItemCount by shellViewModel.cartItemCount.collectAsState()
    val hasUnreadOrderUpdate by OrderUpdateBadgeStore.hasUnreadOrderUpdate.collectAsState()
    val context = androidx.compose.ui.platform.LocalContext.current
    val lifecycleOwner = LocalLifecycleOwner.current
    val navBackStackEntry by navController.currentBackStackEntryAsState()
    val currentRoute = navBackStackEntry?.destination?.route
    val previousEntry = navController.previousBackStackEntry
    val owningTabRoute = navBackStackEntry?.savedStateHandle?.get<String>(OwningTabRouteKey)
        ?: previousEntry?.savedStateHandle?.get<String>(OwningTabRouteKey)
        ?: selectedBottomBarRouteFor(previousEntry?.destination?.route, null)
    val selectedBottomBarRoute = selectedBottomBarRouteFor(currentRoute, owningTabRoute)
    // Save ownership on each entry so recommendations, favorites, back, and restored
    // stacks keep their tab even when the immediate parent is another detail page.
    SideEffect {
        if (selectedBottomBarRoute != null) {
            navBackStackEntry?.savedStateHandle?.set(OwningTabRouteKey, selectedBottomBarRoute)
        }
    }
    // The window pane already sits above the keyboard, so the tab bar would ride
    // up with it. Hide it while typing, as the keyboard covers it on iOS.
    val showBottomBar = selectedBottomBarRoute != null && !WindowInsets.isImeVisible
    var offlineNoticeHeight by remember { mutableIntStateOf(0) }
    var bottomBarContentHeight by remember { mutableIntStateOf(0) }
    val offlineNoticePadding = with(LocalDensity.current) {
        if (isOnline) 0.dp else offlineNoticeHeight.toDp()
    }
    val bottomBarExtraPadding = with(LocalDensity.current) {
        if (showBottomBar) {
            (bottomBarContentHeight.toDp() - ReflexTheme.spacing.tabBarHeight).coerceAtLeast(0.dp)
        } else {
            0.dp
        }
    }

    val isProductDetail = currentRoute.matchesRoute(ProductDetailRoute::class.qualifiedName ?: "")
    val bottomBarPadding = if (!showBottomBar) {
        0.dp
    } else if (isProductDetail || currentRoute.matchesRoute(CheckoutRoute::class.qualifiedName ?: "")) {
        with(LocalDensity.current) { bottomBarContentHeight.toDp() }
    } else bottomBarExtraPadding

    DisposableEffect(lifecycleOwner) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_START) {
                shellViewModel.refreshHomeCatalogIfStale()
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }

    LaunchedEffect(pendingHomeDeepLink) {
        if (!pendingHomeDeepLink) return@LaunchedEffect
        navController.navigate(HomeRoute) {
            popUpTo(navController.graph.findStartDestination().id) { inclusive = false }
            launchSingleTop = true
        }
        shellViewModel.refreshHomeCatalogIfStale()
        onConsumeHomeDeepLink()
    }

    LaunchedEffect(pendingProductDeepLinkId) {
        val productId = pendingProductDeepLinkId ?: return@LaunchedEffect
        navController.navigate(ProductDetailRoute(productId)) {
            launchSingleTop = true
        }
        onConsumeProductDeepLink()
    }

    LaunchedEffect(pendingCategoryDeepLinkId) {
        val categoryId = pendingCategoryDeepLinkId ?: return@LaunchedEffect
        navController.navigate(CategoryRoute(categoryId, categoryId)) {
            launchSingleTop = true
        }
        onConsumeCategoryDeepLink()
    }

    LaunchedEffect(pendingCollectionDeepLinkId) {
        val sectionId = pendingCollectionDeepLinkId ?: return@LaunchedEffect
        navController.navigate(CollectionRoute(sectionId)) {
            launchSingleTop = true
        }
        onConsumeCollectionDeepLink()
    }

    LaunchedEffect(pendingOrderDeepLinkId) {
        val target = pendingOrderDeepLinkId ?: return@LaunchedEffect
        if (target == "orders") {
            navController.navigate(OrderLookupRoute) {
                launchSingleTop = true
            }
            OrderUpdateBadgeStore.clear(context)
        } else {
            navController.navigate(OrderDetailRoute(target)) {
                launchSingleTop = true
            }
        }
        onConsumeOrderDeepLink()
    }

    fun openCampaignExternalLink(target: String?) {
        when (val validation = ExternalLinkPolicy.validateCampaignLink(target)) {
            is ExternalLinkValidationResult.Allowed -> {
                runCatching {
                    context.startActivity(
                        android.content.Intent(
                            android.content.Intent.ACTION_VIEW,
                            android.net.Uri.parse(validation.uri)
                        )
                    )
                }.onFailure {
                    shellViewModel.showTransientError("Холбоосыг нээх боломжгүй")
                }
            }
            is ExternalLinkValidationResult.Rejected -> {
                shellViewModel.showTransientError("Холбоосыг нээх боломжгүй")
            }
        }
    }

    CustomerSafePane(
        modifier = modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing).imePadding(),
        spanFold = isProductDetail
    ) {
        NavHost(
            navController = navController,
            startDestination = HomeRoute,
            modifier = Modifier
                .fillMaxSize()
                .padding(bottom = offlineNoticePadding + bottomBarPadding)
                .then(
                    if (!isOnline && !showBottomBar) {
                        Modifier.consumeWindowInsets(WindowInsets.navigationBars.only(WindowInsetsSides.Bottom))
                    } else {
                        Modifier
                    }
                ),
            enterTransition = {
                if (shouldSwapInPlace(initialState.destination.route, targetState.destination.route)) {
                    EnterTransition.None
                } else {
                    slideIntoContainer(
                        towards = AnimatedContentTransitionScope.SlideDirection.Start,
                        animationSpec = tween(ScreenPushDurationMillis)
                    )
                }
            },
            exitTransition = {
                if (shouldSwapInPlace(initialState.destination.route, targetState.destination.route)) {
                    ExitTransition.None
                } else {
                    slideOutOfContainer(
                        towards = AnimatedContentTransitionScope.SlideDirection.Start,
                        animationSpec = tween(ScreenPushDurationMillis)
                    )
                }
            },
            popEnterTransition = {
                slideIntoContainer(
                    towards = AnimatedContentTransitionScope.SlideDirection.End,
                    animationSpec = tween(ScreenPushDurationMillis)
                )
            },
            popExitTransition = {
                slideOutOfContainer(
                    towards = AnimatedContentTransitionScope.SlideDirection.End,
                    animationSpec = tween(ScreenPushDurationMillis)
                )
            }
        ) {
            // Home
            composable<HomeRoute> {
                val viewModel: HomeViewModel = hiltViewModel()
                HomeScreen(
                    viewModel = viewModel,
                    onProductClick = { navController.navigate(ProductDetailRoute(it)) },
                    onOrderClick = { orderId ->
                        OrderUpdateBadgeStore.clearMatching(context, orderId)
                        navController.navigate(OrderDetailRoute(orderId))
                    },
                    onSearchClick = { navController.navigate(SearchRoute) },
                    onCategoryClick = { id, title -> navController.navigate(CategoryRoute(id, title)) },
                    onSignIn = { navController.navigate(AuthRoute) },
                    // Campaign/takeover deep links: reflex home/collection/product/
                    // category/order links navigate in-app, anything else goes
                    // through the external link policy.
                    onOpenDeepLink = onOpenDeepLink@{ link ->
                        if (ReflexDeepLinkParser.isHome(link)) return@onOpenDeepLink
                        ReflexDeepLinkParser.collectionId(link)?.let { sectionId ->
                            navController.navigate(CollectionRoute(sectionId))
                            return@onOpenDeepLink
                        }
                        val productId = ReflexDeepLinkParser.productId(rawUrl = link)
                        val categoryId = if (productId == null) ReflexDeepLinkParser.categoryId(rawUrl = link) else null
                        val orderTarget = if (productId == null && categoryId == null) {
                            ReflexDeepLinkParser.orderTarget(rawUrl = link)
                        } else {
                            null
                        }
                        when {
                            productId != null -> navController.navigate(ProductDetailRoute(productId))
                            categoryId != null -> navController.navigate(CategoryRoute(categoryId, categoryId))
                            // Order routes are account surfaces; the lookup/detail
                            // screens themselves gate on auth like the profile flow.
                            orderTarget == "orders" -> {
                                OrderUpdateBadgeStore.clear(context)
                                navController.navigate(OrderLookupRoute) { launchSingleTop = true }
                            }
                            orderTarget != null -> navController.navigate(OrderDetailRoute(orderTarget))
                            else -> openCampaignExternalLink(link)
                        }
                    }
                )
            }

            // Collection: one home section as its own grid screen.
            composable<CollectionRoute> {
                val viewModel: CollectionViewModel = hiltViewModel()
                CollectionScreen(
                    viewModel = viewModel,
                    onBack = { navController.popBackStack() },
                    onProductClick = { navController.navigate(ProductDetailRoute(it)) }
                )
            }

            // Shop: v2.1 type-menu landing; rows open the category grid below.
            composable<ShopRoute> {
                val viewModel: ShopViewModel = hiltViewModel()
                ShopMenuScreen(
                    viewModel = viewModel,
                    onCategoryClick = { id, title -> navController.navigate(CategoryRoute(id, title)) },
                    onSearchClick = { navController.navigate(SearchRoute) }
                )
            }

            // Cart
            composable<CartRoute> {
                val viewModel: CartViewModel = hiltViewModel()
                CartScreen(
                    viewModel = viewModel,
                    onCheckout = { deliveryOption ->
                        navController.navigate(CheckoutRoute(deliveryOption = deliveryOption.name))
                    }
                )
            }

            // Favorites
            composable<FavoritesRoute> {
                val viewModel: FavoritesViewModel = hiltViewModel()
                FavoritesScreen(
                    viewModel = viewModel,
                    onBack = { navController.popBackStack() },
                    onProductClick = { navController.navigate(ProductDetailRoute(it)) },
                    onBrowseShop = {
                        navController.navigate(ShopRoute) {
                            popUpTo(navController.graph.startDestinationId) { saveState = true }
                            launchSingleTop = true
                            restoreState = true
                        }
                    }
                )
            }

            // Profile
            composable<ProfileRoute> {
                val viewModel: ProfileViewModel = hiltViewModel()
                ProfileScreen(
                    viewModel = viewModel,
                    onLogin = { navController.navigate(AuthRoute) },
                    onOrders = {
                        OrderUpdateBadgeStore.clear(context)
                        navController.navigate(OrderLookupRoute)
                    },
                    onFavorites = { navController.navigate(FavoritesRoute) },
                    onAddress = { navController.navigate(AddressesRoute) },
                    onSettings = { navController.navigate(SettingsRoute) },
                    onProduct = { navController.navigate(ProductDetailRoute(it)) },
                    showOrdersHint = hasUnreadOrderUpdate
                )
            }

            composable<SettingsRoute> {
                val viewModel: ProfileViewModel = hiltViewModel()
                SettingsScreen(viewModel, BuildConfig.VERSION_NAME,
                    onBack = { navController.popBackStack() },
                    onNotifications = { navController.navigate(NotificationSettingsRoute) },
                    onHelp = { navController.navigate(HelpRoute) },
                    onContact = { navController.navigate(ContactRoute) },
                    onTerms = { navController.navigate(TermsRoute) },
                    onPrivacy = { navController.navigate(PrivacyPolicyRoute) })
            }

            // Product Detail
            composable<ProductDetailRoute> {
                val viewModel: ProductDetailViewModel = hiltViewModel()
                ProductDetailScreen(
                    viewModel = viewModel,
                    onBack = { navController.popBackStack() },
                    onProductClick = { navController.navigate(ProductDetailRoute(it)) },
                    onBuyNow = { productId, size, color, deliveryOption ->
                        navController.navigate(
                            CheckoutRoute(
                                deliveryOption = deliveryOption.name,
                                buyNowProductId = productId,
                                buyNowSize = size.rawValue,
                                buyNowColor = color
                            )
                        )
                    },
                    onSignIn = { navController.navigate(AuthRoute) }
                )
            }

            // Category
            composable<CategoryRoute> { backStackEntry ->
                val route = backStackEntry.toRoute<CategoryRoute>()
                val viewModel: ShopViewModel = hiltViewModel()
                ShopScreen(
                    viewModel = viewModel,
                    onProductClick = { navController.navigate(ProductDetailRoute(it)) },
                    onFavoritesClick = { navController.navigate(FavoritesRoute) },
                    onBack = { navController.popBackStack() },
                    initialCategoryId = route.categoryId
                )
            }

            // Search
            composable<SearchRoute> {
                val viewModel: ShopViewModel = hiltViewModel()
                SearchScreen(
                    viewModel = viewModel,
                    onProductClick = { navController.navigate(ProductDetailRoute(it)) }
                )
            }

            // Checkout
            composable<CheckoutRoute> { backStackEntry ->
                val route = backStackEntry.toRoute<CheckoutRoute>()
                val viewModel: CheckoutViewModel = hiltViewModel()
                LaunchedEffect(route.deliveryOption) {
                    viewModel.setDeliveryOption(
                        runCatching { DeliveryOption.valueOf(route.deliveryOption) }
                            .getOrDefault(DeliveryOption.DELIVERY)
                    )
                }
                CheckoutScreen(
                    viewModel = viewModel,
                    onBack = { navController.popBackStack() },
                    onPayment = { orderId, amount ->
                        navController.navigate(
                            QPayPaymentRoute(
                                orderId = orderId,
                                amount = amount,
                                returnProductId = route.buyNowProductId
                            )
                        )
                    },
                    // earlier_order_paid: show that paid order instead of checkout.
                    onOpenOrder = { orderId ->
                        navController.navigate(OrderDetailRoute(orderId)) {
                            popUpTo<CheckoutRoute> { inclusive = true }
                        }
                    }
                )
            }

            // QPay Payment
            composable<QPayPaymentRoute>(
                enterTransition = {
                    slideIntoContainer(
                        towards = AnimatedContentTransitionScope.SlideDirection.Up,
                        animationSpec = tween(ScreenPushDurationMillis)
                    ) + fadeIn(animationSpec = tween(ScreenPushDurationMillis))
                },
                exitTransition = {
                    slideOutOfContainer(
                        towards = AnimatedContentTransitionScope.SlideDirection.Down,
                        animationSpec = tween(ScreenPushDurationMillis)
                    ) + fadeOut(animationSpec = tween(ScreenPushDurationMillis))
                },
                popEnterTransition = { EnterTransition.None },
                popExitTransition = {
                    slideOutOfContainer(
                        towards = AnimatedContentTransitionScope.SlideDirection.Down,
                        animationSpec = tween(ScreenPushDurationMillis)
                    ) + fadeOut(animationSpec = tween(ScreenPushDurationMillis))
                }
            ) { backStackEntry ->
                val route = backStackEntry.toRoute<QPayPaymentRoute>()
                val viewModel: QPayPaymentViewModel = hiltViewModel()
                QPayPaymentScreen(
                    viewModel = viewModel,
                    onPaymentSuccess = { completion ->
                        navController.navigate(
                            OrderConfirmationRoute(
                                orderId = completion.orderId,
                                amount = completion.amount,
                                deliveryOption = completion.deliveryOption,
                                returnProductId = route.returnProductId
                            )
                        ) {
                            popUpTo(route) { inclusive = true }
                        }
                    },
                    onCancel = { navController.popBackStack() }
                )
            }

            // Order Confirmation
            composable<OrderConfirmationRoute>(
                enterTransition = {
                    fadeIn(animationSpec = tween(ScreenPushDurationMillis))
                },
                exitTransition = {
                    fadeOut(animationSpec = tween(ScreenPushDurationMillis))
                },
                popEnterTransition = { EnterTransition.None },
                popExitTransition = {
                    fadeOut(animationSpec = tween(ScreenPushDurationMillis))
                }
            ) { backStackEntry ->
                val route = backStackEntry.toRoute<OrderConfirmationRoute>()
                OrderConfirmationScreen(
                    orderId = route.orderId,
                    amount = route.amount,
                    deliveryOption = route.deliveryOption,
                    onDone = {
                        val returnProductId = route.returnProductId
                        if (returnProductId != null) {
                            navController.navigate(ProductDetailRoute(returnProductId)) {
                                popUpTo(navController.graph.startDestinationId)
                                launchSingleTop = true
                            }
                        } else {
                            navController.navigate(CartRoute) {
                                popUpTo(navController.graph.startDestinationId)
                                launchSingleTop = true
                            }
                        }
                    }
                )
            }

            // Sign-in is a dismissible sheet, matching the iOS presentation.
            composable<AuthRoute>(
                enterTransition = { EnterTransition.None },
                exitTransition = { ExitTransition.None },
                popEnterTransition = { EnterTransition.None },
                popExitTransition = { ExitTransition.None }
            ) {
                val viewModel: AuthViewModel = hiltViewModel()
                mn.reflex.core.designsystem.component.ReflexBottomSheet(
                    onDismissRequest = { navController.popBackStack() },
                    modifier = Modifier.fillMaxHeight(.95f),
                    skipPartiallyExpanded = true,
                    showDragHandle = false
                ) {
                    AuthScreen(
                        onBack = { navController.popBackStack() },
                        onAuthenticated = { navController.popBackStack() },
                        viewModel = viewModel
                    )
                }
            }

            // Order Lookup
            composable<OrderLookupRoute> {
                val viewModel: OrderLookupViewModel = hiltViewModel()
                OrderLookupScreen(
                    viewModel = viewModel,
                    onBack = { navController.popBackStack() },
                    onOrderClick = { navController.navigate(OrderDetailRoute(it)) }
                )
            }

            // Order Detail
            composable<OrderDetailRoute> { backStackEntry ->
                val route = backStackEntry.toRoute<OrderDetailRoute>()
                LaunchedEffect(route.orderId) {
                    OrderUpdateBadgeStore.clearMatching(context, route.orderId)
                }
                val viewModel: OrderDetailViewModel = hiltViewModel()
                OrderDetailScreen(
                    orderId = route.orderId,
                    viewModel = viewModel,
                    onBack = { navController.popBackStack() }
                )
            }

            // Help
            composable<HelpRoute> {
                HelpScreen(onBack = { navController.popBackStack() })
            }

            // Contact
            composable<ContactRoute> {
                ContactScreen(onBack = { navController.popBackStack() })
            }

            // Terms
            composable<TermsRoute> {
                TermsScreen(onBack = { navController.popBackStack() }, onPrivacy = { navController.navigate(PrivacyPolicyRoute) })
            }

            // Privacy Policy
            composable<PrivacyPolicyRoute> {
                PrivacyPolicyScreen(onBack = { navController.popBackStack() })
            }

            // Edit Profile
            composable<EditProfileRoute> {
                val viewModel: EditProfileViewModel = hiltViewModel()
                EditProfileScreen(
                    viewModel = viewModel,
                    onBack = { navController.popBackStack() }
                )
            }

            // Addresses
            composable<AddressesRoute> {
                val viewModel: SavedAddressViewModel = hiltViewModel()
                SavedAddressScreen(
                    viewModel = viewModel,
                    onBack = { navController.popBackStack() }
                )
            }

            // Notification settings
            composable<NotificationSettingsRoute> {
                val viewModel: NotificationSettingsViewModel = hiltViewModel()
                NotificationSettingsScreen(
                    viewModel = viewModel,
                    onNotificationPermissionChanged = { granted ->
                        DeviceTokenRegistrar.syncNotificationPermission(
                            context = context,
                            granted = granted,
                            reason = "settings_state"
                        )
                    },
                    onBack = { navController.popBackStack() }
                )
            }

        }

        Column(
            modifier = Modifier.align(Alignment.BottomCenter).fillMaxWidth()
        ) {
            if (!isOnline) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .onSizeChanged { offlineNoticeHeight = it.height }
                        .background(ReflexColors.Surface)
                        .then(if (showBottomBar) Modifier else Modifier.navigationBarsPadding())
                ) {
                    HorizontalDivider(thickness = 0.5.dp, color = ReflexColors.Hairline)
                    Text(
                        text = "Интернэт холболтгүй байна",
                        color = ReflexColors.TextSecondary,
                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp)
                    )
                }
            }

            AnimatedVisibility(
                visible = showBottomBar,
                enter = slideInVertically(
                    animationSpec = tween(TabBarVisibilityDurationMillis),
                    initialOffsetY = { it }
                ) + fadeIn(animationSpec = tween(TabBarVisibilityDurationMillis)),
                exit = slideOutVertically(
                    animationSpec = tween(TabBarVisibilityDurationMillis),
                    targetOffsetY = { it }
                ) + fadeOut(animationSpec = tween(TabBarVisibilityDurationMillis))
            ) {
                ReflexBottomBar(
                    navController = navController,
                    currentRoute = selectedBottomBarRoute,
                    profileBadgeCount = if (hasUnreadOrderUpdate) 1 else 0,
                    onContentHeightChanged = { bottomBarContentHeight = it }
                )
            }
        }

        Column(
            modifier = Modifier
                .align(Alignment.TopCenter)
                .fillMaxWidth()
                .statusBarsPadding()
        ) {
            // Error banners are gray (red is reserved for sale/live/armed/
            // Ирлээ/Event signals): dim surface, hairline edge, gray text.
            val transientError by shellViewModel.transientError.collectAsState()
            if (transientError != null) {
                Text(
                    text = transientError ?: "",
                    color = ReflexColors.TextSecondary,
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(ReflexColors.Surface)
                        .padding(horizontal = 16.dp, vertical = 8.dp)
                )
                HorizontalDivider(thickness = 0.5.dp, color = ReflexColors.Hairline)
                LaunchedEffect(transientError) {
                    shellViewModel.consumeTransientError()
                }
            }
        }
    }
}
