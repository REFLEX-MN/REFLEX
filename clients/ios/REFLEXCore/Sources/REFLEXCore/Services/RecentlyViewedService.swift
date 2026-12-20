import Foundation
import SwiftUI

// MARK: - Recently Viewed Service
/// Tracks and persists recently viewed products for personalization
@Observable
public final class RecentlyViewedService {
    public static let shared = RecentlyViewedService()

    private let maxItems = 15
    private let storageKey = "recentlyViewedProductIds"

    /// IDs of recently viewed products (most recent first)
    private(set) var recentProductIds: [UUID] = []

    private init() {
        loadFromStorage()
    }

    /// Record that a product was viewed
    public func recordView(productId: UUID) {
        // Remove if already exists (to move to front)
        recentProductIds.removeAll { $0 == productId }

        // Insert at beginning
        recentProductIds.insert(productId, at: 0)

        // Trim to max items
        if recentProductIds.count > maxItems {
            recentProductIds = Array(recentProductIds.prefix(maxItems))
        }

        saveToStorage()
    }

    /// Get recently viewed products from the product list
    public func getRecentProducts(from allProducts: [Product]) -> [Product] {
        // Use dictionary for O(1) lookup instead of O(N) array.first
        let productDict = Dictionary(allProducts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return recentProductIds.compactMap { productDict[$0] }
    }

    /// Clear all recently viewed items
    public func clearAll() {
        recentProductIds.removeAll()
        saveToStorage()
    }

    /// Check if there are any recently viewed products
    public var hasRecentItems: Bool {
        !recentProductIds.isEmpty
    }

    // MARK: - Persistence

    private func loadFromStorage() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let ids = try? JSONDecoder().decode([UUID].self, from: data) {
            recentProductIds = ids
        }
    }

    private func saveToStorage() {
        if let data = try? JSONEncoder().encode(recentProductIds) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}
