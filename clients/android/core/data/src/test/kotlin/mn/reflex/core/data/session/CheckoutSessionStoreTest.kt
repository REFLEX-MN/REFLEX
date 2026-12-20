package mn.reflex.core.data.session

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.assertNull
import android.content.SharedPreferences
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import org.junit.Test
import mn.reflex.core.domain.model.QPayInvoice

class CheckoutSessionStoreTest {
    @Test
    fun `logout serializes with invoice response validation and persistence`() {
        val backing = InMemorySharedPreferences()
        val pauseRead = AtomicBoolean(false)
        val validated = CountDownLatch(1)
        val release = CountDownLatch(1)
        val logoutStarted = CountDownLatch(1)
        val cleared = CountDownLatch(1)
        val preferences = object : SharedPreferences by backing {
            override fun getString(key: String?, defValue: String?): String? {
                val value = backing.getString(key, defValue)
                if (key == "pending_request" && pauseRead.compareAndSet(true, false)) {
                    validated.countDown()
                    check(release.await(5, TimeUnit.SECONDS))
                }
                return value
            }
        }
        val store = CheckoutSessionStore(preferences)
        val key = store.pendingRequestKey("checkout")
        val executor = Executors.newFixedThreadPool(2)
        try {
            pauseRead.set(true)
            val response = executor.submit<Boolean> {
                store.setPendingSession("order", QPayInvoice("invoice", "qr"), 10000, requestKey = key)
            }
            assertTrue(validated.await(5, TimeUnit.SECONDS))
            val logout = executor.submit {
                logoutStarted.countDown()
                store.clear()
                cleared.countDown()
            }
            assertTrue(logoutStarted.await(5, TimeUnit.SECONDS))
            assertFalse(cleared.await(100, TimeUnit.MILLISECONDS))
            release.countDown()
            response.get(5, TimeUnit.SECONDS)
            logout.get(5, TimeUnit.SECONDS)
            assertNull(store.pendingSession.value)
            assertNotEquals(key, store.pendingRequestKey("checkout"))
        } finally {
            release.countDown()
            executor.shutdownNow()
        }
    }

    @Test
    fun `same request survives recreation before and after invoice response`() {
        val preferences = InMemorySharedPreferences()
        val store = CheckoutSessionStore(preferences)
        val key = store.pendingRequestKey("user-one:pickup:cart")
        val beforeResponse = CheckoutSessionStore(preferences)
        assertEquals(key, beforeResponse.pendingRequestKey("user-one:pickup:cart"))
        beforeResponse.setPendingSession("order", QPayInvoice("invoice", "qr"), 10000, "pickup")
        val afterResponse = CheckoutSessionStore(preferences)
        assertEquals("order", afterResponse.pendingSession.value?.orderId)
        assertEquals(key, afterResponse.pendingRequestKey("user-one:pickup:cart"))
        assertNotEquals(key, afterResponse.pendingRequestKey("user-two:pickup:cart"))
    }

    @Test
    fun `terminal checkout clears only its matching retry key`() {
        val store = CheckoutSessionStore()
        val key = store.pendingRequestKey("checkout")
        store.setPendingSession("order", QPayInvoice("invoice", "qr"), 10000, requestKey = key)
        store.clearPendingSession("order")
        assertNotEquals(key, store.pendingRequestKey("checkout"))
    }

    @Test
    fun `late cancellation preserves a newer request and a newer session`() {
        val store = CheckoutSessionStore()
        val previous = store.pendingRequestKey("old")
        store.setPendingSession("old-order", QPayInvoice("old-invoice", "qr"), 10000, requestKey = previous)
        val current = store.pendingRequestKey("new")
        store.clearPendingSession("old-order")
        assertEquals(current, store.pendingRequestKey("new"))
        store.setPendingSession("new-order", QPayInvoice("new-invoice", "qr"), 20000, requestKey = current)
        store.clearPendingSession("old-order")
        assertEquals("new-order", store.pendingSession.value?.orderId)
        assertEquals(current, store.pendingRequestKey("new"))
    }

    @Test
    fun `late invoice response cannot replace newer checkout or restore a logged out session`() {
        val store = CheckoutSessionStore()
        val previous = store.pendingRequestKey("old")
        val current = store.pendingRequestKey("new")
        store.setPendingSession("new-order", QPayInvoice("new-invoice", "qr"), 20000, requestKey = current)
        assertFalse(store.setPendingSession("old-order", QPayInvoice("old-invoice", "qr"), 10000, requestKey = previous))
        assertEquals("new-order", store.pendingSession.value?.orderId)
        store.clear()
        assertFalse(store.setPendingSession("new-order", QPayInvoice("new-invoice", "qr"), 20000, requestKey = current))
    }

    @Test
    fun `confirmed terminal payment clears its retry key but preserves the invoice for recovery`() {
        val store = CheckoutSessionStore()
        val key = store.pendingRequestKey("checkout")
        store.setPendingSession("order", QPayInvoice("invoice", "qr"), 10000, requestKey = key)
        store.completePendingRequest("order")
        assertEquals("order", store.pendingSession.value?.orderId)
        assertNotEquals(key, store.pendingRequestKey("checkout"))
    }

    @Test
    fun `matching recovery clears the failed attempt without changing ordinary retries`() {
        val store = CheckoutSessionStore()
        val original = store.pendingRequestKey("checkout")
        assertEquals(original, store.pendingRequestKey("checkout"))
        store.clearPendingRequest(original)
        assertNotEquals(original, store.pendingRequestKey("checkout"))
    }

    @Test
    fun `late recovery response cannot clear a newer checkout attempt`() {
        val store = CheckoutSessionStore()
        val previous = store.pendingRequestKey("old-checkout")
        val current = store.pendingRequestKey("new-checkout")
        store.clearPendingRequest(previous)
        assertEquals(current, store.pendingRequestKey("new-checkout"))
    }
}
