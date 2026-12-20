import Foundation
import SwiftUI

// MARK: - Search History Service
/// Tracks and persists search history for personalization
@Observable
public final class SearchHistoryService {
    public static let shared = SearchHistoryService()

    private let maxItems = 10
    private let storageKey = "searchHistory"

    /// Recent search queries (most recent first)
    public private(set) var recentSearches: [String] = []

    private init() {
        loadFromStorage()
    }

    /// Record a search query
    public func recordSearch(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        // Remove if already exists (to move to front)
        recentSearches.removeAll { $0.lowercased() == trimmed.lowercased() }

        // Insert at beginning
        recentSearches.insert(trimmed, at: 0)

        // Trim to max items
        if recentSearches.count > maxItems {
            recentSearches = Array(recentSearches.prefix(maxItems))
        }

        saveToStorage()
    }

    /// Remove a specific search from history
    public func removeSearch(_ query: String) {
        recentSearches.removeAll { $0 == query }
        saveToStorage()
    }

    /// Clear all search history
    public func clearAll() {
        recentSearches.removeAll()
        saveToStorage()
    }

    /// Check if there's any search history
    public var hasHistory: Bool {
        !recentSearches.isEmpty
    }

    // MARK: - Persistence

    private func loadFromStorage() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let searches = try? JSONDecoder().decode([String].self, from: data) {
            recentSearches = searches
        }
    }

    private func saveToStorage() {
        if let data = try? JSONEncoder().encode(recentSearches) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}

// MARK: - Search History View
/// Displays recent searches with ability to tap or remove
public struct SearchHistoryView: View {
    public let onSelect: (String) -> Void
    @State private var searches: [String] = []

    public init(onSelect: @escaping (String) -> Void) {
        self.onSelect = onSelect
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            // Header
            HStack {
                Text("Сүүлд хайсан")
                    .font(.reflexBody(14, weight: .semibold))
                    .foregroundColor(.textPrimary)

                Spacer()

                if !searches.isEmpty {
                    Button {
                        withAnimation(.reflexQuick) {
                            SearchHistoryService.shared.clearAll()
                            searches = []
                        }
                    } label: {
                        Text("Цэвэрлэх")
                            .font(.reflexBody(13))
                            .foregroundColor(.destructive)
                    }
                    .accessibilityLabel("Хайлтын түүхийг цэвэрлэх")
                }
            }

            // Search items
            if searches.isEmpty {
                Text("Хайлтын түүх байхгүй байна")
                    .font(.reflexBody(14))
                    .foregroundColor(.textSecondary)
                    .padding(.vertical, Spacing.sm)
            } else {
                FlowLayout(spacing: Spacing.xs) {
                    ForEach(searches, id: \.self) { query in
                        SearchHistoryChip(
                            text: query,
                            onTap: {
                                onSelect(query)
                            },
                            onRemove: {
                                withAnimation(.reflexQuick) {
                                    SearchHistoryService.shared.removeSearch(query)
                                    searches = SearchHistoryService.shared.recentSearches
                                }
                            }
                        )
                    }
                }
            }
        }
        .onAppear {
            searches = SearchHistoryService.shared.recentSearches
        }
    }
}

// MARK: - Search History Chip
public struct SearchHistoryChip: View {
    public let text: String
    public let onTap: () -> Void
    public let onRemove: () -> Void

    public var body: some View {
        // Mock .hist chip: sharp hairline border, quiet ink, no icons.
        HStack(spacing: Spacing.xs) {
            Button(action: onTap) {
                Text(text)
                    .font(.reflexBody(15))
                    .foregroundColor(.textPrimary.opacity(0.85))
            }
            .buttonStyle(.plain)

            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.textSecondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Устгах")
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 7)
        .background(
            Rectangle()
                .stroke(Color.hairline, lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(text) хайлт")
        .accessibilityHint("Товшиж хайх, эсвэл устгах товчийг дарж устгах")
    }
}

// MARK: - Flow Layout (for wrapping chips)
public struct FlowLayout: Layout {
    public var spacing: CGFloat = 8

    public init(spacing: CGFloat = 8) {
        self.spacing = spacing
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = arrangeSubviews(proposal: proposal, subviews: subviews)
        return result.size
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrangeSubviews(proposal: proposal, subviews: subviews)

        for (index, subview) in subviews.enumerated() {
            subview.place(at: CGPoint(x: bounds.minX + result.positions[index].x,
                                      y: bounds.minY + result.positions[index].y),
                         proposal: .unspecified)
        }
    }

    private func arrangeSubviews(proposal: ProposedViewSize, subviews: Subviews) -> (size: CGSize, positions: [CGPoint]) {
        let maxWidth = proposal.width ?? .infinity
        var positions: [CGPoint] = []
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var lineHeight: CGFloat = 0
        var totalHeight: CGFloat = 0
        var totalWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)

            if currentX + size.width > maxWidth && currentX > 0 {
                // Move to next line
                currentX = 0
                currentY += lineHeight + spacing
                lineHeight = 0
            }

            positions.append(CGPoint(x: currentX, y: currentY))
            lineHeight = max(lineHeight, size.height)
            currentX += size.width + spacing
            totalWidth = max(totalWidth, currentX - spacing)
        }

        totalHeight = currentY + lineHeight

        return (CGSize(width: totalWidth, height: totalHeight), positions)
    }
}

// MARK: - Preview
#Preview {
    VStack {
        SearchHistoryView { query in
            print("Selected: \(query)")
        }
        .padding()
    }
    .onAppear {
        // Add sample data for preview
        SearchHistoryService.shared.recordSearch("даашинз")
        SearchHistoryService.shared.recordSearch("цамц")
        SearchHistoryService.shared.recordSearch("гутал")
    }
}
