package mn.reflex.core.network

import java.io.IOException
import okhttp3.Interceptor
import okhttp3.Response

object QaEnvironment {
    const val projectId = "demo-reflex-release-qa"
    const val host = "10.0.2.2"
    val enabled: Boolean = BuildConfig.DEBUG && BuildConfig.REFLEX_QA_EMULATORS
    val backendUrl: String = BuildConfig.REFLEX_BACKEND_BASE_URL
}

class EmulatorOnlyInterceptor : Interceptor {
    override fun intercept(chain: Interceptor.Chain): Response {
        val url = chain.request().url
        if (url.host != QaEnvironment.host || url.scheme != "http" || url.port !in 1024..65535) {
            throw IOException("QA blocks non-emulator traffic")
        }
        return chain.proceed(chain.request())
    }
}
