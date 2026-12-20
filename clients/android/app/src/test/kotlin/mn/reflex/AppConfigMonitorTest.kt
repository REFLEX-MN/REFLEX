package mn.reflex

import org.junit.Assert.assertEquals
import org.junit.Test

class AppConfigMonitorTest {

    @Test
    fun `compares semantic app versions like iOS`() {
        assertEquals(0, AppConfigMonitor.compareVersions("1.0.0", "1.0"))
        assertEquals(1, AppConfigMonitor.compareVersions("1.2.0", "1.1.9"))
        assertEquals(-1, AppConfigMonitor.compareVersions("1.2.0", "1.2.1"))
        assertEquals(1, AppConfigMonitor.compareVersions("2.0", "1.9.9"))
    }
}
