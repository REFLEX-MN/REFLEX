package mn.reflex.core.data.local

import org.junit.Assert.assertEquals
import org.junit.Test

class SearchHistorySanitizerTest {

    @Test
    fun `add trims blank text and moves case-insensitive duplicates to front`() {
        val history = listOf("цамц", "Dress", "гутал")

        val updated = SearchHistorySanitizer.add(history, "  dress  ", maxItems = 10)

        assertEquals(listOf("dress", "цамц", "гутал"), updated)
    }

    @Test
    fun `normalize drops blank and duplicate searches within max item count`() {
        val history = listOf("  ", "Даашинз", "даашинз", "цамц", "гутал", "малгай")

        val normalized = SearchHistorySanitizer.normalize(history, maxItems = 3)

        assertEquals(listOf("Даашинз", "цамц", "гутал"), normalized)
    }

    @Test
    fun `remove deletes same search ignoring case`() {
        val history = listOf("Dress", "цамц", "dress", "гутал")

        val updated = SearchHistorySanitizer.remove(history, "dress", maxItems = 10)

        assertEquals(listOf("цамц", "гутал"), updated)
    }
}
