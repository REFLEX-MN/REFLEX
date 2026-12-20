package mn.reflex.core.common

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import androidx.annotation.RequiresPermission
import dagger.hilt.android.qualifiers.ApplicationContext
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import javax.inject.Inject
import javax.inject.Singleton

@Singleton
class ConnectivityMonitor @Inject constructor(
    @ApplicationContext private val context: Context
) {
    val isOnline: Flow<Boolean>
        @SuppressLint("MissingPermission")
        get() = callbackFlow {
            val connectivityManager = getConnectivityManager()

            val callback = object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) {
                    trySend(connectivityManager.hasValidatedInternet())
                }

                override fun onLost(network: Network) {
                    trySend(connectivityManager.hasValidatedInternet())
                }

                override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) {
                    trySend(connectivityManager.hasValidatedInternet())
                }
            }

            registerCallback(connectivityManager, callback)
            trySend(connectivityManager.hasValidatedInternet())

            awaitClose { connectivityManager.unregisterNetworkCallback(callback) }
        }.distinctUntilChanged()

    private fun getConnectivityManager(): ConnectivityManager {
        return context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
    }

    @RequiresPermission(Manifest.permission.ACCESS_NETWORK_STATE)
    @SuppressLint("MissingPermission")
    private fun registerCallback(
        connectivityManager: ConnectivityManager,
        callback: ConnectivityManager.NetworkCallback
    ) {
        connectivityManager.registerDefaultNetworkCallback(callback)
    }

    @RequiresPermission(Manifest.permission.ACCESS_NETWORK_STATE)
    @SuppressLint("MissingPermission")
    private fun getActiveCapabilities(
        connectivityManager: ConnectivityManager
    ): NetworkCapabilities? {
        val activeNetwork = connectivityManager.activeNetwork
        return connectivityManager.getNetworkCapabilities(activeNetwork)
    }

    @RequiresPermission(Manifest.permission.ACCESS_NETWORK_STATE)
    private fun ConnectivityManager.hasValidatedInternet(): Boolean {
        val caps = getActiveCapabilities(this) ?: return false
        return hasValidatedInternet(
            hasInternetCapability = caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET),
            hasValidatedCapability = caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
        )
    }
}

internal fun hasValidatedInternet(
    hasInternetCapability: Boolean,
    hasValidatedCapability: Boolean
): Boolean = hasInternetCapability && hasValidatedCapability
