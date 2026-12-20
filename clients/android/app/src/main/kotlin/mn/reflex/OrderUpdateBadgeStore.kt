package mn.reflex

import android.content.Context
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

object OrderUpdateBadgeStore {
    private const val PREFS_NAME = "reflex_notifications"
    private const val KEY_HAS_UNREAD_ORDER_UPDATE = "has_unread_order_update"
    private const val KEY_UNREAD_ORDER_ID = "unread_order_id"

    private val _hasUnreadOrderUpdate = MutableStateFlow(false)
    val hasUnreadOrderUpdate: StateFlow<Boolean> = _hasUnreadOrderUpdate.asStateFlow()
    private val _unreadOrderId = MutableStateFlow<String?>(null)
    val unreadOrderId: StateFlow<String?> = _unreadOrderId.asStateFlow()

    @Volatile
    private var initialized = false

    fun init(context: Context) {
        if (initialized) return
        val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        _hasUnreadOrderUpdate.value = prefs.getBoolean(KEY_HAS_UNREAD_ORDER_UPDATE, false)
        _unreadOrderId.value = prefs.getString(KEY_UNREAD_ORDER_ID, null)
        initialized = true
    }

    fun markUnread(context: Context, orderId: String? = null) {
        val appContext = context.applicationContext
        appContext
            .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_HAS_UNREAD_ORDER_UPDATE, true)
            .putString(KEY_UNREAD_ORDER_ID, orderId)
            .apply()
        _hasUnreadOrderUpdate.value = true
        _unreadOrderId.value = orderId
    }

    fun clearMatching(context: Context, orderId: String) {
        if (_unreadOrderId.value != orderId) return
        clear(context)
    }

    fun clear(context: Context) {
        val appContext = context.applicationContext
        appContext
            .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_HAS_UNREAD_ORDER_UPDATE, false)
            .remove(KEY_UNREAD_ORDER_ID)
            .apply()
        _hasUnreadOrderUpdate.value = false
        _unreadOrderId.value = null
    }
}
