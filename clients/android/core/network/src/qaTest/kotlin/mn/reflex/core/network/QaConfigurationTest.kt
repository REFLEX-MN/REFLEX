package mn.reflex.core.network

import java.net.Proxy
import kotlinx.coroutines.test.runTest
import mn.reflex.core.network.algolia.AlgoliaDataSource
import mn.reflex.core.network.firebase.appCheckToken
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

class QaConfigurationTest {
    @Test
    fun `QA selects only the demo host and skips App Check without Firebase initialization`() = runTest {
        assertTrue(QaEnvironment.enabled)
        assertEquals("demo-reflex-release-qa", QaEnvironment.projectId)
        assertTrue(QaEnvironment.backendUrl.startsWith("http://10.0.2.2:"))
        assertNull(appCheckToken())
        assertNull(appCheckToken(true))
        val client = NetworkModule.provideOkHttpClient()
        assertFalse(client.followRedirects)
        assertFalse(client.followSslRedirects)
        assertEquals(Proxy.NO_PROXY, client.proxy)
        assertTrue(client.interceptors.any { it is EmulatorOnlyInterceptor })
    }

    @Test
    fun `QA refuses hosted search before loading search config`() = runTest {
        val client = NetworkModule.provideOkHttpClient().newBuilder().addInterceptor {
            error("Hosted search must not make an HTTP request in QA")
        }.build()
        try {
            AlgoliaDataSource(client, kotlinx.coroutines.Dispatchers.Unconfined).search("dress")
            fail("Expected disabled search")
        } catch (expected: IllegalStateException) {
            assertEquals("Hosted search is disabled in emulator QA", expected.message)
        }
    }
}
