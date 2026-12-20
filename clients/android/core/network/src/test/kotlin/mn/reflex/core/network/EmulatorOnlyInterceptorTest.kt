package mn.reflex.core.network

import io.mockk.every
import io.mockk.mockk
import io.mockk.verify
import java.io.IOException
import okhttp3.Interceptor
import okhttp3.Request
import okhttp3.Response
import org.junit.Assert.assertSame
import org.junit.Assert.assertThrows
import org.junit.Test

class EmulatorOnlyInterceptorTest {
    @Test
    fun `blocks remote hosts and alternate transports before connecting`() {
        listOf(
            "https://shop.example.invalid",
            "https://10.0.2.2:5001",
            "http://10.0.2.2.attacker.invalid:5001",
            "http://127.0.0.1:5001",
            "http://10.0.2.2:80"
        ).forEach { url ->
            val chain = mockk<Interceptor.Chain>()
            every { chain.request() } returns Request.Builder().url(url).build()
            assertThrows(IOException::class.java) { EmulatorOnlyInterceptor().intercept(chain) }
            verify(exactly = 0) { chain.proceed(any()) }
        }
    }

    @Test
    fun `permits the emulator host on a local service port`() {
        val chain = mockk<Interceptor.Chain>()
        val request = Request.Builder().url("http://10.0.2.2:5001/demo-reflex-release-qa/asia-east2/api").build()
        val response = mockk<Response>()
        every { chain.request() } returns request
        every { chain.proceed(request) } returns response
        assertSame(response, EmulatorOnlyInterceptor().intercept(chain))
    }
}
