package mn.reflex.core.data.local

import android.content.Context
import android.content.SharedPreferences
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.intPreferencesKey
import androidx.datastore.preferences.core.longPreferencesKey
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import com.google.firebase.crashlytics.FirebaseCrashlytics
import mn.reflex.core.network.QaEnvironment
import dagger.hilt.android.qualifiers.ApplicationContext
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import mn.reflex.core.common.IoDispatcher
import mn.reflex.core.data.security.EncryptedPreferencesFactory
import mn.reflex.core.domain.model.DeliveryOption

private val Context.userPrefsDataStore: DataStore<Preferences> by preferencesDataStore(name = "user_prefs")

private data class UserPreferenceSnapshot(
    val checkoutDeliveryOption: DeliveryOption = DeliveryOption.DELIVERY,
    val lastCheckoutPhone: String = "",
    val lastVerifiedCheckoutPhone: String = "",
    val lastVerifiedCheckoutPhoneAtMs: Long = 0L,
    val lastVerifiedCheckoutPhoneUserId: String = "",
    val lastCheckoutDistrict: String = "",
    val lastCheckoutDistrictId: Int? = null,
    val lastCheckoutKhoroo: String = "",
    val lastCheckoutHorooId: Int? = null,
    val lastCheckoutBuilding: String = "",
    val lastCheckoutApartment: String = "",
    val orderNotifications: Boolean = true,
    val promoNotifications: Boolean = true,
    val newArrivalNotifications: Boolean = false
)

@Singleton
class UserPreferencesDataStore internal constructor(
    encryptedPreferences: Lazy<SharedPreferences>,
    legacyPreferences: Lazy<DataStore<Preferences>>,
    private val ioDispatcher: CoroutineDispatcher
) {
    @Inject
    constructor(
        @ApplicationContext context: Context,
        @IoDispatcher ioDispatcher: CoroutineDispatcher
    ) : this(
        lazy { EncryptedPreferencesFactory.create(context, SECURE_PREFS_NAME) },
        lazy { context.userPrefsDataStore },
        ioDispatcher
    )
    private val encryptedPrefs by encryptedPreferences
    private val legacyPrefs by legacyPreferences
    private val state = MutableStateFlow(UserPreferenceSnapshot())
    private val writeMutex = Mutex()
    private val initScope = CoroutineScope(ioDispatcher)
    private val initMutex = Mutex()
    @Volatile private var initialized = false
    private var initTask: Deferred<Unit>? = null
    private val snapshots = state.onStart { ensureInitialized() }

    val checkoutDeliveryOption: Flow<DeliveryOption> = snapshots.map { it.checkoutDeliveryOption }

    suspend fun saveCheckoutDeliveryOption(option: DeliveryOption) = editPreferences {
        putString(KEY_CHECKOUT_DELIVERY_OPTION, option.name)
    }

    // Runs migration/load in its own scope so a cancelled reader can't cancel
    // it, and recreates the task after a failure so one transient Keystore or
    // IO error doesn't poison every later read and write until app restart.
    private suspend fun ensureInitialized() {
        if (initialized) return
        val task = initMutex.withLock {
            if (initialized) return
            initTask?.takeIf { it.isActive } ?: initScope.async {
                state.value = migrateIfNeededAndLoadState()
                initialized = true
            }.also { initTask = it }
        }
        task.await()
    }

    val lastCheckoutPhone: Flow<String> = snapshots.map { it.lastCheckoutPhone }
    val lastVerifiedCheckoutPhone: Flow<String> = snapshots.map { it.lastVerifiedCheckoutPhone }
    val lastVerifiedCheckoutPhoneAtMs: Flow<Long> = snapshots.map { it.lastVerifiedCheckoutPhoneAtMs }
    val lastVerifiedCheckoutPhoneUserId: Flow<String> = snapshots.map { it.lastVerifiedCheckoutPhoneUserId }
    val lastCheckoutDistrict: Flow<String> = snapshots.map { it.lastCheckoutDistrict }
    val lastCheckoutDistrictId: Flow<Int?> = snapshots.map { it.lastCheckoutDistrictId }
    val lastCheckoutKhoroo: Flow<String> = snapshots.map { it.lastCheckoutKhoroo }
    val lastCheckoutHorooId: Flow<Int?> = snapshots.map { it.lastCheckoutHorooId }
    val lastCheckoutBuilding: Flow<String> = snapshots.map { it.lastCheckoutBuilding }
    val lastCheckoutApartment: Flow<String> = snapshots.map { it.lastCheckoutApartment }
    val orderNotifications: Flow<Boolean> = snapshots.map { it.orderNotifications }
    val promoNotifications: Flow<Boolean> = snapshots.map { it.promoNotifications }
    val newArrivalNotifications: Flow<Boolean> = snapshots.map { it.newArrivalNotifications }

    suspend fun saveLastCheckoutInfo(
        phone: String,
        district: String,
        districtId: Int?,
        khoroo: String,
        horooId: Int?,
        building: String,
        apartment: String
    ) = editPreferences {
        putString(KEY_LAST_CHECKOUT_PHONE, phone)
            .putString(KEY_LAST_CHECKOUT_DISTRICT, district)
            .putOptionalInt(KEY_LAST_CHECKOUT_DISTRICT_ID, districtId)
            .putString(KEY_LAST_CHECKOUT_KHOROO, khoroo)
            .putOptionalInt(KEY_LAST_CHECKOUT_HOROO_ID, horooId)
            .putString(KEY_LAST_CHECKOUT_BUILDING, building)
            .putString(KEY_LAST_CHECKOUT_APARTMENT, apartment)
    }

    // Profile address editing must not replace a phone changed by an active checkout.
    suspend fun saveCheckoutAddress(
        district: String, districtId: Int?, khoroo: String, horooId: Int?, building: String, apartment: String
    ) = editPreferences {
        putString(KEY_LAST_CHECKOUT_DISTRICT, district)
            .putOptionalInt(KEY_LAST_CHECKOUT_DISTRICT_ID, districtId)
            .putString(KEY_LAST_CHECKOUT_KHOROO, khoroo)
            .putOptionalInt(KEY_LAST_CHECKOUT_HOROO_ID, horooId)
            .putString(KEY_LAST_CHECKOUT_BUILDING, building)
            .putString(KEY_LAST_CHECKOUT_APARTMENT, apartment)
    }

    suspend fun saveVerifiedCheckoutPhone(
        phone: String,
        userId: String,
        verifiedAtEpochMs: Long = System.currentTimeMillis()
    ) = editPreferences {
        putString(KEY_LAST_VERIFIED_CHECKOUT_PHONE, phone)
            .putLong(KEY_LAST_VERIFIED_CHECKOUT_PHONE_AT, verifiedAtEpochMs)
            .putString(KEY_LAST_VERIFIED_CHECKOUT_PHONE_USER_ID, userId)
    }

    suspend fun setOrderNotifications(enabled: Boolean) = editPreferences {
        putBoolean(KEY_NOTIF_ORDERS, enabled)
    }

    suspend fun setPromoNotifications(enabled: Boolean) = editPreferences {
        putBoolean(KEY_NOTIF_PROMOS, enabled)
    }

    suspend fun setNewArrivalNotifications(enabled: Boolean) = editPreferences {
        putBoolean(KEY_NOTIF_NEW_ARRIVALS, enabled)
    }

    suspend fun setNotificationPreferences(
        orderUpdates: Boolean,
        promotions: Boolean,
        newArrivals: Boolean
    ) = editPreferences {
        putBoolean(KEY_NOTIF_ORDERS, orderUpdates)
            .putBoolean(KEY_NOTIF_PROMOS, promotions)
            .putBoolean(KEY_NOTIF_NEW_ARRIVALS, newArrivals)
    }

    suspend fun clearCheckoutIdentity() = editPreferences {
        remove(KEY_LAST_CHECKOUT_PHONE)
            .remove(KEY_LAST_VERIFIED_CHECKOUT_PHONE)
            .remove(KEY_LAST_VERIFIED_CHECKOUT_PHONE_AT)
            .remove(KEY_LAST_VERIFIED_CHECKOUT_PHONE_USER_ID)
            .remove(KEY_LAST_CHECKOUT_DISTRICT)
            .remove(KEY_LAST_CHECKOUT_DISTRICT_ID)
            .remove(KEY_LAST_CHECKOUT_KHOROO)
            .remove(KEY_LAST_CHECKOUT_HOROO_ID)
            .remove(KEY_LAST_CHECKOUT_BUILDING)
            .remove(KEY_LAST_CHECKOUT_APARTMENT)
    }

    private suspend fun migrateIfNeededAndLoadState(): UserPreferenceSnapshot {
        if (encryptedPrefs.getInt(KEY_MIGRATION_VERSION, 0) == MIGRATION_VERSION) {
            return loadState()
        }

        val legacySnapshot = legacyPrefs.data.first()
        return try {
            encryptedPrefs.edit()
                .putString(KEY_LAST_CHECKOUT_PHONE, legacySnapshot[LEGACY_LAST_PHONE_KEY] ?: "")
                .putString(KEY_LAST_VERIFIED_CHECKOUT_PHONE, legacySnapshot[LEGACY_LAST_VERIFIED_PHONE_KEY] ?: "")
                .putLong(KEY_LAST_VERIFIED_CHECKOUT_PHONE_AT, legacySnapshot[LEGACY_LAST_VERIFIED_PHONE_AT_KEY] ?: 0L)
                .putString(KEY_LAST_VERIFIED_CHECKOUT_PHONE_USER_ID, legacySnapshot[LEGACY_LAST_VERIFIED_PHONE_USER_ID_KEY] ?: "")
                .putString(KEY_LAST_CHECKOUT_DISTRICT, legacySnapshot[LEGACY_LAST_DISTRICT_KEY] ?: "")
                .putOptionalInt(KEY_LAST_CHECKOUT_DISTRICT_ID, legacySnapshot[LEGACY_LAST_DISTRICT_ID_KEY])
                .putString(KEY_LAST_CHECKOUT_KHOROO, legacySnapshot[LEGACY_LAST_KHOROO_KEY] ?: "")
                .putOptionalInt(KEY_LAST_CHECKOUT_HOROO_ID, legacySnapshot[LEGACY_LAST_HOROO_ID_KEY])
                .putString(KEY_LAST_CHECKOUT_BUILDING, legacySnapshot[LEGACY_LAST_BUILDING_KEY] ?: "")
                .putString(KEY_LAST_CHECKOUT_APARTMENT, legacySnapshot[LEGACY_LAST_APARTMENT_KEY] ?: "")
                .putBoolean(KEY_NOTIF_ORDERS, legacySnapshot[LEGACY_NOTIF_ORDERS_KEY] ?: true)
                .putBoolean(KEY_NOTIF_PROMOS, legacySnapshot[LEGACY_NOTIF_PROMOS_KEY] ?: true)
                .putBoolean(KEY_NOTIF_NEW_ARRIVALS, legacySnapshot[LEGACY_NOTIF_NEW_ARRIVALS_KEY] ?: false)
                .putInt(KEY_MIGRATION_VERSION, MIGRATION_VERSION)
                .apply()

            legacyPrefs.edit { prefs -> prefs.clear() }
            loadState()
        } catch (error: Exception) {
            if (!QaEnvironment.enabled) FirebaseCrashlytics.getInstance().recordException(error)
            UserPreferenceSnapshot(
                lastCheckoutPhone = legacySnapshot[LEGACY_LAST_PHONE_KEY] ?: "",
                lastVerifiedCheckoutPhone = legacySnapshot[LEGACY_LAST_VERIFIED_PHONE_KEY] ?: "",
                lastVerifiedCheckoutPhoneAtMs = legacySnapshot[LEGACY_LAST_VERIFIED_PHONE_AT_KEY] ?: 0L,
                lastVerifiedCheckoutPhoneUserId = legacySnapshot[LEGACY_LAST_VERIFIED_PHONE_USER_ID_KEY] ?: "",
                lastCheckoutDistrict = legacySnapshot[LEGACY_LAST_DISTRICT_KEY] ?: "",
                lastCheckoutDistrictId = legacySnapshot[LEGACY_LAST_DISTRICT_ID_KEY],
                lastCheckoutKhoroo = legacySnapshot[LEGACY_LAST_KHOROO_KEY] ?: "",
                lastCheckoutHorooId = legacySnapshot[LEGACY_LAST_HOROO_ID_KEY],
                lastCheckoutBuilding = legacySnapshot[LEGACY_LAST_BUILDING_KEY] ?: "",
                lastCheckoutApartment = legacySnapshot[LEGACY_LAST_APARTMENT_KEY] ?: "",
                orderNotifications = legacySnapshot[LEGACY_NOTIF_ORDERS_KEY] ?: true,
                promoNotifications = legacySnapshot[LEGACY_NOTIF_PROMOS_KEY] ?: true,
                newArrivalNotifications = legacySnapshot[LEGACY_NOTIF_NEW_ARRIVALS_KEY] ?: false
            )
        }
    }

    private fun loadState(): UserPreferenceSnapshot {
        return UserPreferenceSnapshot(
            checkoutDeliveryOption = DeliveryOption.entries.firstOrNull {
                it.name == encryptedPrefs.getString(KEY_CHECKOUT_DELIVERY_OPTION, null)
            } ?: DeliveryOption.DELIVERY,
            lastCheckoutPhone = encryptedPrefs.getString(KEY_LAST_CHECKOUT_PHONE, "") ?: "",
            lastVerifiedCheckoutPhone = encryptedPrefs.getString(KEY_LAST_VERIFIED_CHECKOUT_PHONE, "") ?: "",
            lastVerifiedCheckoutPhoneAtMs = encryptedPrefs.getLong(KEY_LAST_VERIFIED_CHECKOUT_PHONE_AT, 0L),
            lastVerifiedCheckoutPhoneUserId = encryptedPrefs.getString(KEY_LAST_VERIFIED_CHECKOUT_PHONE_USER_ID, "") ?: "",
            lastCheckoutDistrict = encryptedPrefs.getString(KEY_LAST_CHECKOUT_DISTRICT, "") ?: "",
            lastCheckoutDistrictId = encryptedPrefs.getOptionalInt(KEY_LAST_CHECKOUT_DISTRICT_ID),
            lastCheckoutKhoroo = encryptedPrefs.getString(KEY_LAST_CHECKOUT_KHOROO, "") ?: "",
            lastCheckoutHorooId = encryptedPrefs.getOptionalInt(KEY_LAST_CHECKOUT_HOROO_ID),
            lastCheckoutBuilding = encryptedPrefs.getString(KEY_LAST_CHECKOUT_BUILDING, "") ?: "",
            lastCheckoutApartment = encryptedPrefs.getString(KEY_LAST_CHECKOUT_APARTMENT, "") ?: "",
            orderNotifications = encryptedPrefs.getBoolean(KEY_NOTIF_ORDERS, true),
            promoNotifications = encryptedPrefs.getBoolean(KEY_NOTIF_PROMOS, true),
            newArrivalNotifications = encryptedPrefs.getBoolean(KEY_NOTIF_NEW_ARRIVALS, false)
        )
    }

    private suspend fun editPreferences(update: SharedPreferences.Editor.() -> Unit) =
        withContext(ioDispatcher + NonCancellable) {
            ensureInitialized()
            writeMutex.withLock {
                encryptedPrefs.edit().apply(update).apply()
                state.value = loadState()
            }
        }

    private fun SharedPreferences.getOptionalInt(key: String): Int? {
        return if (contains(key)) getInt(key, 0) else null
    }

    private fun SharedPreferences.Editor.putOptionalInt(
        key: String,
        value: Int?
    ): SharedPreferences.Editor {
        return if (value == null) remove(key) else putInt(key, value)
    }

    companion object {
        private const val SECURE_PREFS_NAME = "user_preferences_secure"
        private const val KEY_CHECKOUT_DELIVERY_OPTION = "checkout_delivery_option"
        private const val MIGRATION_VERSION = 1
        private const val KEY_LAST_CHECKOUT_PHONE = "last_checkout_phone"
        private const val KEY_LAST_VERIFIED_CHECKOUT_PHONE = "last_verified_checkout_phone"
        private const val KEY_LAST_VERIFIED_CHECKOUT_PHONE_AT = "last_verified_checkout_phone_at"
        private const val KEY_LAST_VERIFIED_CHECKOUT_PHONE_USER_ID = "last_verified_checkout_phone_user_id"
        private const val KEY_LAST_CHECKOUT_DISTRICT = "last_checkout_district"
        private const val KEY_LAST_CHECKOUT_DISTRICT_ID = "last_checkout_district_id"
        private const val KEY_LAST_CHECKOUT_KHOROO = "last_checkout_khoroo"
        private const val KEY_LAST_CHECKOUT_HOROO_ID = "last_checkout_horoo_id"
        private const val KEY_LAST_CHECKOUT_BUILDING = "last_checkout_building"
        private const val KEY_LAST_CHECKOUT_APARTMENT = "last_checkout_apartment"
        private const val KEY_NOTIF_ORDERS = "notif_orders"
        private const val KEY_NOTIF_PROMOS = "notif_promos"
        private const val KEY_NOTIF_NEW_ARRIVALS = "notif_new_arrivals"
        private const val KEY_MIGRATION_VERSION = "migration_version"

        private val LEGACY_LAST_PHONE_KEY = stringPreferencesKey(KEY_LAST_CHECKOUT_PHONE)
        private val LEGACY_LAST_VERIFIED_PHONE_KEY = stringPreferencesKey(KEY_LAST_VERIFIED_CHECKOUT_PHONE)
        private val LEGACY_LAST_VERIFIED_PHONE_AT_KEY = longPreferencesKey(KEY_LAST_VERIFIED_CHECKOUT_PHONE_AT)
        private val LEGACY_LAST_VERIFIED_PHONE_USER_ID_KEY = stringPreferencesKey(KEY_LAST_VERIFIED_CHECKOUT_PHONE_USER_ID)
        private val LEGACY_LAST_DISTRICT_KEY = stringPreferencesKey(KEY_LAST_CHECKOUT_DISTRICT)
        private val LEGACY_LAST_DISTRICT_ID_KEY = intPreferencesKey(KEY_LAST_CHECKOUT_DISTRICT_ID)
        private val LEGACY_LAST_KHOROO_KEY = stringPreferencesKey(KEY_LAST_CHECKOUT_KHOROO)
        private val LEGACY_LAST_HOROO_ID_KEY = intPreferencesKey(KEY_LAST_CHECKOUT_HOROO_ID)
        private val LEGACY_LAST_BUILDING_KEY = stringPreferencesKey(KEY_LAST_CHECKOUT_BUILDING)
        private val LEGACY_LAST_APARTMENT_KEY = stringPreferencesKey(KEY_LAST_CHECKOUT_APARTMENT)
        private val LEGACY_NOTIF_ORDERS_KEY = booleanPreferencesKey(KEY_NOTIF_ORDERS)
        private val LEGACY_NOTIF_PROMOS_KEY = booleanPreferencesKey(KEY_NOTIF_PROMOS)
        private val LEGACY_NOTIF_NEW_ARRIVALS_KEY = booleanPreferencesKey(KEY_NOTIF_NEW_ARRIVALS)
    }
}
