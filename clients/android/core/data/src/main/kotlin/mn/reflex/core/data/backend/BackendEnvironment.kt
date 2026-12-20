package mn.reflex.core.data.backend

import javax.inject.Inject
import javax.inject.Singleton
import mn.reflex.core.data.BuildConfig
import mn.reflex.core.network.QaEnvironment

@Singleton
class BackendEnvironment @Inject constructor() {
    val baseUrl: String = (if (QaEnvironment.enabled) QaEnvironment.backendUrl else BuildConfig.REFLEX_BACKEND_BASE_URL)
        .trim().removeSuffix("/")
}
