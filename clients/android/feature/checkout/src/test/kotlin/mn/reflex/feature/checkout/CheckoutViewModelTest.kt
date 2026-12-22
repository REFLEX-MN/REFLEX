package mn.reflex.feature.checkout

import android.app.Activity
import androidx.lifecycle.SavedStateHandle
import io.mockk.coEvery
import io.mockk.coVerify
import io.mockk.every
import io.mockk.mockk
import io.mockk.verify
import java.io.IOException
import kotlin.coroutines.Continuation
import kotlin.coroutines.resume
import kotlin.coroutines.suspendCoroutine
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import kotlinx.coroutines.yield
import mn.reflex.core.common.AnalyticsTracker
import mn.reflex.core.data.local.UserPreferencesDataStore
import mn.reflex.core.data.session.CheckoutSessionStore
import mn.reflex.core.domain.model.BoxfoxDistrict
import mn.reflex.core.domain.model.BoxfoxGeoMetadata
import mn.reflex.core.domain.model.BoxfoxHoroo
import mn.reflex.core.domain.model.CartItem
import mn.reflex.core.domain.model.DeliveryOption
import mn.reflex.core.domain.model.Product
import mn.reflex.core.domain.model.ProductSize
import mn.reflex.core.domain.model.QPayCheckoutSession
import mn.reflex.core.domain.model.QPayInvoice
import mn.reflex.core.domain.model.User
import mn.reflex.core.domain.repository.AuthRepository
import mn.reflex.core.domain.repository.CartRepository
import mn.reflex.core.domain.repository.ProductRepository
import mn.reflex.core.network.firebase.FirebaseAuthDataSource
import mn.reflex.core.network.firebase.FirestoreDeliveryMetadataDataSource
import mn.reflex.core.network.qpay.QPayDataSource
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class CheckoutViewModelTest {
    private val dispatcher = StandardTestDispatcher()
    private val user = User(id = "account-a", phone = "99112233")
    private val users = MutableStateFlow<User?>(user)
    private val item = CartItem(
        productId = "dress", productName = "Платье", productImageUrl = null,
        size = ProductSize.M, unitPrice = 100_000L
    )
    private val district = BoxfoxDistrict(1, "01", "Баянзүрх")
    private val horoo = BoxfoxHoroo(10, "10", "1-р хороо", district.id)
    private val metadata = BoxfoxGeoMetadata(listOf(district), listOf(horoo))
    private val invoice = QPayInvoice("invoice-1", "qr")
    private val session = QPayCheckoutSession("order-1", 100_000L, 0L, 100_000L, invoice)
    private val store = CheckoutSessionStore()
    private val authDataSource = mockk<FirebaseAuthDataSource>(relaxed = true)
    private val cart = mockk<CartRepository> { every { cartItems } returns flowOf(listOf(item)) }
    private val qpay = mockk<QPayDataSource>()
    private val products = mockk<ProductRepository>(relaxed = true)
    private val preferences = mockk<UserPreferencesDataStore>(relaxed = true) {
        every { lastCheckoutPhone } returns flowOf("99887766")
        every { lastVerifiedCheckoutPhone } returns flowOf(user.phone)
        every { lastVerifiedCheckoutPhoneAtMs } returns flowOf(System.currentTimeMillis())
        every { lastVerifiedCheckoutPhoneUserId } returns flowOf(user.id)
        every { lastCheckoutDistrict } returns flowOf(district.name)
        every { lastCheckoutDistrictId } returns flowOf(district.id)
        every { lastCheckoutKhoroo } returns flowOf(horoo.name)
        every { lastCheckoutHorooId } returns flowOf(horoo.id)
        every { lastCheckoutBuilding } returns flowOf("Хуучин байр")
        every { lastCheckoutApartment } returns flowOf("1, 2, 3")
    }
    private val metadataSource = mockk<FirestoreDeliveryMetadataDataSource> {
        coEvery { getBoxfoxGeoMetadata() } returns metadata
    }

    @Before
    fun setUp() = Dispatchers.setMain(dispatcher)

    @After
    fun tearDown() = Dispatchers.resetMain()

    private fun viewModel(handle: SavedStateHandle = SavedStateHandle()) = CheckoutViewModel(
        savedStateHandle = handle,
        cartRepository = cart,
        productRepository = products,
        authRepository = mockk<AuthRepository> { every { currentUser } returns users },
        authDataSource = authDataSource,
        qpayDataSource = qpay,
        userPrefs = preferences,
        checkoutSessionStore = store,
        analyticsTracker = mockk<AnalyticsTracker>(relaxed = true),
        deliveryMetadataDataSource = metadataSource,
        couponRepository = mockk<mn.reflex.core.domain.repository.CouponRepository>(relaxed = true) { every { coupons } returns kotlinx.coroutines.flow.MutableStateFlow(emptyList()); io.mockk.coEvery { quote(any(), any()) } returns mn.reflex.core.domain.model.OrderQuote(60_000, 0, total = 60_000) }
    )

    private fun snapshot(handle: SavedStateHandle) =
        SavedStateHandle(handle.keys().associateWith { handle.get<Any?>(it) })

    @Test
    fun `restored and newly edited draft fields beat delayed preferences without verification`() = runTest(dispatcher) {
        val gate = CompletableDeferred<Unit>()
        every { preferences.lastCheckoutPhone } returns flow {
            gate.await()
            emit("99887766")
        }
        val handle = SavedStateHandle()
        CheckoutDraftState(handle).save(user.id, CheckoutUiState(
            phone = "99001122", building = "Шинэ байр", apartment = "",
            district = district.name, districtId = district.id, khoroo = horoo.name, horooId = horoo.id,
            notes = "Хадгалсан тэмдэглэл", deliveryOption = DeliveryOption.PICKUP
        ))
        val restored = viewModel(snapshot(handle))
        runCurrent()
        assertEquals("99001122", restored.uiState.value.phone)
        restored.setDeliveryOption(DeliveryOption.DELIVERY)
        restored.updateNotes("Шинэ тэмдэглэл")
        gate.complete(Unit)
        advanceUntilIdle()

        with(restored.uiState.value) {
            assertEquals("99001122", phone)
            assertEquals("Шинэ байр", building)
            assertEquals("", apartment)
            assertEquals("Шинэ тэмдэглэл", notes)
            assertEquals(DeliveryOption.PICKUP, deliveryOption)
            assertEquals(PhoneVerificationState.UNVERIFIED, phoneVerificationState)
            assertNull(verifiedPhone)
            assertEquals("", otp)
            assertNull(invoice)
        }
        verify(exactly = 0) { authDataSource.sendOtp(any(), any(), any()) }
        coVerify(exactly = 0) { qpay.createCheckoutSession(any(), any(), any(), any(), any(), any()) }
    }

    @Test
    fun `initial route choice does not erase preference address while it loads`() = runTest(dispatcher) {
        val gate = CompletableDeferred<Unit>()
        every { preferences.lastCheckoutPhone } returns flow {
            gate.await()
            emit("99887766")
        }
        val restored = viewModel()
        runCurrent()
        restored.setDeliveryOption(DeliveryOption.DELIVERY)
        restored.updatePhone("99001122")
        gate.complete(Unit)
        advanceUntilIdle()

        assertEquals("Хуучин байр", restored.uiState.value.building)
        assertEquals("1, 2, 3", restored.uiState.value.apartment)
        assertEquals("99001122", restored.uiState.value.phone)
    }

    @Test
    fun `account change clears drafts and previous account preferences`() = runTest(dispatcher) {
        val handle = SavedStateHandle()
        val viewModel = viewModel(handle)
        advanceUntilIdle()
        viewModel.updateNotes("Хувийн тэмдэглэл")
        viewModel.updateBuilding("Хувийн байр")
        val previousAccountSnapshot = snapshot(handle)
        users.value = User(id = "account-b", phone = "99009900")
        advanceUntilIdle()

        assertEquals("", viewModel.uiState.value.notes)
        assertEquals("", viewModel.uiState.value.building)
        assertEquals("99009900", viewModel.uiState.value.phone)
        assertFalse(viewModel.isPhoneVerified)
        val previousAccountDraft = viewModel(previousAccountSnapshot)
        advanceUntilIdle()
        assertEquals("", previousAccountDraft.uiState.value.building)
        assertEquals("99009900", previousAccountDraft.uiState.value.phone)
        val otherAccount = viewModel(snapshot(handle))
        advanceUntilIdle()
        assertEquals("", otherAccount.uiState.value.building)
    }

    @Test
    fun `restored location ids require current metadata before payment`() = runTest(dispatcher) {
        val gate = CompletableDeferred<BoxfoxGeoMetadata>()
        coEvery { metadataSource.getBoxfoxGeoMetadata() } coAnswers { gate.await() }
        val handle = SavedStateHandle()
        CheckoutDraftState(handle).save(user.id, CheckoutUiState(
            district = district.name, districtId = district.id, khoroo = horoo.name, horooId = 999,
            building = "Байр", apartment = "1, 2, 3", phone = user.phone
        ))
        val restored = viewModel(handle)
        runCurrent()
        assertTrue(restored.isBaseFormValid)
        assertFalse(restored.canAttemptPayment)
        restored.proceedToPayment()
        gate.complete(metadata)
        advanceUntilIdle()

        assertEquals(district.id, restored.uiState.value.districtId)
        assertNull(restored.uiState.value.horooId)
        assertEquals("", restored.uiState.value.khoroo)
        assertFalse(restored.canAttemptPayment)
        coVerify(exactly = 0) { qpay.createCheckoutSession(any(), any(), any(), any(), any(), any()) }
    }

    @Test
    fun `restored buy now variant must still be available`() = runTest(dispatcher) {
        coEvery { products.getProduct("dress") } returns Product(
            id = "dress", name = "Платье", description = "", price = 100_000L,
            sizes = listOf(ProductSize.S), stock = mapOf(ProductSize.S to 2)
        )
        val restored = viewModel(SavedStateHandle(mapOf(
            "buyNowProductId" to "dress", "buyNowSize" to "M"
        )))
        advanceUntilIdle()

        assertTrue(restored.uiState.value.items.isEmpty())
        assertFalse(restored.canAttemptPayment)
        coVerify(exactly = 0) { qpay.createCheckoutSession(any(), any(), any(), any(), any(), any()) }
    }

    @Test
    fun `repeated taps submit once and recreation reuses the failed request key`() = runTest(dispatcher) {
        val pending = CompletableDeferred<QPayCheckoutSession>()
        val keys = mutableListOf<String>()
        coEvery { qpay.createCheckoutSession(any(), any(), any(), any(), any(), any()) } coAnswers {
            keys += arg<String>(5)
            if (keys.size == 1) pending.await() else session
        }
        every { authDataSource.sendOtp(any(), any(), any()) } answers {
            thirdArg<(Boolean, String?, Boolean) -> Unit>().invoke(true, null, false)
        }
        coEvery { authDataSource.verifyCheckoutOtp(user.phone, "123456") } returns user
        val handle = SavedStateHandle()
        val original = viewModel(handle)
        advanceUntilIdle()
        original.updatePhone(user.phone)
        original.setDeliveryOption(DeliveryOption.PICKUP)
        assertTrue(original.isPhoneVerified)
        assertTrue(original.canAttemptPayment)
        original.proceedToPayment()
        runCurrent()
        original.proceedToPayment()
        runCurrent()
        assertEquals(1, keys.size)
        pending.completeExceptionally(IOException("connection lost"))
        advanceUntilIdle()

        val restored = viewModel(snapshot(handle))
        advanceUntilIdle()
        assertEquals(1, keys.size)
        assertFalse(restored.isPhoneVerified)
        restored.sendOtp(mockk<Activity>())
        restored.updateOtp("123456")
        restored.verifyOtp()
        advanceUntilIdle()
        assertTrue(restored.isPhoneVerified)
        restored.proceedToPayment()
        advanceUntilIdle()

        assertEquals(2, keys.size)
        assertEquals(keys[0], keys[1])
        assertEquals("order-1", store.pendingSession.value?.orderId)
        assertEquals(invoice, store.pendingSession.value?.invoice)
    }

    @Test
    fun `explicit guest OTP sign in transfers the draft to the verified account`() = runTest(dispatcher) {
        users.value = null
        every { authDataSource.sendOtp(any(), any(), any()) } answers {
            thirdArg<(Boolean, String?, Boolean) -> Unit>().invoke(true, null, false)
        }
        coEvery { authDataSource.verifyCheckoutOtp(user.phone, "123456") } coAnswers {
            users.value = user
            yield()
            user
        }
        val handle = SavedStateHandle()
        val viewModel = viewModel(handle)
        advanceUntilIdle()
        viewModel.updateNotes("Хадгалах тэмдэглэл")
        viewModel.updateBuilding("Хадгалах байр")
        viewModel.updatePhone(user.phone)
        viewModel.sendOtp(mockk<Activity>())
        viewModel.updateOtp("123456")
        viewModel.verifyOtp()
        advanceUntilIdle()

        assertEquals("Хадгалах тэмдэглэл", viewModel.uiState.value.notes)
        assertEquals("Хадгалах байр", viewModel.uiState.value.building)
        assertEquals(user.id, handle.get<String>("checkout.draft.owner"))
        assertTrue(viewModel.isPhoneVerified)
        coVerify(exactly = 1) { authDataSource.verifyCheckoutOtp(user.phone, "123456") }
        coVerify(exactly = 0) { qpay.createCheckoutSession(any(), any(), any(), any(), any(), any()) }
    }

    @Test
    fun `guest sign in finishes suspended item and preference loading without losing the verified draft`() = runTest(dispatcher) {
        users.value = null
        val items = CompletableDeferred<List<CartItem>>()
        val preferencePhone = CompletableDeferred<String>()
        every { cart.cartItems } returns flow { emit(items.await()) }
        every { preferences.lastCheckoutPhone } returns flow { emit(preferencePhone.await()) }
        every { authDataSource.sendOtp(any(), any(), any()) } answers {
            thirdArg<(Boolean, String?, Boolean) -> Unit>().invoke(true, null, false)
        }
        coEvery { authDataSource.verifyCheckoutOtp(user.phone, "123456") } coAnswers {
            users.value = user
            yield()
            user
        }
        val handle = SavedStateHandle()
        val viewModel = viewModel(handle)
        runCurrent()
        viewModel.updateBuilding("Хадгалах байр")
        viewModel.updateNotes("Хадгалах тэмдэглэл")
        viewModel.updatePhone(user.phone)
        viewModel.sendOtp(mockk<Activity>())
        viewModel.updateOtp("123456")
        viewModel.verifyOtp()
        runCurrent()

        assertTrue(viewModel.uiState.value.items.isEmpty())
        assertTrue(viewModel.isPhoneVerified)
        assertEquals(user.id, handle.get<String>("checkout.draft.owner"))
        items.complete(listOf(item))
        runCurrent()
        assertTrue(viewModel.uiState.value.items.isEmpty())
        viewModel.updateNotes("Шинэ тэмдэглэл")
        preferencePhone.complete("99887766")
        advanceUntilIdle()

        assertEquals(listOf(item), viewModel.uiState.value.items)
        assertEquals(listOf(item), viewModel.uiState.value.summary.items)
        assertEquals("Хадгалах байр", viewModel.uiState.value.building)
        assertEquals("Шинэ тэмдэглэл", viewModel.uiState.value.notes)
        assertEquals(user.phone, viewModel.uiState.value.phone)
        assertTrue(viewModel.isPhoneVerified)
        assertFalse(viewModel.uiState.value.isMetadataLoading)
        verify(exactly = 1) { authDataSource.sendOtp(any(), any(), any()) }
        coVerify(exactly = 1) { authDataSource.verifyCheckoutOtp(user.phone, "123456") }
    }

    @Test
    fun `cancelled guest metadata loading cannot clear the draft before sign in transfers it`() = runTest(dispatcher) {
        users.value = null
        lateinit var initialMetadata: Continuation<BoxfoxGeoMetadata>
        var metadataLoads = 0
        coEvery { metadataSource.getBoxfoxGeoMetadata() } coAnswers {
            if (++metadataLoads == 1) suspendCoroutine { initialMetadata = it } else metadata
        }
        every { authDataSource.sendOtp(any(), any(), any()) } answers {
            thirdArg<(Boolean, String?, Boolean) -> Unit>().invoke(true, null, false)
        }
        coEvery { authDataSource.verifyCheckoutOtp(user.phone, "123456") } coAnswers {
            users.value = user
            yield()
            user
        }
        val handle = SavedStateHandle()
        val viewModel = viewModel(handle)
        runCurrent()
        viewModel.updateDistrict(district)
        viewModel.updateKhoroo(horoo)
        viewModel.updateBuilding("Хадгалах байр")
        viewModel.updateNotes("Хадгалах тэмдэглэл")
        viewModel.updatePhone(user.phone)
        viewModel.sendOtp(mockk<Activity>())
        viewModel.updateOtp("123456")
        viewModel.verifyOtp()
        runCurrent()
        assertTrue(viewModel.isPhoneVerified)

        // Model a data source returning after its caller was cancelled by collectLatest.
        initialMetadata.resume(BoxfoxGeoMetadata())
        advanceUntilIdle()

        assertEquals(2, metadataLoads)
        assertEquals(district.id, viewModel.uiState.value.districtId)
        assertEquals(horoo.id, viewModel.uiState.value.horooId)
        assertEquals("Хадгалах байр", viewModel.uiState.value.building)
        assertEquals("Хадгалах тэмдэглэл", viewModel.uiState.value.notes)
        assertEquals(user.id, handle.get<String>("checkout.draft.owner"))
        assertTrue(viewModel.isPhoneVerified)
    }

    @Test
    fun `old verification failure cannot clear a newer guest verification or draft transfer`() = runTest(dispatcher) {
        users.value = null
        val otherUser = User(id = "account-b", phone = "99009900")
        val firstVerification = CompletableDeferred<User>()
        val secondVerification = CompletableDeferred<User>()
        every { authDataSource.sendOtp(any(), any(), any()) } answers {
            thirdArg<(Boolean, String?, Boolean) -> Unit>().invoke(true, null, false)
        }
        coEvery { authDataSource.verifyCheckoutOtp(user.phone, "123456") } coAnswers { firstVerification.await() }
        coEvery { authDataSource.verifyCheckoutOtp(otherUser.phone, "654321") } coAnswers {
            val verifiedUser = secondVerification.await()
            users.value = verifiedUser
            yield()
            verifiedUser
        }
        val handle = SavedStateHandle()
        val viewModel = viewModel(handle)
        advanceUntilIdle()
        viewModel.updateBuilding("Хадгалах байр")
        viewModel.updateNotes("Хадгалах тэмдэглэл")
        viewModel.updatePhone(user.phone)
        viewModel.sendOtp(mockk<Activity>())
        viewModel.updateOtp("123456")
        viewModel.verifyOtp()
        runCurrent()
        viewModel.updatePhone(otherUser.phone)
        viewModel.sendOtp(mockk<Activity>())
        viewModel.updateOtp("654321")
        viewModel.verifyOtp()
        runCurrent()

        firstVerification.completeExceptionally(IOException("old attempt failed"))
        runCurrent()
        assertTrue(viewModel.uiState.value.isOtpLoading)
        assertEquals("654321", viewModel.uiState.value.otp)
        assertNull(viewModel.uiState.value.verificationError)
        secondVerification.complete(otherUser)
        advanceUntilIdle()

        assertTrue(viewModel.isPhoneVerified)
        assertEquals(otherUser.phone, viewModel.uiState.value.verifiedPhone)
        assertEquals("Хадгалах байр", viewModel.uiState.value.building)
        assertEquals("Хадгалах тэмдэглэл", viewModel.uiState.value.notes)
        assertEquals(otherUser.id, handle.get<String>("checkout.draft.owner"))
        coVerify(exactly = 0) { preferences.saveVerifiedCheckoutPhone(user.phone, any(), any()) }
        coVerify(exactly = 1) { preferences.saveVerifiedCheckoutPhone(otherUser.phone, otherUser.id, any()) }
    }

    @Test
    fun `editing the phone and returning to it invalidates pending verification success`() = runTest(dispatcher) {
        every { preferences.lastVerifiedCheckoutPhone } returns flowOf("")
        val verification = CompletableDeferred<User>()
        every { authDataSource.sendOtp(any(), any(), any()) } answers {
            thirdArg<(Boolean, String?, Boolean) -> Unit>().invoke(true, null, false)
        }
        coEvery { authDataSource.verifyCheckoutOtp(user.phone, "123456") } coAnswers { verification.await() }
        val viewModel = viewModel()
        advanceUntilIdle()
        viewModel.sendOtp(mockk<Activity>())
        viewModel.updateOtp("123456")
        viewModel.verifyOtp()
        runCurrent()
        viewModel.updatePhone("99009900")
        viewModel.updatePhone(user.phone)
        verification.complete(user)
        advanceUntilIdle()

        assertFalse(viewModel.isPhoneVerified)
        assertEquals(PhoneVerificationState.UNVERIFIED, viewModel.uiState.value.phoneVerificationState)
        assertNull(viewModel.uiState.value.verifiedPhone)
        assertNull(viewModel.uiState.value.verificationError)
        assertFalse(viewModel.uiState.value.isOtpLoading)
        coVerify(exactly = 0) { preferences.saveVerifiedCheckoutPhone(any(), any(), any()) }
    }

    @Test
    fun `automatic verification stays valid after a failed manual attempt for the same request`() = runTest(dispatcher) {
        users.value = null
        lateinit var sentOtp: (Boolean, String?, Boolean) -> Unit
        every { authDataSource.sendOtp(any(), any(), any()) } answers { sentOtp = thirdArg() }
        coEvery { authDataSource.verifyCheckoutOtp(user.phone, "111111") } throws IOException("Wrong code")
        coEvery { authDataSource.verifyCheckoutOtp(user.phone, null) } coAnswers {
            users.value = user
            yield()
            user
        }
        val viewModel = viewModel()
        advanceUntilIdle()
        viewModel.updatePhone(user.phone)
        viewModel.sendOtp(mockk<Activity>())
        sentOtp(true, null, false)
        viewModel.updateOtp("111111")
        viewModel.verifyOtp()
        runCurrent()
        assertFalse(viewModel.isPhoneVerified)
        assertEquals("Код буруу байна", viewModel.uiState.value.verificationError)

        sentOtp(true, null, true)
        advanceUntilIdle()

        assertTrue(viewModel.isPhoneVerified)
        assertEquals(user.phone, viewModel.uiState.value.verifiedPhone)
        assertNull(viewModel.uiState.value.verificationError)
        coVerify(exactly = 1) { authDataSource.verifyCheckoutOtp(user.phone, "111111") }
        coVerify(exactly = 1) { authDataSource.verifyCheckoutOtp(user.phone, null) }
        verify(exactly = 1) { authDataSource.sendOtp(any(), any(), any()) }
    }

    @Test
    fun `account change invalidates automatic OTP callbacks for the same phone`() = runTest(dispatcher) {
        users.value = null
        lateinit var sentOtp: (Boolean, String?, Boolean) -> Unit
        every { authDataSource.sendOtp(any(), any(), any()) } answers {
            sentOtp = thirdArg()
        }
        val handle = SavedStateHandle()
        val viewModel = viewModel(handle)
        advanceUntilIdle()
        viewModel.updateBuilding("Хувийн байр")
        viewModel.updateNotes("Хувийн тэмдэглэл")
        viewModel.updatePhone(user.phone)
        viewModel.sendOtp(mockk<Activity>())
        users.value = user
        runCurrent()
        sentOtp(true, null, true)
        advanceUntilIdle()

        assertEquals(user.id, handle.get<String>("checkout.draft.owner"))
        assertEquals("", viewModel.uiState.value.building)
        assertEquals("", viewModel.uiState.value.notes)
        assertFalse(viewModel.isPhoneVerified)
        assertNull(viewModel.uiState.value.otpRequestedPhone)
        assertFalse(viewModel.uiState.value.isOtpLoading)
        coVerify(exactly = 0) { authDataSource.verifyCheckoutOtp(any(), any()) }
    }

    @Test
    fun `restoration leaves encrypted pending invoice and finalization state alone`() = runTest(dispatcher) {
        store.setPendingSession("order-1", invoice, 100_000L, createdAtMs = 123L)
        val originalSession = store.pendingSession.value
        val handle = SavedStateHandle()
        CheckoutDraftState(handle).save(user.id, CheckoutUiState(phone = user.phone, notes = "Тэмдэглэл"))
        val restored = viewModel(snapshot(handle))
        advanceUntilIdle()

        assertEquals(originalSession, store.pendingSession.value)
        assertFalse(restored.isPhoneVerified)
        assertNull(restored.uiState.value.invoice)
        assertTrue(handle.keys().none { "otp" in it || "verified" in it || "invoice" in it || "orderId" in it })
        coVerify(exactly = 0) { qpay.createCheckoutSession(any(), any(), any(), any(), any(), any()) }
    }
}
