package mn.reflex

import com.google.firebase.crashlytics.FirebaseCrashlytics
import com.google.firebase.remoteconfig.FirebaseRemoteConfig
import com.google.firebase.remoteconfig.FirebaseRemoteConfigSettings
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import mn.reflex.core.network.QaEnvironment

internal object AppConfigMonitor {
    private const val MinimumAppVersionKey = "minimumAppVersion"
    private const val LatestAppVersionKey = "latestAppVersion"
    private const val ForceUpdateKey = "forceUpdate"

    private val _updateRequired = MutableStateFlow(false)

    /** True when Remote Config says this build is below the minimum and forceUpdate is on. */
    val updateRequired: StateFlow<Boolean> = _updateRequired.asStateFlow()

    fun start() {
        if (QaEnvironment.enabled) return
        val remoteConfig = FirebaseRemoteConfig.getInstance()
        remoteConfig.setConfigSettingsAsync(
            FirebaseRemoteConfigSettings.Builder()
                .setMinimumFetchIntervalInSeconds(if (BuildConfig.DEBUG) 0 else 3600)
                .build()
        )
        remoteConfig.setDefaultsAsync(
            mapOf(
                MinimumAppVersionKey to "1.0.0",
                LatestAppVersionKey to "1.0.0",
                ForceUpdateKey to false
            )
        )
        remoteConfig.fetchAndActivate().addOnCompleteListener {
            checkAppVersion(remoteConfig)
        }
    }

    private fun checkAppVersion(remoteConfig: FirebaseRemoteConfig) {
        val minimumVersion = remoteConfig.getString(MinimumAppVersionKey)
        if (minimumVersion.isBlank()) {
            _updateRequired.value = false
            return
        }
        val currentVersion = BuildConfig.VERSION_NAME
        val outdated = compareVersions(currentVersion, minimumVersion) < 0
        if (outdated) {
            FirebaseCrashlytics.getInstance().log(
                "version_outdated current_version=$currentVersion minimum_version=$minimumVersion"
            )
        }
        _updateRequired.value = outdated && remoteConfig.getBoolean(ForceUpdateKey)
    }

    internal fun compareVersions(left: String, right: String): Int {
        val leftParts = versionParts(left)
        val rightParts = versionParts(right)
        val maxLength = maxOf(leftParts.size, rightParts.size)

        for (index in 0 until maxLength) {
            val leftPart = leftParts.getOrElse(index) { 0 }
            val rightPart = rightParts.getOrElse(index) { 0 }
            if (leftPart < rightPart) return -1
            if (leftPart > rightPart) return 1
        }

        return 0
    }

    private fun versionParts(version: String): List<Int> =
        version.split(".").mapNotNull { it.toIntOrNull() }
}
