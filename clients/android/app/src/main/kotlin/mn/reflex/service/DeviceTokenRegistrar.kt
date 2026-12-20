package mn.reflex.service

import android.content.Context
import android.util.Log
import dagger.hilt.EntryPoint
import dagger.hilt.InstallIn
import dagger.hilt.android.EntryPointAccessors
import dagger.hilt.components.SingletonComponent
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import mn.reflex.BuildConfig
import mn.reflex.core.data.notifications.NotificationRegistrationService

object DeviceTokenRegistrar {
    private const val TAG = "DeviceTokenRegistrar"
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    fun registerCurrentToken(context: Context, trigger: String = "manual") {
        scope.launch {
            runCatching {
                entryPoint(context).notificationRegistrationService().registerCurrentToken()
            }.onFailure { error ->
                debug("Failed to register current token trigger=$trigger error=${error.message}")
            }
        }
    }

    fun registerToken(context: Context, token: String) {
        scope.launch {
            runCatching {
                entryPoint(context).notificationRegistrationService().registerToken(token)
            }.onFailure { error ->
                debug("Failed to register token error=${error.message}")
            }
        }
    }

    fun deactivateCurrentToken(context: Context, reason: String = "manual") {
        scope.launch {
            runCatching {
                entryPoint(context).notificationRegistrationService().deactivateCurrentInstallation()
            }.onFailure { error ->
                debug("Failed to deactivate token reason=$reason error=${error.message}")
            }
        }
    }

    fun syncNotificationPermission(
        context: Context,
        granted: Boolean = false,
        refreshRemotePreferences: Boolean = false,
        reason: String = "permission_sync"
    ) {
        scope.launch {
            runCatching {
                entryPoint(context).notificationRegistrationService().syncNotificationPermission(
                    granted = granted,
                    refreshRemotePreferences = refreshRemotePreferences
                )
            }.onFailure { error ->
                debug("Failed to sync notification permission granted=$granted reason=$reason error=${error.message}")
            }
        }
    }

    fun clearRegistrationState(context: Context) {
        entryPoint(context).notificationRegistrationService().clearLocalRegistrationState()
    }

    private fun debug(message: String) {
        if (BuildConfig.DEBUG) Log.d(TAG, message)
    }

    private fun entryPoint(context: Context): DeviceTokenRegistrarEntryPoint {
        return EntryPointAccessors.fromApplication(
            context.applicationContext,
            DeviceTokenRegistrarEntryPoint::class.java
        )
    }

    @EntryPoint
    @InstallIn(SingletonComponent::class)
    interface DeviceTokenRegistrarEntryPoint {
        fun notificationRegistrationService(): NotificationRegistrationService
    }
}
