import Foundation

public struct Category: Identifiable, Codable, Hashable {
    public let id: String
    public let name: String
    public let icon: String?
    public let imageURL: String?
    public let sortOrder: Int

    public init(id: String, name: String, icon: String? = nil, imageURL: String? = nil, sortOrder: Int = 0) {
        self.id = id
        self.name = name
        self.icon = icon
        self.imageURL = imageURL
        self.sortOrder = sortOrder
    }
}

// MARK: - Sample Data
public extension Category {
    static let samples: [Category] = [
        Category(id: "all", name: "БҮГД", icon: "square.grid.2x2", sortOrder: 0),
        Category(id: "new-arrivals", name: "ШИНЭ ИРСЭН", icon: "sparkles", sortOrder: 1),
        Category(id: "sale", name: "ХЯМДРАЛ", icon: "tag", sortOrder: 2),
        Category(id: "dresses", name: "ДААШИНЗ", icon: "tshirt", sortOrder: 3),
        Category(id: "tops", name: "ДЭЭД ХЭСЭГ", icon: "tshirt", sortOrder: 4),
        Category(id: "bottoms", name: "ДООД ХЭСЭГ", icon: "figure.stand", sortOrder: 5),
        Category(id: "outerwear", name: "ГАДУУР ХУВЦАС", icon: "cloud.snow", sortOrder: 6),
        Category(id: "shoes", name: "ГУТАЛ", icon: "shoeprints.fill", sortOrder: 7),
        Category(id: "accessories", name: "АКСЕССУАР", icon: "bag", sortOrder: 8)
    ]

    /// Special category IDs
    static let allId = "all"
    static let newArrivalsId = "new-arrivals"
    static let saleId = "sale"
}
