package mn.reflex.feature.productdetail

import androidx.lifecycle.SavedStateHandle
import io.mockk.coEvery
import io.mockk.every
import io.mockk.mockk
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import mn.reflex.core.common.AnalyticsTracker
import mn.reflex.core.data.local.UserPreferencesDataStore
import mn.reflex.core.domain.model.DeliveryOption
import mn.reflex.core.domain.model.Product
import mn.reflex.core.domain.model.ProductSize
import mn.reflex.core.domain.repository.AuthRepository
import mn.reflex.core.domain.repository.CartRepository
import mn.reflex.core.domain.repository.FavoritesRepository
import mn.reflex.core.domain.repository.ProductRepository
import mn.reflex.core.domain.repository.RecentlyViewedRepository
import mn.reflex.core.domain.repository.ReviewRepository
import mn.reflex.core.domain.repository.StockAlertRepository
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class ProductDetailViewModelTest {
    private val dispatcher = StandardTestDispatcher()
    private val product = Product(
        id = "dress", name = "Платье", description = "", price = 100_000L,
        sizes = listOf(ProductSize.S, ProductSize.M),
        stock = mapOf(ProductSize.S to 2, ProductSize.M to 3),
        colors = listOf("Хар", "Цагаан")
    )
    private val repository = mockk<ProductRepository>(relaxed = true) {
        coEvery { getProduct("dress") } returns product
    }

    @Before
    fun setUp() = Dispatchers.setMain(dispatcher)

    @After
    fun tearDown() = Dispatchers.resetMain()

    private fun viewModel(handle: SavedStateHandle) = ProductDetailViewModel(
        savedStateHandle = handle,
        productRepository = repository,
        cartRepository = mockk<CartRepository>(relaxed = true),
        favoritesRepository = mockk<FavoritesRepository> {
            every { favoriteIds } returns flowOf(emptySet())
        },
        recentlyViewedRepository = mockk<RecentlyViewedRepository>(relaxed = true),
        authRepository = mockk<AuthRepository> { every { currentUser } returns flowOf(null) },
        reviewRepository = mockk<ReviewRepository>(relaxed = true),
        stockAlertRepository = mockk<StockAlertRepository>(relaxed = true),
        analyticsTracker = mockk<AnalyticsTracker>(relaxed = true),
        userPreferences = mockk<UserPreferencesDataStore> {
            every { checkoutDeliveryOption } returns flowOf(DeliveryOption.DELIVERY)
        },
        couponRepository = mockk<mn.reflex.core.domain.repository.CouponRepository>(relaxed = true) { every { coupons } returns kotlinx.coroutines.flow.MutableStateFlow(emptyList()); io.mockk.coEvery { quote(any(), any()) } returns null }
    )

    @Test
    fun `selected size and color survive view model recreation`() = runTest(dispatcher) {
        val handle = SavedStateHandle(mapOf("productId" to "dress"))
        val original = viewModel(handle)
        advanceUntilIdle()
        original.selectSize(ProductSize.M)
        original.selectColor("Цагаан")
        val restored = viewModel(SavedStateHandle(handle.keys().associateWith { handle.get<Any?>(it) }))
        val job = launch { restored.uiState.collect {} }
        advanceUntilIdle()

        assertEquals(ProductSize.M, restored.uiState.value.selectedSize)
        assertEquals("Цагаан", restored.uiState.value.selectedColor)
        job.cancel()
    }

    @Test
    fun `restored unavailable size and deleted color are revalidated against product`() = runTest(dispatcher) {
        coEvery { repository.getProduct("dress") } returns product.copy(
            stock = mapOf(ProductSize.S to 2, ProductSize.M to 0)
        )
        val handle = SavedStateHandle(mapOf(
            "productId" to "dress", "product.size" to "M", "product.color" to "Улаан"
        ))
        val restored = viewModel(handle)
        val job = launch { restored.uiState.collect {} }
        advanceUntilIdle()

        assertEquals(ProductSize.S, restored.uiState.value.selectedSize)
        assertEquals(null, restored.uiState.value.selectedColor)
        assertEquals("S", handle.get<String>("product.size"))
        assertEquals(null, handle.get<String>("product.color"))
        job.cancel()
    }
}
