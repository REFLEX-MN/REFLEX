package mn.reflex.feature.home

import androidx.lifecycle.SavedStateHandle
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import mn.reflex.core.domain.model.HomeCatalog
import mn.reflex.core.domain.model.HomeCatalogSection
import mn.reflex.core.domain.model.Product
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class CollectionViewModelTest {

    private val dispatcher = StandardTestDispatcher()

    @Before
    fun setUp() = Dispatchers.setMain(dispatcher)

    @After
    fun tearDown() = Dispatchers.resetMain()

    private val autumn = HomeCatalogSection(
        id = "autumn-2026",
        title = "Намрын цуглуулга",
        isVisible = true,
        products = listOf(product("coat"), product("boots"))
    )

    @Test
    fun `shows the linked home section title and products`() = runTest(dispatcher) {
        val viewModel = viewModel("autumn-2026", HomeCatalog(homeSections = listOf(autumn)))
        backgroundScope.launch { viewModel.uiState.collect {} }
        advanceUntilIdle()

        val state = viewModel.uiState.value
        assertEquals("Намрын цуглуулга", state.title)
        assertEquals(listOf("coat", "boots"), state.products.map { it.id })
        assertFalse(state.isLoading)
    }

    @Test
    fun `unknown section ends empty instead of loading forever`() = runTest(dispatcher) {
        val viewModel = viewModel("gone", HomeCatalog(homeSections = listOf(autumn)))
        backgroundScope.launch { viewModel.uiState.collect {} }
        advanceUntilIdle()

        val state = viewModel.uiState.value
        assertNull(state.title)
        assertEquals(emptyList<Product>(), state.products)
        assertFalse(state.isLoading)
    }

    private fun viewModel(sectionId: String, catalog: HomeCatalog) = CollectionViewModel(
        savedStateHandle = SavedStateHandle(mapOf("sectionId" to sectionId)),
        productRepository = FakeProductRepository(homeCatalog = catalog),
        favoritesRepository = FakeFavoritesRepository(),
        analyticsTracker = FakeAnalyticsTracker()
    )

    private fun product(id: String) = Product(id = id, name = id, description = "", price = 10_000L)
}
