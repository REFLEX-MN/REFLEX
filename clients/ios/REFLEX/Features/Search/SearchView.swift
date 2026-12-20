import SwiftUI
import REFLEXCore

// MARK: - Search Tab
/// Хайх tab root (locked design, mock "Хайх" screen): hairline search field,
/// recent searches while idle, an "Эрэлттэй" grid of featured products, and
/// live results in the same full-bleed mosaic grid as Дэлгүүр.
struct SearchView: View {
    private var catalog = ProductService.shared
    @State private var searchText = ""
    @State private var history = SearchHistoryService.shared
    @Namespace private var namespace

    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Name or description match, so brand tags inside descriptions
    /// (#H&M, #Zara...) are searchable too.
    private var results: [Product] {
        guard !trimmedQuery.isEmpty else { return [] }
        return catalog.products.filter { product in
            product.name.localizedCaseInsensitiveContains(trimmedQuery)
                || product.description.localizedCaseInsensitiveContains(trimmedQuery)
        }
    }

    /// Featured products; falls back to the head of the catalog so the
    /// section is never empty.
    private var popularProducts: [Product] {
        catalog.featuredProducts.isEmpty
            ? Array(catalog.products.prefix(10))
            : catalog.featuredProducts
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    // Mock .srch: 12px top margin under the status area.
                    SearchBar(text: $searchText, showsHistoryOnFocus: false)
                        .padding(.horizontal, Spacing.screenPadding)
                        .padding(.top, 15)

                    if trimmedQuery.isEmpty {
                        // Mock idle Хайх: "Сүүлд хайсан" chips ride between
                        // the field and Эрэлттэй — flat bordered, no ✕.
                        if history.hasHistory {
                            // Label gaps run ~2pt past the CSS pads: the mock
                            // renders 10px text in a 15px line box, and that
                            // slop is part of the measured render.
                            sectionLabel("Сүүлд хайсан")
                                .padding(.top, 17)
                                .padding(.bottom, 24) // mock: 8px .sec pad + 10px .hist pad

                            FlowLayout(spacing: 10) { // mock .hist gap: 8px
                                ForEach(history.recentSearches, id: \.self) { query in
                                    Button {
                                        searchText = query
                                        history.recordSearch(query)
                                    } label: {
                                        Text(query)
                                            // Mock .hist span: 12px #C9C9C9,
                                            // 6px 12px pads in a 1px #1F1F1F box.
                                            .font(.reflexBody(15))
                                            .foregroundColor(.textPrimary.opacity(0.79))
                                            .padding(.horizontal, 15)
                                            .padding(.vertical, 10)
                                            .background(
                                                Rectangle().stroke(Color.hairline, lineWidth: 1)
                                            )
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("\(query) хайх")
                                }
                            }
                            .padding(.horizontal, Spacing.screenPadding)
                        }

                        sectionLabel("Эрэлттэй")
                            .padding(.top, history.hasHistory ? 25 : 17) // mock: 6px margin + 12px pad
                            .padding(.bottom, 12)

                        ProductGrid(products: popularProducts, namespace: namespace)
                    } else if results.isEmpty {
                        emptyState
                    } else {
                        sectionLabel("Илэрц (\(results.count))")
                            .padding(.top, 17)
                            .padding(.bottom, 12)

                        ProductGrid(products: results, namespace: namespace)
                    }

                    Color.clear.frame(height: Spacing.md)
                }
            }
            // Keep scrolled cards inside the viewport, below the status bar.
            .clipped()
            .background(Color.backgroundPrimary.ignoresSafeArea())
            // Mock's Хайх screen has no title — the field leads.
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                AnalyticsService.trackScreen("Search")

                #if DEBUG
                // Screenshot hook: the mock's idle history chips.
                if DebugFlags.fakeSearchHistory, !history.hasHistory {
                    for query in ["41 размер", "suede", "af1", "gel-kayano"] {
                        history.recordSearch(query)
                    }
                }
                #endif
            }
            .task {
                await catalog.fetchProducts()
            }
        }
    }

    /// Mock .sec exactly: 10px→12pt regular caps, 0.1em tracking, #9A9A9A.
    /// (The shared SectionHeader is semibold; the mock label is not.)
    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.reflexBody(12))
            .tracking(1.2)
            .textCase(.uppercase)
            .foregroundColor(.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Spacing.screenPadding)
    }

    private var emptyState: some View {
        VStack(spacing: Spacing.sm) {
            Text("Илэрц олдсонгүй")
                .font(.reflexBody(15, weight: .semibold))
                .foregroundColor(.textPrimary)
            Text("Өөр үгээр хайж үзнэ үү")
                .font(.reflexBody(13))
                .foregroundColor(.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Spacing.xl * 2)
    }
}

#Preview {
    SearchView()
        .environment(AppState())
}
