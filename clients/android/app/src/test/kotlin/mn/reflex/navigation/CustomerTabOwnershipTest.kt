package mn.reflex.navigation

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class CustomerTabOwnershipTest {
    @Test
    fun recommendedProductsKeepHomeOwnership() {
        val home = HomeRoute::class.qualifiedName
        val first = selectedBottomBarRouteFor(ProductDetailRoute::class.qualifiedName, home)
        val recommendation = selectedBottomBarRouteFor(ProductDetailRoute::class.qualifiedName, first)

        assertEquals(home, first)
        assertEquals(home, recommendation)
    }

    @Test
    fun favoritesProductsKeepProfileOwnership() {
        val profile = ProfileRoute::class.qualifiedName
        val favorites = selectedBottomBarRouteFor(FavoritesRoute::class.qualifiedName, profile)
        val product = selectedBottomBarRouteFor(ProductDetailRoute::class.qualifiedName, favorites)

        assertEquals(profile, favorites)
        assertEquals(profile, product)
    }

    @Test
    fun externalProductsUseExistingOwnerAndFallBackToShopWithoutOne() {
        val product = ProductDetailRoute::class.qualifiedName

        assertEquals(HomeRoute::class.qualifiedName, selectedBottomBarRouteFor(product, HomeRoute::class.qualifiedName))
        assertEquals(SearchRoute::class.qualifiedName, selectedBottomBarRouteFor(product, SearchRoute::class.qualifiedName))
        assertEquals(CartRoute::class.qualifiedName, selectedBottomBarRouteFor(product, CartRoute::class.qualifiedName))
        assertEquals(ShopRoute::class.qualifiedName, selectedBottomBarRouteFor(product, null))
    }

    @Test
    fun rootTabSelectionOverridesThePreviousOwner() {
        val roots = listOf(
            HomeRoute::class.qualifiedName,
            ShopRoute::class.qualifiedName,
            SearchRoute::class.qualifiedName,
            CartRoute::class.qualifiedName,
            ProfileRoute::class.qualifiedName
        )

        roots.forEach { route ->
            assertEquals(route, selectedBottomBarRouteFor(route, HomeRoute::class.qualifiedName))
        }
    }

    @Test
    fun returningFromCheckoutUsesTheProductsSavedOwner() {
        val home = HomeRoute::class.qualifiedName
        val productOwner = selectedBottomBarRouteFor(ProductDetailRoute::class.qualifiedName, home)

        assertEquals(CartRoute::class.qualifiedName, selectedBottomBarRouteFor(CheckoutRoute::class.qualifiedName, productOwner))
        assertEquals(home, selectedBottomBarRouteFor(ProductDetailRoute::class.qualifiedName, productOwner))
    }

    @Test
    fun collectionAndProfileChildrenEstablishOwnershipForExternalProducts() {
        val collection = selectedBottomBarRouteFor(CollectionRoute::class.qualifiedName, null)
        val settings = selectedBottomBarRouteFor(SettingsRoute::class.qualifiedName, null)

        assertEquals(HomeRoute::class.qualifiedName, selectedBottomBarRouteFor(ProductDetailRoute::class.qualifiedName, collection))
        assertEquals(ProfileRoute::class.qualifiedName, selectedBottomBarRouteFor(ProductDetailRoute::class.qualifiedName, settings))
    }

    @Test
    fun nonTabSurfacesDoNotShowBottomBar() {
        assertNull(selectedBottomBarRouteFor(AuthRoute::class.qualifiedName, HomeRoute::class.qualifiedName))
        assertNull(selectedBottomBarRouteFor(null, HomeRoute::class.qualifiedName))
    }
}
