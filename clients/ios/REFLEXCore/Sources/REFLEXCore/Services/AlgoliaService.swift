import Foundation

/// Algolia Search Service using REST API
@Observable
public final class AlgoliaService {
    public static let shared = AlgoliaService()

    private var appId: String { AlgoliaConfig.appId }
    private var apiKey: String { AlgoliaConfig.searchApiKey }
    private let indexName = AlgoliaConfig.productsIndex

    private var baseURL: String {
        "https://\(appId)-dsn.algolia.net/1/indexes/\(indexName)"
    }

    public var isSearching = false
    public var lastError: Error?

    private init() {}

    // MARK: - Search Products

    public func search(query: String, filters: SearchFilters? = nil) async throws -> [Product] {
        guard !QARuntime.suppressesExternalServices else { return [] }
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else {
            return []
        }

        isSearching = true
        defer { isSearching = false }

        guard let url = URL(string: "\(baseURL)/query") else {
            throw AlgoliaError.invalidResponse
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(appId, forHTTPHeaderField: "X-Algolia-Application-Id")
        request.setValue(apiKey, forHTTPHeaderField: "X-Algolia-API-Key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        var params: [String: Any] = [
            "query": query,
            "hitsPerPage": 50,
            "attributesToRetrieve": ["objectID", "name", "description", "price", "salePrice", "saleEndsAt", "images", "sizes", "stock", "categoryId", "featured", "isNew", "active"]
        ]

        // Apply filters - always filter active products
        var filterStrings: [String] = ["active:true"]

        if let filters = filters {
            if let categoryId = filters.categoryId {
                filterStrings.append("categoryId:\(categoryId)")
            }
            if filters.onSale {
                filterStrings.append("salePrice > 0")
            }
            if let minPrice = filters.minPrice {
                filterStrings.append("price >= \(minPrice)")
            }
            if let maxPrice = filters.maxPrice {
                filterStrings.append("price <= \(maxPrice)")
            }
        }

        params["filters"] = filterStrings.joined(separator: " AND ")

        request.httpBody = try JSONSerialization.data(withJSONObject: params)

        do {
            let (data, response) = try await URLSession.shared.data(for: request)

            guard let httpResponse = response as? HTTPURLResponse else {
                throw AlgoliaError.invalidResponse
            }

            if httpResponse.statusCode != 200 {
                let errorMessage = String(data: data, encoding: .utf8) ?? "Unknown error"

                // Send alert for search failure
                AlertService.shared.sendSearchError(
                    AlgoliaError.searchFailed(errorMessage),
                    query: query
                )

                throw AlgoliaError.searchFailed(errorMessage)
            }

            return try Self.products(from: data, onSaleOnly: filters?.onSale == true)

        } catch let error as AlgoliaError {
            lastError = error
            throw error
        } catch {
            let algoliaError = AlgoliaError.networkError(error)
            lastError = algoliaError

            // Send alert
            AlertService.shared.sendSearchError(error, query: query)

            throw algoliaError
        }
    }

    /// Maps a query response to products. Hits can be a few minutes stale
    /// after a sale ends, so the on-sale filter is checked again here with
    /// `Product.isOnSale(at:)`, which also honors `saleEndsAt`.
    static func products(from data: Data, onSaleOnly: Bool, now: Date = Date()) throws -> [Product] {
        let products = try JSONDecoder().decode(AlgoliaSearchResponse.self, from: data).hits.compactMap { $0.toProduct() }
        return onSaleOnly ? products.filter { $0.isOnSale(at: now) } : products
    }

    // MARK: - Browse All (for category pages)

    public func browse(filters: SearchFilters? = nil, page: Int = 0) async throws -> [Product] {
        guard !QARuntime.suppressesExternalServices else { return [] }
        guard let url = URL(string: "\(baseURL)/query") else {
            throw AlgoliaError.invalidResponse
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(appId, forHTTPHeaderField: "X-Algolia-Application-Id")
        request.setValue(apiKey, forHTTPHeaderField: "X-Algolia-API-Key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        var params: [String: Any] = [
            "query": "",
            "hitsPerPage": 50,
            "page": page
        ]

        // Apply filters
        var filterStrings: [String] = ["active:true"]

        if let filters = filters {
            if let categoryId = filters.categoryId {
                filterStrings.append("categoryId:\(categoryId)")
            }
            if filters.onSale {
                filterStrings.append("salePrice > 0")
            }
            if filters.featuredOnly {
                filterStrings.append("featured:true")
            }
            if filters.newArrivalsOnly {
                filterStrings.append("isNew:true")
            }
        }

        params["filters"] = filterStrings.joined(separator: " AND ")

        request.httpBody = try JSONSerialization.data(withJSONObject: params)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            throw AlgoliaError.invalidResponse
        }

        return try Self.products(from: data, onSaleOnly: filters?.onSale == true)
    }
}

// MARK: - Search Filters

public struct SearchFilters {
    public var categoryId: String?
    public var onSale: Bool = false
    public var featuredOnly: Bool = false
    public var newArrivalsOnly: Bool = false
    public var minPrice: Double?
    public var maxPrice: Double?
}

// MARK: - Algolia Response Models

private struct AlgoliaSearchResponse: Codable {
    public let hits: [AlgoliaHit]
    public let nbHits: Int
    public let page: Int
    public let nbPages: Int
    public let hitsPerPage: Int
    public let processingTimeMS: Int
    public let query: String
}

private struct AlgoliaHit: Codable {
    public let objectID: String
    public let name: String
    public let description: String?
    public let price: Double
    public let salePrice: Double?
    /// ISO time the sale ends; a past value means no sale (records lag a few minutes).
    public let saleEndsAt: String?
    public let images: [String]?
    public let sizes: [String]?
    public let stock: [String: Int]?
    public let categoryId: String?
    public let featured: Bool?
    public let isNew: Bool?
    public let active: Bool?
    public let externalUrl: String?

    public func toProduct() -> Product? {
        // Only return active products
        guard active != false else { return nil }

        return Product(
            id: UUID(uuidString: objectID) ?? objectID.deterministicUUID,
            sourceId: objectID,
            name: name,
            description: description ?? "",
            price: Decimal(price),
            salePrice: salePrice.map { Decimal($0) },
            images: (images ?? []).compactMap { ProductImage(url: $0) },
            sizes: (sizes ?? []).compactMap { ProductSize(rawValue: $0) },
            stock: stock ?? [:],
            isFeatured: featured ?? false,
            isNewArrival: isNew ?? false,
            categoryId: categoryId,
            externalUrl: externalUrl,
            saleEndsAt: saleEndsAt.flatMap(BackendDateParser.lenientDate(from:))
        )
    }
}

// MARK: - Algolia Errors

public enum AlgoliaError: LocalizedError {
    case invalidResponse
    case searchFailed(String)
    case networkError(Error)
    case indexNotFound

    public var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "Хайлтын хариу буруу байна"
        case .searchFailed(let message):
            return "Хайлт амжилтгүй: \(message)"
        case .networkError:
            return "Интернэт холболтоо шалгана уу"
        case .indexNotFound:
            return "Хайлтын индекс олдсонгүй"
        }
    }
}
