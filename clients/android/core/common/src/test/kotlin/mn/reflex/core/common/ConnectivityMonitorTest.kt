package mn.reflex.core.common

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ConnectivityMonitorTest {

    @Test
    fun `online requires internet and validated capabilities`() {
        assertTrue(hasValidatedInternet(true, true))
        assertFalse(hasValidatedInternet(true, false))
        assertFalse(hasValidatedInternet(false, true))
        assertFalse(hasValidatedInternet(false, false))
    }
}
