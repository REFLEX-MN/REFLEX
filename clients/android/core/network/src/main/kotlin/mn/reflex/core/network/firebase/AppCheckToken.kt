package mn.reflex.core.network.firebase

import com.google.firebase.appcheck.FirebaseAppCheck
import kotlinx.coroutines.tasks.await
import mn.reflex.core.network.QaEnvironment

suspend fun appCheckToken(forceRefresh: Boolean = false): String? {
    if (QaEnvironment.enabled) return null
    return FirebaseAppCheck.getInstance().getAppCheckToken(forceRefresh).await().token
}
