package mn.reflex.analytics

import android.os.Bundle
import com.google.firebase.analytics.FirebaseAnalytics
import dagger.Lazy
import javax.inject.Inject
import javax.inject.Singleton
import mn.reflex.core.common.AnalyticsTracker
import mn.reflex.core.network.QaEnvironment

@Singleton
class FirebaseAnalyticsTracker @Inject constructor(
    private val firebaseAnalytics: Lazy<FirebaseAnalytics>
) : AnalyticsTracker {
    override fun trackEvent(name: String, params: Map<String, String>) {
        if (QaEnvironment.enabled) return
        firebaseAnalytics.get().logEvent(name, Bundle().apply {
            params.forEach { (key, value) ->
                putString(key, value)
            }
        })
    }
}
