import SwiftUI
import REFLEXCore

struct FavoritesView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var products: [Product] = []
    @State private var isLoading = true
    @State private var didFailToLoad = false
    @State private var appeared = false
    @Namespace private var animation

    private var favorites: [Product] {
        products.filter { appState.isFavorite(productId: $0.id) }
    }

    var body: some View {
        ZStack {
            Color.backgroundPrimary
                .ignoresSafeArea()

            if isLoading {
                ProgressView()
            } else if didFailToLoad {
                VStack(spacing: Spacing.md) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 32, weight: .light))
                        .foregroundColor(.textSecondary)
                    Text("Таалагдсан бүтээгдэхүүнүүдийг ачаалж чадсангүй")
                        .font(.reflexBody(15, weight: .semibold))
                        .foregroundColor(.textPrimary)
                        .multilineTextAlignment(.center)
                    Button("Дахин оролдох") {
                        Task { await loadProducts(force: true) }
                    }
                    .font(.reflexBody(14, weight: .semibold))
                    .foregroundColor(.accent)
                }
                .padding(.horizontal, Spacing.screenPadding)
            } else if favorites.isEmpty {
                EmptyFavoritesView()
            } else {
                ScrollView {
                    // Mock .hdr: "Хадгалсан" heavy left, count right.
                    ScreenHeader(title: "Хадгалсан", note: "\(favorites.count) бараа")
                    ProductGrid(products: favorites, namespace: animation)
                        .padding(.bottom, Spacing.md)
                }
            }
        }
        // Plain chevron back, no system glass circle — same treatment as
        // the other screens pushed from Профайл.
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            PlainNavButton {
                dismiss()
            }
        }
        .onAppear {
            // Analytics: track screen
            AnalyticsService.trackScreen("Favorites")
        }
        .task {
            await loadProducts(force: false)
        }
    }

    @MainActor
    private func loadProducts(force: Bool) async {
        isLoading = true
        didFailToLoad = false
        let service = ProductService.shared
        if force || service.products.isEmpty {
            await service.fetchProducts(force: force)
        }
        products = service.products
        didFailToLoad = products.isEmpty && service.productsError != nil
        isLoading = false
    }
}

// MARK: - Empty State
struct EmptyFavoritesView: View {
    @State private var appeared = false

    var body: some View {
        VStack(spacing: Spacing.lg) {
            VStack(spacing: Spacing.xs) {
                Text("Одоогоор хоосон байна")
                    .font(.reflexDisplay(24, weight: .bold))
                    .foregroundColor(.textPrimary)

                Text("Барааны дэлгэрэнгүйгээс Хадгалах дарж хадгалаарай")
                    .font(.reflexBody(14))
                    .foregroundColor(.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 20)

            NavigationLink {
                // Push the grid directly; the landing menu owns its own stack.
                ShopCatalogView()
            } label: {
                // Sharp CTA (mock .cta): no rounded chrome.
                Text("ДЭЛГҮҮР ҮЗЭХ")
                    .font(.buttonText)
                    .tracking(2)
                    .foregroundColor(.onAccent)
                    .padding(.horizontal, Spacing.xl)
                    .padding(.vertical, Spacing.md)
                    .background(Rectangle().fill(Color.accent))
            }
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 20)
            .accessibilityLabel("Дэлгүүр үзэх")
            .accessibilityHint("Дэлгүүр хуудас руу шилжих")
        }
        .padding(.horizontal, Spacing.screenPadding)
        .onAppear {
            withAnimation(.reflexSpring.delay(0.2)) {
                appeared = true
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Таалагдсан бүтээгдэхүүн байхгүй байна. Дэлгүүрээс бүтээгдэхүүн нэмнэ үү.")
    }
}

#Preview {
    FavoritesView()
        .environment(AppState())
}
