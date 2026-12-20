package mn.reflex.core.data.session

import android.content.Context
import android.content.SharedPreferences
import java.util.UUID
import dagger.hilt.android.qualifiers.ApplicationContext
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import mn.reflex.core.data.security.EncryptedPreferencesFactory
import mn.reflex.core.domain.model.QPayInvoice

@Serializable
private data class PendingCheckoutRequest(
    val idempotencyKey: String,
    val requestFingerprint: String,
    val orderId: String? = null
)

@Serializable
data class PendingCheckoutSession(
    val orderId: String,
    val invoice: QPayInvoice,
    val amount: Long,
    val deliveryOption: String = "delivery",
    val itemCount: Int = 0,
    val clearCartOnSuccess: Boolean = true,
    val createdAtMs: Long = System.currentTimeMillis(),
    val finalizationState: String = FINALIZATION_PENDING,
    val finalizedAtMs: Long? = null
) {
    companion object {
        const val FINALIZATION_PENDING = "pending"
        const val FINALIZATION_FINALIZING = "finalizing"
        const val FINALIZATION_FINALIZED = "finalized"
        const val FINALIZATION_FAILED = "finalize_failed"
    }
}

@Singleton
class CheckoutSessionStore internal constructor(
    private val prefs: SharedPreferences
) {
    @Inject
    constructor(
        @ApplicationContext context: Context
    ) : this(EncryptedPreferencesFactory.create(context, PREFS_NAME))

    constructor() : this(InMemorySharedPreferences())

    private val json = Json { ignoreUnknownKeys = true }
    private val _pendingSession = MutableStateFlow(loadSession())
    val pendingSession: StateFlow<PendingCheckoutSession?> = _pendingSession.asStateFlow()

    @Synchronized
    fun setPendingSession(
        orderId: String,
        invoice: QPayInvoice,
        amount: Long,
        deliveryOption: String = "delivery",
        itemCount: Int = 0,
        clearCartOnSuccess: Boolean = true,
        createdAtMs: Long = System.currentTimeMillis(),
        finalizationState: String = PendingCheckoutSession.FINALIZATION_PENDING,
        finalizedAtMs: Long? = null,
        requestKey: String? = null
    ): Boolean {
        val request = loadPendingRequest()
        if (requestKey != null && request?.idempotencyKey != requestKey) return false
        val session = PendingCheckoutSession(
            orderId = orderId,
            invoice = invoice,
            amount = amount,
            deliveryOption = deliveryOption,
            itemCount = itemCount,
            clearCartOnSuccess = clearCartOnSuccess,
            createdAtMs = createdAtMs,
            finalizationState = finalizationState,
            finalizedAtMs = finalizedAtMs
        )
        val edit = prefs.edit().putString(KEY_PENDING_SESSION, json.encodeToString(session))
        if (request != null) {
            edit.putString(KEY_PENDING_REQUEST, json.encodeToString(request.copy(orderId = orderId)))
        }
        edit.apply()
        _pendingSession.value = session
        return true
    }

    @Synchronized
    fun updateFinalizationState(
        finalizationState: String,
        finalizedAtMs: Long? = null
    ) {
        val current = _pendingSession.value ?: return
        persistSession(
            current.copy(
                finalizationState = finalizationState,
                finalizedAtMs = finalizedAtMs
            )
        )
    }

    @Synchronized
    fun consumePendingSession(): PendingCheckoutSession? {
        val current = _pendingSession.value
        clear()
        return current
    }

    @Synchronized
    fun pendingRequestKey(requestFingerprint: String): String {
        val current = loadPendingRequest()
        if (current != null && current.requestFingerprint == requestFingerprint) {
            return current.idempotencyKey
        }

        val next = PendingCheckoutRequest(
            idempotencyKey = UUID.randomUUID().toString(),
            requestFingerprint = requestFingerprint
        )
        prefs.edit()
            .putString(KEY_PENDING_REQUEST, json.encodeToString(next))
            .apply()
        return next.idempotencyKey
    }

    @Synchronized
    fun clearPendingRequest(expectedKey: String? = null) {
        if (expectedKey != null && loadPendingRequest()?.idempotencyKey != expectedKey) return
        prefs.edit().remove(KEY_PENDING_REQUEST).apply()
    }

    @Synchronized
    fun completePendingRequest(orderId: String) {
        if (loadPendingRequest()?.orderId != orderId) return
        prefs.edit().remove(KEY_PENDING_REQUEST).apply()
    }

    @Synchronized
    fun clearPendingSession(expectedOrderId: String? = null) {
        val session = _pendingSession.value ?: return
        if (expectedOrderId != null && session.orderId != expectedOrderId) return
        val edit = prefs.edit().remove(KEY_PENDING_SESSION)
        if (loadPendingRequest()?.orderId == session.orderId) {
            edit.remove(KEY_PENDING_REQUEST)
        }
        edit.apply()
        _pendingSession.value = null
    }

    @Synchronized
    fun clear() {
        prefs.edit()
            .remove(KEY_PENDING_SESSION)
            .remove(KEY_PENDING_REQUEST)
            .apply()
        _pendingSession.value = null
    }

    private fun persistSession(session: PendingCheckoutSession) {
        prefs.edit()
            .putString(KEY_PENDING_SESSION, json.encodeToString(session))
            .apply()
        _pendingSession.value = session
    }

    private fun loadSession(): PendingCheckoutSession? {
        val raw = prefs.getString(KEY_PENDING_SESSION, null) ?: return null
        return runCatching {
            json.decodeFromString<PendingCheckoutSession>(raw)
        }.getOrNull()
    }

    private fun loadPendingRequest(): PendingCheckoutRequest? {
        val raw = prefs.getString(KEY_PENDING_REQUEST, null) ?: return null
        return runCatching {
            json.decodeFromString<PendingCheckoutRequest>(raw)
        }.getOrNull()
    }

    companion object {
        private const val PREFS_NAME = "checkout_session_secure"
        private const val KEY_PENDING_SESSION = "pending_session"
        private const val KEY_PENDING_REQUEST = "pending_request"
    }
}

internal class InMemorySharedPreferences : SharedPreferences {
    private val data = LinkedHashMap<String, Any>()

    override fun getAll(): MutableMap<String, *> = data.toMutableMap()

    override fun getString(key: String?, defValue: String?): String? =
        data[key] as? String ?: defValue

    override fun getStringSet(key: String?, defValues: MutableSet<String>?): MutableSet<String>? =
        @Suppress("UNCHECKED_CAST")
        (data[key] as? MutableSet<String>) ?: defValues

    override fun getInt(key: String?, defValue: Int): Int = data[key] as? Int ?: defValue

    override fun getLong(key: String?, defValue: Long): Long = data[key] as? Long ?: defValue

    override fun getFloat(key: String?, defValue: Float): Float = data[key] as? Float ?: defValue

    override fun getBoolean(key: String?, defValue: Boolean): Boolean = data[key] as? Boolean ?: defValue

    override fun contains(key: String?): Boolean = data.containsKey(key)

    override fun edit(): SharedPreferences.Editor = EditorImpl(data)

    override fun registerOnSharedPreferenceChangeListener(listener: SharedPreferences.OnSharedPreferenceChangeListener?) = Unit

    override fun unregisterOnSharedPreferenceChangeListener(listener: SharedPreferences.OnSharedPreferenceChangeListener?) = Unit

    private class EditorImpl(
        private val backing: LinkedHashMap<String, Any>
    ) : SharedPreferences.Editor {
        private val pending = LinkedHashMap<String, Any?>()
        private var clearRequested = false

        override fun putString(key: String?, value: String?): SharedPreferences.Editor = apply {
            if (key != null) pending[key] = value
        }

        override fun putStringSet(key: String?, values: MutableSet<String>?): SharedPreferences.Editor = apply {
            if (key != null) pending[key] = values
        }

        override fun putInt(key: String?, value: Int): SharedPreferences.Editor = apply {
            if (key != null) pending[key] = value
        }

        override fun putLong(key: String?, value: Long): SharedPreferences.Editor = apply {
            if (key != null) pending[key] = value
        }

        override fun putFloat(key: String?, value: Float): SharedPreferences.Editor = apply {
            if (key != null) pending[key] = value
        }

        override fun putBoolean(key: String?, value: Boolean): SharedPreferences.Editor = apply {
            if (key != null) pending[key] = value
        }

        override fun remove(key: String?): SharedPreferences.Editor = apply {
            if (key != null) pending[key] = null
        }

        override fun clear(): SharedPreferences.Editor = apply {
            clearRequested = true
        }

        override fun commit(): Boolean {
            apply()
            return true
        }

        override fun apply() {
            if (clearRequested) backing.clear()
            pending.forEach { (key, value) ->
                if (value == null) backing.remove(key) else backing[key] = value
            }
            pending.clear()
            clearRequested = false
        }
    }
}
