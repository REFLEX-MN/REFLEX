package mn.reflex.feature.cart

import io.mockk.coEvery
import io.mockk.coVerify
import io.mockk.every
import io.mockk.mockk
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import mn.reflex.core.common.AnalyticsTracker
import mn.reflex.core.data.local.UserPreferencesDataStore
import mn.reflex.core.domain.model.CartItem
import mn.reflex.core.domain.model.DeliveryOption
import mn.reflex.core.domain.model.Product
import mn.reflex.core.domain.model.ProductImage
import mn.reflex.core.domain.model.ProductSize
import mn.reflex.core.domain.repository.CartRepository
import mn.reflex.core.domain.repository.ProductRepository
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class CartViewModelTest {
    private val dispatcher = StandardTestDispatcher()

    @Before
    fun setUp() { Dispatchers.setMain(dispatcher) }

    @After
    fun tearDown() { Dispatchers.resetMain() }

    @Test
    fun `catalog refresh updates variant photos without changing saved cart lines`() = runTest(dispatcher) {
        val saved = CartItem(productId = "dress", productName = "Saved dress",
            productImageUrl = "stale.jpg", size = ProductSize.XS, color = "Blue",
            unitPrice = 95_000, quantity = 2)
        val missing = saved.copy(id = "missing-line", productId = "removed-product")
        val cartRepository = mockk<CartRepository>()
        every { cartRepository.cartItems } returns flowOf(listOf(saved, missing))
        val preferences = mockk<UserPreferencesDataStore>()
        every { preferences.checkoutDeliveryOption } returns flowOf(DeliveryOption.PICKUP)
        val catalog = MutableStateFlow(emptyList<Product>())
        val products = mockk<ProductRepository>()
        every { products.getProducts() } returns catalog
        coEvery { products.refreshShopCatalog() } returns Unit
        val viewModel = CartViewModel(cartRepository, mockk<AnalyticsTracker>(), preferences, products, mockk<mn.reflex.core.domain.repository.CouponRepository>(relaxed = true) { every { coupons } returns kotlinx.coroutines.flow.MutableStateFlow(emptyList()); io.mockk.coEvery { quote(any(), any()) } returns null },
            mockk<mn.reflex.core.domain.repository.AuthRepository> { every { currentUser } returns flowOf(null) })
        val job = launch { viewModel.uiState.collect {} }
        advanceUntilIdle()
        assertEquals(saved, viewModel.uiState.value.items.first())

        catalog.value = listOf(
            Product(id = "unrelated", name = saved.productName, description = "", price = 1,
                images = listOf(ProductImage(url = "wrong-product.jpg"))),
            Product(id = "dress", name = "New name", description = "", price = 150_000,
                images = listOf(ProductImage(url = "red.jpg", color = "Red"),
                    ProductImage(url = "video.mp4", isVideo = true),
                    ProductImage(url = "blue.jpg", thumbnailUrl = "blue-thumb.jpg", color = " blue ")))
        )
        advanceUntilIdle()
        assertEquals(saved.copy(productImageUrl = "blue-thumb.jpg"), viewModel.uiState.value.items.first())
        assertEquals(missing, viewModel.uiState.value.items.last())
        assertEquals(380_000L, viewModel.uiState.value.summary.total)
        coVerify(exactly = 1) { products.refreshShopCatalog() }
        job.cancel()
    }
}
