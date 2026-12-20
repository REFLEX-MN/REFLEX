import Foundation
import Observation

/// In-memory hints for menu rows ("3 шинэ", "өнөөдөр 1.2М₮"). Feature stores
/// fill these opportunistically as they load; the menu itself never fetches,
/// so a hint only appears once its data is already in memory.
@MainActor
@Observable
final class AdminMenuHints {
    static let shared = AdminMenuHints()

    /// Pending (unmoderated) review count from the last reviews fetch.
    var pendingReviewCount: Int?
    /// Formatted paid revenue from the last dashboard fetch.
    var paidRevenueLabel: String?
}
