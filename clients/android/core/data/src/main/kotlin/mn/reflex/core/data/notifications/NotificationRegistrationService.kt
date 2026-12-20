package mn.reflex.core.data.notifications

import android.content.Context
import androidx.core.app.NotificationManagerCompat
import com.google.firebase.auth.FirebaseAuth
import mn.reflex.core.network.firebase.appCheckToken
import com.google.firebase.messaging.FirebaseMessaging
import dagger.hilt.android.qualifiers.ApplicationContext
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.tasks.await
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import mn.reflex.core.common.IoDispatcher
import mn.reflex.core.data.backend.BackendEnvironment
import mn.reflex.core.data.local.UserPreferencesDataStore
import mn.reflex.core.network.QaEnvironment
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

@Serializable
private data class DeviceInstallationRequest(
    val token: String,
    val platform: String,
    val appId: String
)

@Serializable
private data class DeviceInstallationResponse(
    val id: String,
    val tokenHash: String,
    val isActive: Boolean
)

@Serializable
private data class DeviceInstallationDeactivateResponse(
    val deactivated: Boolean
)

@Serializable
private data class NotificationPreferenceUpdateRequest(
    val orderUpdates: Boolean,
    val promotions: Boolean,
    val newArrivals: Boolean
)

@Serializable
private data class NotificationPreferencesResponse(
    val userId: String,
    val orderUpdates: Boolean,
    val promotions: Boolean,
    val newArrivals: Boolean
)

@Singleton
class NotificationRegistrationService @Inject constructor(
    @ApplicationContext private val context: Context,
    private val auth: FirebaseAuth,
    private val httpClient: OkHttpClient,
    private val backendEnvironment: BackendEnvironment,
    private val userPreferencesDataStore: UserPreferencesDataStore,
    @IoDispatcher private val ioDispatcher: CoroutineDispatcher
) {
    private val json = Json {
        ignoreUnknownKeys = true
        encodeDefaults = true
        explicitNulls = false
    }

    suspend fun registerCurrentToken() = withContext(ioDispatcher) {
        if (QaEnvironment.enabled) return@withContext
        val token = FirebaseMessaging.getInstance().token.await().trim()
        if (token.isNotEmpty()) {
            registerTokenInternal(token)
        }
    }

    suspend fun registerToken(token: String) = withContext(ioDispatcher) {
        registerTokenInternal(token)
    }

    suspend fun deactivateCurrentInstallation() = withContext(ioDispatcher) {
        val installationId = registrationPrefs()
            .getString(KEY_INSTALLATION_ID, null)
            ?.takeIf { it.isNotBlank() }
            ?: return@withContext
        val authToken = currentAuthToken(forceRefresh = true) ?: return@withContext

        val response = request<DeviceInstallationDeactivateResponse, Unit>(
            path = "/v1/notifications/installations/$installationId",
            method = "DELETE",
            authToken = authToken
        )
        if (response.deactivated) {
            clearRegistrationState()
        }
    }

    suspend fun syncNotificationPermission(
        granted: Boolean,
        refreshRemotePreferences: Boolean = false
    ) = withContext(ioDispatcher) {
        val shouldSyncPreferences = if (refreshRemotePreferences) {
            runCatching { loadPreferencesInternal() }.getOrDefault(false)
        } else {
            true
        }
        if (shouldSyncPreferences) {
            syncPreferencesInternal()
        }
        if (granted) {
            registerCurrentToken()
        } else {
            deactivateCurrentInstallation()
        }
    }

    suspend fun syncCurrentState() = withContext(ioDispatcher) {
        syncNotificationPermission(NotificationManagerCompat.from(context).areNotificationsEnabled())
    }

    suspend fun syncPreferences() = withContext(ioDispatcher) {
        syncPreferencesInternal()
    }

    suspend fun loadPreferences() = withContext(ioDispatcher) {
        loadPreferencesInternal()
    }

    private suspend fun loadPreferencesInternal(): Boolean {
        val authToken = currentAuthToken() ?: return false
        val response = request<NotificationPreferencesResponse, Unit>(
            path = "/v1/notifications/preferences",
            method = "GET",
            authToken = authToken
        )
        userPreferencesDataStore.setNotificationPreferences(
            orderUpdates = response.orderUpdates,
            promotions = response.promotions,
            newArrivals = response.newArrivals
        )
        return true
    }

    fun clearLocalRegistrationState() {
        clearRegistrationState()
    }

    private suspend fun registerTokenInternal(token: String) {
        val trimmedToken = token.trim()
        if (trimmedToken.isEmpty()) return
        val authToken = currentAuthToken() ?: return

        val response = request<DeviceInstallationResponse, DeviceInstallationRequest>(
            path = "/v1/notifications/installations",
            method = "POST",
            authToken = authToken,
            body = DeviceInstallationRequest(
                token = trimmedToken,
                platform = "android",
                appId = context.packageName
            )
        )

        registrationPrefs()
            .edit()
            .putString(KEY_INSTALLATION_ID, response.id)
            .apply()
    }

    private suspend fun syncPreferencesInternal() {
        val authToken = currentAuthToken() ?: return
        request<Unit, NotificationPreferenceUpdateRequest>(
            path = "/v1/notifications/preferences",
            method = "PATCH",
            authToken = authToken,
            body = NotificationPreferenceUpdateRequest(
                orderUpdates = userPreferencesDataStore.orderNotifications.first(),
                promotions = userPreferencesDataStore.promoNotifications.first(),
                newArrivals = userPreferencesDataStore.newArrivalNotifications.first()
            )
        )
    }

    private suspend fun currentAuthToken(forceRefresh: Boolean = false): String? {
        if (QaEnvironment.enabled) return null
        val currentUser = auth.currentUser ?: return null
        return currentUser.getIdToken(forceRefresh).await().token?.takeIf { it.isNotBlank() }
    }

    private suspend inline fun <reified T, reified B : Any> request(
        path: String,
        method: String,
        authToken: String,
        body: B? = null
    ): T {
        val baseUrl = backendEnvironment.baseUrl.trim()
        require(baseUrl.isNotBlank()) { "Backend base URL is missing" }

        val requestBuilder = Request.Builder()
            .url("$baseUrl$path")
            .header("Authorization", "Bearer $authToken")
            .header("Accept", "application/json")

        currentAppCheckToken()?.let { token ->
            requestBuilder.header("X-Firebase-AppCheck", token)
        }

        val requestBody = body?.let {
            json.encodeToString(it).toRequestBody("application/json; charset=utf-8".toMediaType())
        }

        when (method) {
            "GET" -> requestBuilder.get()
            "POST" -> requestBuilder.post(requestBody ?: ByteArray(0).toRequestBody(null))
            "PATCH" -> requestBuilder.patch(requestBody ?: ByteArray(0).toRequestBody(null))
            "DELETE" -> requestBuilder.delete()
            else -> error("Unsupported method: $method")
        }

        httpClient.newCall(requestBuilder.build()).execute().use { response ->
            val rawBody = response.body?.string().orEmpty()
            if (!response.isSuccessful) {
                throw IllegalStateException("Notification sync failed with status ${response.code}")
            }
            if (T::class == Unit::class) {
                @Suppress("UNCHECKED_CAST")
                return Unit as T
            }
            if (rawBody.isBlank()) {
                throw IllegalStateException("Notification sync returned an empty response")
            }
            return json.decodeFromString<T>(rawBody)
        }
    }

    private suspend fun currentAppCheckToken(): String? =
        runCatching {
            appCheckToken()
        }.getOrNull()?.takeIf { it.isNotBlank() }

    private fun registrationPrefs() = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    private fun clearRegistrationState() {
        registrationPrefs()
            .edit()
            .remove(KEY_INSTALLATION_ID)
            .apply()
    }

    companion object {
        private const val PREFS_NAME = "reflex_notification_registration"
        private const val KEY_INSTALLATION_ID = "installation_id"
    }
}
