import XCTest
@testable import REFLEXCore

final class ProductSearchTests: XCTestCase {
    func testGarmentTypesAndColorWords() {
        let catalog = ["Хар сандал", "Ботник", "Жинсэн юбка", "Цагаан цамц", "Богино платье", "Ягаан платье"].map {
            Product(name: $0, description: "", price: 100, images: [], sizes: [], isFeatured: false, isNewArrival: false)
        }
        func results(_ query: String) -> [String] { catalog.searchCatalog(query).map(\.name) }
        XCTAssertEqual(results("gutal"), ["Хар сандал", "Ботник"])
        XCTAssertEqual(results("boots"), ["Ботник"])
        XCTAssertEqual(results("хар өнгийн гутал"), ["Хар сандал"])
        XCTAssertEqual(results("cagaan camc"), ["Цагаан цамц"])
        XCTAssertEqual(results("jins yubka"), ["Жинсэн юбка"])
        XCTAssertEqual(results("jeans"), [])
        XCTAssertEqual(results("dre"), results("palaj"))
        for query in ["midi dress", "sport", "плащ"] { XCTAssertEqual(results(query), [], query) }
    }

    func testBilingualQueries() {
        func product(_ name: String, _ description: String = "", _ colors: [String] = []) -> Product {
            Product(name: name, description: description, price: 100, images: [], colors: colors,
                    sizes: [], isFeatured: false, isNewArrival: false)
        }
        let dress = product("Урт платье", "#Zara", ["Хар"])
        let jumpsuit = product("Jumpsuit")
        let hoodie = product("Black Hoodie")
        let products = [dress, jumpsuit, hoodie]
        XCTAssertEqual(products.searchCatalog("  ZARA black   dress "), [dress])
        XCTAssertEqual(products.searchCatalog("урт daashinz"), [dress])
        XCTAssertEqual(products.searchCatalog("комбинзон"), [jumpsuit])
        XCTAssertEqual(products.searchCatalog("хар малгайтай цамц"), [hoodie])
        XCTAssertTrue(products.searchCatalog("хослол").isEmpty)
        XCTAssertTrue(products.searchCatalog("red dress").isEmpty)
        XCTAssertEqual(products.searchCatalog("  "), products)
        for query in ["kombinzon", "kombinezon", "kombizon", "kombinozn", "комбинзн"] {
            XCTAssertEqual(products.searchCatalog(query), [jumpsuit], query)
        }
        for query in ["palaj", "palaaj", "palj", "palajj", "palja", "palaq", "har palja", "даашинж"] {
            XCTAssertEqual(products.searchCatalog(query), [dress], query)
        }
        XCTAssertEqual(products.searchCatalog("malgaitai tsamt"), [hoodie])
        XCTAssertTrue(products.searchCatalog("pala1").isEmpty)
        let jackets = [product("Куртка"), product("Жинсэн жакет"), product("Жакет")]
        XCTAssertEqual(jackets.searchCatalog("жакет").map(\.name), ["Жакет", "Жинсэн жакет", "Куртка"])
        let belt = product("Тэлээ", "Платье дээр зүүнэ")
        XCTAssertEqual([belt, dress].searchCatalog("dress"), [dress, belt])
    }
}
