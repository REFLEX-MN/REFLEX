package mn.reflex

import android.app.Application
import com.google.firebase.FirebaseApp
import com.google.firebase.appcheck.FirebaseAppCheck
import com.google.firebase.appcheck.debug.DebugAppCheckProviderFactory
import com.google.firebase.appcheck.playintegrity.PlayIntegrityAppCheckProviderFactory
import com.google.firebase.auth.FirebaseAuth
import dagger.hilt.android.HiltAndroidApp
import javax.inject.Inject
import mn.reflex.service.DeviceTokenRegistrar
import mn.reflex.service.NotificationChannels
import mn.reflex.core.network.QaEnvironment

/**
 * REFLEX Application class.
 * Initializes Hilt dependency injection and Firebase.
 */
@HiltAndroidApp
class ReflexApplication : Application() {
    @Inject lateinit var firebaseAuth: FirebaseAuth

    override fun onCreate() {
        FirebaseRuntime.initialize(this)
        super.onCreate()

        if (QaEnvironment.enabled) {
            OrderUpdateBadgeStore.init(this)
            return
        }

        // Initialize Firebase
        FirebaseApp.initializeApp(this)
        FirebaseAppCheck.getInstance().installAppCheckProviderFactory(
            if (BuildConfig.DEBUG) {
                DebugAppCheckProviderFactory.getInstance()
            } else {
                PlayIntegrityAppCheckProviderFactory.getInstance()
            }
        )
        AppConfigMonitor.start()
        OrderUpdateBadgeStore.init(this)
        NotificationChannels.create(this)

        firebaseAuth.addAuthStateListener { auth ->
            if (auth.currentUser != null) {
                DeviceTokenRegistrar.syncNotificationPermission(
                    context = this,
                    granted = androidx.core.app.NotificationManagerCompat.from(this).areNotificationsEnabled(),
                    refreshRemotePreferences = true,
                    reason = "auth_state"
                )
            }
        }
    }
}
