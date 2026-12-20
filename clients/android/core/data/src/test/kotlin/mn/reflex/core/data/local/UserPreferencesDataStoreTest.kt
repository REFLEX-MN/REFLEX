package mn.reflex.core.data.local

import android.content.SharedPreferences
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.emptyPreferences
import androidx.datastore.preferences.core.preferencesOf
import androidx.datastore.preferences.core.stringPreferencesKey
import io.mockk.every
import io.mockk.mockk
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicReference
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import mn.reflex.core.domain.model.DeliveryOption

@OptIn(ExperimentalCoroutinesApi::class)
class UserPreferencesDataStoreTest {
    @Test
    fun `saving an address preserves the verified recipient`() = runTest {
        val encrypted = PreferenceMap(mutableMapOf("migration_version" to 1, "last_checkout_phone" to "99112233",
            "last_verified_checkout_phone" to "99112233", "last_verified_checkout_phone_user_id" to "customer"))
        val store = UserPreferencesDataStore(lazy { encrypted.preferences }, lazy { error("No migration") }, StandardTestDispatcher(testScheduler))
        store.saveCheckoutAddress("Баянзүрх", 1, "1-р хороо", 11, "24-р байр", "18 тоот")
        assertEquals("99112233", store.lastCheckoutPhone.first())
        assertEquals("customer", store.lastVerifiedCheckoutPhoneUserId.first())
        assertEquals("24-р байр", store.lastCheckoutBuilding.first())
        assertEquals(11, store.lastCheckoutHorooId.first())
    }

    @Test
    fun `delivery choice survives store recreation`() = runTest {
        val encrypted = PreferenceMap(mutableMapOf("migration_version" to 1))
        val dispatcher = StandardTestDispatcher(testScheduler)
        val store = UserPreferencesDataStore(lazy { encrypted.preferences }, lazy { error("No migration") }, dispatcher)
        assertEquals(DeliveryOption.DELIVERY, store.checkoutDeliveryOption.first())
        store.saveCheckoutDeliveryOption(DeliveryOption.PICKUP)
        val restored = UserPreferencesDataStore(lazy { encrypted.preferences }, lazy { error("No migration") }, dispatcher)
        assertEquals(DeliveryOption.PICKUP, restored.checkoutDeliveryOption.first())
    }

    @Test
    fun `construction does not open encrypted storage and reads and writes run on IO`() = runTest {
        val ioThread = AtomicReference<Thread>()
        val openedOn = AtomicReference<Thread>()
        val writtenOn = AtomicReference<Thread>()
        val encrypted = PreferenceMap(
            mutableMapOf("migration_version" to 1, "last_checkout_phone" to "saved-phone"),
            onWrite = { writtenOn.set(Thread.currentThread()) }
        )
        Executors.newSingleThreadExecutor { runnable ->
            Thread(runnable, "preferences-io").also { ioThread.set(it) }
        }.asCoroutineDispatcher().use { dispatcher ->
            val store = UserPreferencesDataStore(
                lazy {
                    openedOn.set(Thread.currentThread())
                    encrypted.preferences
                },
                lazy { error("Already migrated preferences should not read legacy storage") },
                dispatcher
            )
            assertNull(openedOn.get())
            assertEquals("saved-phone", store.lastCheckoutPhone.first())
            assertSame(ioThread.get(), openedOn.get())

            store.setOrderNotifications(false)
            assertSame(ioThread.get(), writtenOn.get())
            assertFalse(store.orderNotifications.first())
        }
    }

    @Test
    fun `a first write waits for migration without losing saved checkout data`() = runTest {
        val encrypted = PreferenceMap()
        val legacy = LegacyStore(preferencesOf(stringPreferencesKey("last_checkout_phone") to "saved-phone"))
        val store = UserPreferencesDataStore(
            lazy { encrypted.preferences }, lazy { legacy }, StandardTestDispatcher(testScheduler)
        )

        store.setNotificationPreferences(orderUpdates = false, promotions = false, newArrivals = true)

        assertEquals("saved-phone", store.lastCheckoutPhone.first())
        assertFalse(store.orderNotifications.first())
        assertFalse(store.promoNotifications.first())
        assertTrue(store.newArrivalNotifications.first())
        assertTrue(legacy.state.value.asMap().isEmpty())
        assertEquals(1, encrypted.values["migration_version"])
    }

    @Test
    fun `cancelled readers do not cancel migration or emit empty placeholder data`() = runTest {
        val gate = CompletableDeferred<Unit>()
        val legacy = LegacyStore(
            preferencesOf(stringPreferencesKey("last_checkout_phone") to "saved-phone"), gate
        )
        val encrypted = PreferenceMap()
        val store = UserPreferencesDataStore(
            lazy { encrypted.preferences }, lazy { legacy }, StandardTestDispatcher(testScheduler)
        )
        val reader = async { store.lastCheckoutPhone.first() }
        runCurrent()
        assertFalse(reader.isCompleted)
        reader.cancelAndJoin()

        gate.complete(Unit)
        advanceUntilIdle()

        assertEquals("saved-phone", store.lastCheckoutPhone.first())
        assertEquals(1, legacy.reads)
    }

    @Test
    fun `identity cleanup finishes even if its caller is cancelled during initialization`() = runTest {
        val gate = CompletableDeferred<Unit>()
        val legacy = LegacyStore(
            preferencesOf(
                stringPreferencesKey("last_checkout_phone") to "saved-phone",
                stringPreferencesKey("last_verified_checkout_phone") to "verified-phone",
                stringPreferencesKey("last_verified_checkout_phone_user_id") to "previous-user"
            ),
            gate
        )
        val encrypted = PreferenceMap()
        val store = UserPreferencesDataStore(
            lazy { encrypted.preferences }, lazy { legacy }, StandardTestDispatcher(testScheduler)
        )
        val cleanup = launch { store.clearCheckoutIdentity() }
        runCurrent()
        cleanup.cancel()
        gate.complete(Unit)
        cleanup.join()

        assertEquals("", store.lastCheckoutPhone.first())
        assertEquals("", store.lastVerifiedCheckoutPhone.first())
        assertEquals("", store.lastVerifiedCheckoutPhoneUserId.first())
        assertTrue(store.orderNotifications.first())
        assertTrue(legacy.state.value.asMap().isEmpty())
    }

    @Test
    fun `concurrent updates keep each preference change`() = runTest {
        val encrypted = PreferenceMap(mutableMapOf("migration_version" to 1))
        val store = UserPreferencesDataStore(
            lazy { encrypted.preferences }, lazy { LegacyStore() }, StandardTestDispatcher(testScheduler)
        )

        listOf(
            async { store.setOrderNotifications(false) },
            async { store.setPromoNotifications(false) },
            async { store.setNewArrivalNotifications(true) }
        ).awaitAll()

        assertFalse(store.orderNotifications.first())
        assertFalse(store.promoNotifications.first())
        assertTrue(store.newArrivalNotifications.first())
    }

    private class LegacyStore(
        initial: Preferences = emptyPreferences(),
        private val gate: CompletableDeferred<Unit>? = null
    ) : DataStore<Preferences> {
        val state = MutableStateFlow(initial)
        var reads = 0
        override val data = flow {
            reads++
            gate?.await()
            emitAll(state)
        }

        override suspend fun updateData(transform: suspend (Preferences) -> Preferences): Preferences {
            return transform(state.value).also { state.value = it }
        }
    }

    private class PreferenceMap(
        val values: MutableMap<String, Any> = mutableMapOf(),
        onWrite: () -> Unit = {}
    ) {
        val preferences = mockk<SharedPreferences>()

        init {
            every { preferences.getString(any(), any()) } answers {
                values[firstArg<String>()] as? String ?: secondArg<String?>()
            }
            every { preferences.getInt(any(), any()) } answers {
                values[firstArg<String>()] as? Int ?: secondArg<Int>()
            }
            every { preferences.getLong(any(), any()) } answers {
                values[firstArg<String>()] as? Long ?: secondArg<Long>()
            }
            every { preferences.getBoolean(any(), any()) } answers {
                values[firstArg<String>()] as? Boolean ?: secondArg<Boolean>()
            }
            every { preferences.contains(any()) } answers { values.containsKey(firstArg<String>()) }
            every { preferences.edit() } answers {
                val editor = mockk<SharedPreferences.Editor>()
                val pending = mutableMapOf<String, Any?>()
                every { editor.putString(any(), any()) } answers {
                    pending[firstArg<String>()] = secondArg<String?>()
                    editor
                }
                every { editor.putInt(any(), any()) } answers {
                    pending[firstArg<String>()] = secondArg<Int>()
                    editor
                }
                every { editor.putLong(any(), any()) } answers {
                    pending[firstArg<String>()] = secondArg<Long>()
                    editor
                }
                every { editor.putBoolean(any(), any()) } answers {
                    pending[firstArg<String>()] = secondArg<Boolean>()
                    editor
                }
                every { editor.remove(any()) } answers {
                    pending[firstArg<String>()] = null
                    editor
                }
                every { editor.apply() } answers {
                    onWrite()
                    pending.forEach { (key, value) ->
                        if (value == null) values.remove(key) else values[key] = value
                    }
                }
                editor
            }
        }
    }
}
