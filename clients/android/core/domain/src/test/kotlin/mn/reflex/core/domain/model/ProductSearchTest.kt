package mn.reflex.core.domain.model

import org.junit.Assert.assertEquals
import org.junit.Test

class ProductSearchTest {
    private val dress = Product(name = "Урт платье", description = "#Zara", colors = listOf("Хар"), price = 100L)
    private val jumpsuit = Product(name = "Jumpsuit", description = "", price = 200L)
    private val hoodie = Product(name = "Black Hoodie", description = "", price = 300L)
    private val products = listOf(dress, jumpsuit, hoodie)

    @Test
    fun understandsInformalSpellingsAndTypos() {
        for (query in listOf("kombinzon", "kombinezon", "kombizon", "kombinozn", "комбинзн")) {
            assertEquals(query, listOf(jumpsuit), products.searchCatalog(query))
        }
        for (query in listOf("palaj", "palaaj", "palj", "palajj", "palja", "palaq", "har palja", "даашинж")) {
            assertEquals(query, listOf(dress), products.searchCatalog(query))
        }
        assertEquals(listOf(hoodie), products.searchCatalog("malgaitai tsamt"))
        assertEquals(emptyList<Product>(), products.searchCatalog("pala1"))
    }

    @Test
    fun respectsGarmentTypesAndColorWords() {
        val catalog = listOf("Хар сандал", "Ботник", "Жинсэн юбка", "Цагаан цамц", "Богино платье", "Ягаан платье")
            .map { Product(name = it, description = "", price = 100L) }
        fun results(query: String) = catalog.searchCatalog(query).map { it.name }
        assertEquals(listOf("Хар сандал", "Ботник"), results("gutal"))
        assertEquals(listOf("Ботник"), results("boots"))
        assertEquals(listOf("Хар сандал"), results("хар өнгийн гутал"))
        assertEquals(listOf("Цагаан цамц"), results("cagaan camc"))
        assertEquals(listOf("Жинсэн юбка"), results("jins yubka"))
        assertEquals(emptyList<String>(), results("jeans"))
        assertEquals(results("palaj"), results("dre"))
        for (query in listOf("midi dress", "sport", "плащ")) assertEquals(query, emptyList<String>(), results(query))
    }

    @Test
    fun matchesBothDirectionsAndMixedQueries() {
        assertEquals(listOf(dress), products.searchCatalog("  ZARA black   dress "))
        assertEquals(listOf(dress), products.searchCatalog("урт daashinz"))
        assertEquals(listOf(jumpsuit), products.searchCatalog("комбинзон"))
        assertEquals(listOf(hoodie), products.searchCatalog("хар малгайтай цамц"))
        assertEquals(emptyList<Product>(), products.searchCatalog("хослол"))
        assertEquals(emptyList<Product>(), products.searchCatalog("red dress"))
        assertEquals(products, products.searchCatalog("  "))
        val jackets = listOf("Куртка", "Жинсэн жакет", "Жакет").map { dress.copy(name = it) }
        assertEquals(listOf("Жакет", "Жинсэн жакет", "Куртка"), jackets.searchCatalog("жакет").map { it.name })
        val belt = Product(name = "Тэлээ", description = "Платье дээр зүүнэ", price = 50L)
        assertEquals(listOf(dress, belt), listOf(belt, dress).searchCatalog("dress"))
    }
}
