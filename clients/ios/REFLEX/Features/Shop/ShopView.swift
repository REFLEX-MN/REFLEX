import SwiftUI
import REFLEXCore

typealias Category = REFLEXCore.Category

// MARK: - Shop Landing (type menu)
/// Дэлгүүр tab root: text-only category rows (name in Black 26pt, count in
/// gray, hairline dividers). Tapping a row pushes the existing category grid.
struct ShopView: View {
    @Environment(AppState.self) private var appState
    @Bindable private var catalog = ProductService.shared
    @State private var path: [String] = []
    @State private var deepLinkedProduct: Product?

    private var products: [Product] { catalog.products }

    /// Menu rows in the mock's order: real categories by sort order, then
    /// ШИНЭ ИРСЭН, then ХЯМДРАЛ last — even when the backend carries the
    /// virtual two as real categories with a low sort order. Counts come
    /// from the loaded catalog; nil hides the number until products arrive.
    private var menuEntries: [(id: String, name: String, count: Int?)] {
        let virtualIds: Set<String> = [Category.newArrivalsId, Category.saleId]
        var entries: [(id: String, name: String, count: Int?)] = catalog.categories
            .filter { !virtualIds.contains($0.id) }
            .sorted { lhs, rhs in
                if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
            .map { ($0.id, $0.name, count(for: $0.id)) }
        entries.append((Category.newArrivalsId, "ШИНЭ ИРСЭН", count(for: Category.newArrivalsId)))
        entries.append((Category.saleId, "ХЯМДРАЛ", count(for: Category.saleId)))
        return entries
    }

    /// Deepest live discount, shown as the mock's red badge on the ХЯМДРАЛ row.
    private var topDiscountPercentage: Int? {
        let discounts = products.compactMap { $0.hasDiscount ? $0.discountPercentage : nil }
        guard let top = discounts.max(), top > 0 else { return nil }
        return top
    }

    private func count(for categoryId: String) -> Int? {
        guard !products.isEmpty else { return nil }
        return products.filter { matchesShopCategory(product: $0, categoryId: categoryId) }.count
    }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                Color.backgroundPrimary
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    // Wordmark header, matching Нүүр.
                    HStack {
                        ReflexWordmark()
                        Spacer()
                        Button {
                            path = [Category.allId]
                        } label: {
                            // Mock .hdr .ic: quiet small gray glyph — the ⌕
                            // at 15px inks only ~8.5pt (same values as the
                            // Нүүр header so the two screens match).
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 9, weight: .regular))
                                .foregroundColor(.textSecondary)
                                .padding(.trailing, 2)
                                .frame(width: 44, height: 44, alignment: .trailing)
                        }
                        .accessibilityLabel("Хайх")
                    }
                    .padding(.horizontal, Spacing.screenPadding)
                    // Mock .hdr block is 66.5px tall (16px pad + 40.5px line
                    // + 10px pad) → 82pt to the first hairline. Our row is
                    // 44pt (button frame), so the pads carry the rest and
                    // keep the wordmark cap at the mock's 33pt from the top.
                    .padding(.top, 22)
                    .padding(.bottom, 16)

                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(spacing: 0) {
                            ForEach(menuEntries, id: \.id) { entry in
                                ShopMenuRow(
                                    title: entry.name,
                                    count: entry.count,
                                    saleBadge: entry.id == Category.saleId ? topDiscountPercentage : nil
                                ) {
                                    path.append(entry.id)
                                    AnalyticsService.trackSelectCategory(categoryId: entry.id, categoryName: entry.name)
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                }
                            }
                        }
                        .overlay(alignment: .top) {
                            Rectangle().fill(Color.hairline).frame(height: 1)
                        }
                        Spacer().frame(height: 100)
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: String.self) { categoryId in
                ShopCatalogView(initialCategoryId: categoryId == Category.allId ? nil : categoryId)
            }
            .navigationDestination(item: $deepLinkedProduct) { product in
                ProductDetailView(product: product)
            }
            .task {
                async let categoriesLoad: Void = catalog.fetchCategories()
                async let productsLoad: Void = catalog.fetchProducts()
                _ = await (categoriesLoad, productsLoad)
            }
            .onAppear {
                AnalyticsService.trackScreen("Shop")
                consumePendingCategoryNavigation()
                consumePendingProductNavigation()
            }
            .onChange(of: appState.navigateToProductId) { _, _ in
                consumePendingProductNavigation()
            }
            .onChange(of: appState.navigateToCategoryId) { _, _ in
                consumePendingCategoryNavigation()
            }
            .onChange(of: appState.shopNavigationRequestId) { _, _ in
                consumePendingCategoryNavigation()
            }
        }
    }

    private func consumePendingCategoryNavigation() {
        guard let categoryId = appState.navigateToCategoryId else { return }
        appState.navigateToCategoryId = nil
        path = [categoryId]
    }

    private func consumePendingProductNavigation() {
        guard let productId = appState.navigateToProductId else { return }
        appState.navigateToProductId = nil

        Task {
            let resolved = await resolveProduct(for: productId)
            await MainActor.run {
                deepLinkedProduct = resolved
            }
        }
    }

    private func resolveProduct(for productId: String) async -> Product? {
        if let cached = catalog.products.first(where: { $0.sourceId == productId }) {
            return cached
        }
        return await catalog.fetchProduct(id: productId)
    }
}

// MARK: - Shop Menu Row
private struct ShopMenuRow: View {
    let title: String
    let count: Int?
    var saleBadge: Int? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline) {
                Text(title.uppercased())
                    // Mock .menurow .w renders as Helvetica Bold 26px on a
                    // 320px phone: 32pt here, letter-spacing -0.01em.
                    .font(.reflexHeavy(32))
                    .tracking(-0.3)
                    .foregroundColor(.textPrimary)
                    .lineLimit(1)
                    // Long names and large text shrink instead of ending in "…".
                    .minimumScaleFactor(0.5)

                // Mock's inline red "-30%" chip beside ХЯМДРАЛ.
                if let saleBadge {
                    SaleBadge(percentage: saleBadge)
                }

                Spacer()

                if let count {
                    Text("\(count)")
                        .font(.reflexBody(13.5)) // mock .menurow .n: 11px
                        .foregroundColor(.tabInactive.opacity(0.8)) // mock .menurow .n: #555
                }
            }
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.vertical, 27) // mock row = 73px (17px pads + 39px line) → 90pt with our 37pt line
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color.hairline).frame(height: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(count.map { "\(title), \($0) бараа" } ?? title)
    }
}

/// Category matching shared by the landing counts and the grid filter.
private func matchesShopCategory(product: Product, categoryId: String) -> Bool {
    switch categoryId {
    case Category.allId:
        return true
    case Category.newArrivalsId:
        return product.isNewArrival
    case Category.saleId:
        return product.hasDiscount
    case "dresses":
        return product.name.localizedCaseInsensitiveContains("платье") ||
               product.name.localizedCaseInsensitiveContains("даашинз")
    case "tops":
        return product.name.localizedCaseInsensitiveContains("цамц") ||
               product.name.localizedCaseInsensitiveContains("блуз")
    case "bottoms":
        return product.name.localizedCaseInsensitiveContains("өмд") ||
               product.name.localizedCaseInsensitiveContains("юбка")
    case "outerwear":
        return product.name.localizedCaseInsensitiveContains("хүрэм") ||
               product.name.localizedCaseInsensitiveContains("куртк")
    case "shoes":
        return product.name.localizedCaseInsensitiveContains("гутал") ||
               product.name.localizedCaseInsensitiveContains("өсгий")
    case "accessories":
        return product.name.localizedCaseInsensitiveContains("аксессуар") ||
               product.name.localizedCaseInsensitiveContains("бүс")
    default:
        return product.categoryId == categoryId
    }
}

// MARK: - Category Grid
struct ShopCatalogView: View {
    @Environment(AppState.self) private var appState
    @Bindable private var catalog = ProductService.shared
    @State private var selectedCategoryId: String?
    @State private var searchText = ""
    @State private var showFilters = false
    @State private var showCategoryBrowser = false
    @State private var appeared = false
    @State private var selectedSizes: Set<ProductSize> = []
    @State private var sortOption: SortOption = .newest
    @State private var minPrice: Double = 0
    @State private var maxPrice: Double = 500000
    @State private var priceFilterActive: Bool = false
    @Namespace private var animation

    init(initialCategoryId: String? = nil) {
        _selectedCategoryId = State(initialValue: initialCategoryId)
    }

    private var products: [Product] { catalog.products }

    private var categories: [Category] {
        catalog.categories
    }

    /// Only block the grid on the very first load. Re-opening the shop tab
    /// re-creates this view, but the catalog lives in ProductService.
    private var isLoading: Bool {
        catalog.isLoading && catalog.products.isEmpty
    }

    private var didFailToLoadProducts: Bool {
        !isLoading && products.isEmpty && catalog.productsError != nil
    }

    private var filterKey: String {
        "\(products.count)|\(selectedCategoryId ?? "all")|\(searchText)|\(selectedSizes.hashValue)|\(sortOption)|\(priceFilterActive)|\(minPrice)|\(maxPrice)"
    }

    private var visibleCategories: [Category] {
        Self.shopCategories(from: categories, products: products, isLoading: isLoading)
    }

    private var selectedCategoryPillId: String {
        selectedCategoryId ?? Category.allId
    }

    private var availableFilterSizes: [ProductSize] {
        ProductSize.visibleFilterSizes(in: filteredProductsForSizeVisibility)
    }

    private var filteredProductsForSizeVisibility: [Product] {
        applyFilters(to: baseProductsForFilters, includeSizeFilter: false, includeSort: false)
    }

    private var filteredProducts: [Product] {
        applyFilters(to: baseProductsForFilters, includeSizeFilter: true, includeSort: true)
    }

    private var baseProductsForFilters: [Product] {
        switch selectedCategoryId {
        case Category.saleId:
            return uniqueProducts(products + catalog.saleProducts)
        case Category.newArrivalsId:
            return uniqueProducts(products + catalog.newArrivals)
        default:
            return products
        }
    }

    private static func virtualCategories(products: [Product], isLoading: Bool) -> [Category] {
        var result = [
            Category(id: Category.allId, name: "БҮГД", icon: "square.grid.2x2", sortOrder: -30)
        ]
        if isLoading || products.isEmpty || products.contains(where: \.isNewArrival) {
            result.append(Category(id: Category.newArrivalsId, name: "ШИНЭ ИРСЭН", icon: "sparkles", sortOrder: -20))
        }
        if isLoading || products.isEmpty || products.contains(where: \.hasDiscount) {
            result.append(Category(id: Category.saleId, name: "ХЯМДРАЛ", icon: "tag", sortOrder: -10))
        }
        return result
    }

    private static func shopCategories(from source: [Category], products: [Product], isLoading: Bool) -> [Category] {
        var seen: Set<String> = []
        return (virtualCategories(products: products, isLoading: isLoading) + source)
            .filter { seen.insert($0.id).inserted }
            .sorted { lhs, rhs in
                if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
    }

    private func uniqueProducts(_ source: [Product]) -> [Product] {
        var seen: Set<String> = []
        return source.filter { product in
            seen.insert(product.sourceId).inserted
        }
    }

    private func applyFilters(
        to baseProducts: [Product],
        includeSizeFilter: Bool,
        includeSort: Bool
    ) -> [Product] {
        var result = baseProducts

        if let categoryId = selectedCategoryId, categoryId != Category.allId {
            result = result.filter { product in
                matchesShopCategory(product: product, categoryId: categoryId)
            }
        }

        if !searchText.isEmpty {
            result = result.filter { product in
                product.name.localizedCaseInsensitiveContains(searchText)
            }
        }

        if includeSizeFilter, !selectedSizes.isEmpty {
            result = result.filter { product in
                product.sizes.contains { selectedSizes.contains($0) }
            }
        }

        if priceFilterActive {
            result = result.filter { product in
                let price = Double(truncating: product.price as NSNumber)
                return price >= minPrice && price <= maxPrice
            }
        }

        guard includeSort else { return result }

        switch sortOption {
        case .newest:
            return result
        case .priceAsc:
            return result.sorted { $0.price < $1.price }
        case .priceDesc:
            return result.sorted { $0.price > $1.price }
        case .discount:
            return result.sorted { ($0.discountPercentage ?? 0) > ($1.discountPercentage ?? 0) }
        }
    }

    private var filterToolbarItem: some ToolbarContent {
        ToolbarItem(placement: .navigationBarLeading) {
            Button {
                withAnimation(.reflexSpring) {
                    showFilters = true
                }
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 18))
                    .foregroundColor(.textPrimary)
            }
            .accessibilityLabel("Шүүлтүүр")
        }
    }

    private var titleToolbarItem: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Text("ДЭЛГҮҮР")
                .font(.reflexBody(14, weight: .semibold))
                .tracking(3)
                .foregroundColor(.textPrimary)
        }
    }

    private var savedToolbarItem: some ToolbarContent {
        ToolbarItem(placement: .navigationBarTrailing) {
            // Text entry point to saved items; hearts are gone in v2.1.
            NavigationLink(destination: FavoritesView()) {
                Text(appState.favoriteProductIds.isEmpty
                     ? "Хадгалсан"
                     : "Хадгалсан \(appState.favoriteProductIds.count)")
                    .font(.reflexBody(13, weight: .semibold))
                    .foregroundColor(.textPrimary)
            }
            .accessibilityLabel("Хадгалсан")
        }
    }

    @ToolbarContentBuilder
    private var shopToolbarContent: some ToolbarContent {
        // Toolbar items are chrome: on iOS 26 the system Liquid Glass
        // capsules stay visible (content below remains flat).
        filterToolbarItem
        titleToolbarItem
        savedToolbarItem
    }

    var body: some View {
        let displayedProducts = filteredProducts

        // Pushed from the shop landing menu; lives in the parent's stack.
        Group {
            ZStack {
                Color.backgroundPrimary
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    // Search Bar (sticky)
                    SearchBar(text: $searchText)
                        .padding(.horizontal, Spacing.screenPadding)
                        .padding(.top, Spacing.sm)
                        .opacity(appeared ? 1 : 0)
                        .offset(y: appeared ? 0 : -20)

                    // Active Filter Chips (sticky)
                    if sortOption != .newest || priceFilterActive || !selectedSizes.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: Spacing.xs) {
                                if sortOption != .newest {
                                    ActiveTextFilterChip(text: sortOption.rawValue) {
                                        withAnimation(.reflexQuick) {
                                            sortOption = .newest
                                        }
                                    }
                                }

                                if priceFilterActive {
                                    ActiveTextFilterChip(text: "₮\(Int(minPrice).formatted())-\(Int(maxPrice).formatted())") {
                                        withAnimation(.reflexQuick) {
                                            priceFilterActive = false
                                            minPrice = 0
                                            maxPrice = 500000
                                        }
                                    }
                                }

                                ForEach(ProductSize.sortedByDisplayOrder(selectedSizes), id: \.self) { size in
                                    ActiveTextFilterChip(text: size.rawValue) {
                                        withAnimation(.reflexQuick) {
                                            _ = selectedSizes.remove(size)
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, Spacing.screenPadding)
                        }
                        .padding(.top, Spacing.xs)
                    }

                    categoryRail

                    // Products Grid
                    ScrollView(.vertical, showsIndicators: false) {
                        if isLoading {
                            CustomerProductGrid { _ in
                                ForEach(0..<8, id: \.self) { _ in
                                    ProductCardSkeleton()
                                }
                            }
                            .padding(.top, Spacing.sm)
                        } else if didFailToLoadProducts {
                            VStack(spacing: Spacing.md) {
                                Image(systemName: "wifi.exclamationmark")
                                    .font(.system(size: 32, weight: .light))
                                    .foregroundColor(.textSecondary)
                                Text("Бүтээгдэхүүн ачаалж чадсангүй")
                                    .font(.reflexBody(15, weight: .semibold))
                                    .foregroundColor(.textPrimary)
                                Button("Дахин оролдох") {
                                    Task { await catalog.fetchProducts(force: true) }
                                }
                                .font(.reflexBody(14, weight: .semibold))
                                .foregroundColor(.accent)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, Spacing.xxxl)
                        } else if displayedProducts.isEmpty {
                            NoResultsView()
                                .padding(.top, Spacing.xxxl)
                                .onAppear {
                                    if !searchText.isEmpty {
                                        AnalyticsService.trackSearchNoResults(query: searchText)
                                    }
                                }
                        } else {
                            ProductGrid(
                                products: displayedProducts,
                                namespace: animation
                            )
                            .padding(.top, Spacing.sm)
                        }
                        Spacer().frame(height: Spacing.md)
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { shopToolbarContent }
            .task {
                async let categoriesLoad: Void = catalog.fetchCategories()
                async let productsLoad: Void = catalog.fetchProducts()
                _ = await (categoriesLoad, productsLoad)

                if !catalog.products.isEmpty {
                    AnalyticsService.trackViewProductList(
                        categoryId: selectedCategoryId,
                        products: catalog.products
                    )
                }
            }
            .onAppear {
                AnalyticsService.trackScreen("ShopCategory")

                withAnimation(.reflexSpring.delay(0.1)) {
                    appeared = true
                }
            }
            .onChange(of: filterKey) { _, _ in
                if !catalog.products.isEmpty {
                    AnalyticsService.trackViewProductList(
                        categoryId: selectedCategoryId,
                        products: catalog.products
                    )
                }
            }
            .sheet(isPresented: $showFilters) {
                FiltersSheet(
                    selectedSizes: $selectedSizes,
                    sortOption: $sortOption,
                    minPrice: $minPrice,
                    maxPrice: $maxPrice,
                    priceFilterActive: $priceFilterActive,
                    availableSizes: availableFilterSizes
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showCategoryBrowser) {
                CategoryBrowserSheet(
                    categories: visibleCategories,
                    selectedCategoryId: selectedCategoryId,
                    onSelect: { category in
                        withAnimation(.reflexSpring) {
                            searchText = ""
                            selectedCategoryId = category.id == Category.allId ? nil : category.id
                        }
                        AnalyticsService.trackSelectCategory(categoryId: category.id, categoryName: category.name)
                        showCategoryBrowser = false
                    }
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
        }
    }

    private var categoryRail: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Spacing.sm) {
                    Button {
                        showCategoryBrowser = true
                    } label: {
                        Text("Бүх ангилал")
                            .font(.reflexBody(12, weight: .semibold))
                            .tracking(1.0)
                            .textCase(.uppercase)
                            .foregroundColor(.textPrimary)
                            .padding(.vertical, Spacing.sm)
                            .padding(.trailing, Spacing.xs)
                            .overlay(alignment: .trailing) {
                                Rectangle().fill(Color.hairline).frame(width: 1, height: 14)
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Бүх ангилал харах")

                    ForEach(visibleCategories) { category in
                        CategoryPill(
                            category: category,
                            isSelected: selectedCategoryId == category.id || (selectedCategoryId == nil && category.id == Category.allId)
                        ) {
                            withAnimation(.reflexSpring) {
                                selectedCategoryId = category.id == Category.allId ? nil : category.id
                            }
                            scrollSelectedCategory(proxy)
                            AnalyticsService.trackSelectCategory(categoryId: category.id, categoryName: category.name)
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        }
                        .id(category.id)
                    }
                }
                .padding(.leading, Spacing.screenPadding)
                .padding(.trailing, 40)
            }
            .mask(
                HStack(spacing: 0) {
                    Color.black
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0),
                            .init(color: .clear, location: 1)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: 40)
                }
            )
            .padding(.top, Spacing.sm)
            .padding(.bottom, Spacing.xs)
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : -10)
            .animation(.reflexSpring.delay(0.15), value: appeared)
            .onAppear {
                scrollSelectedCategory(proxy, animated: false)
            }
            .onChange(of: selectedCategoryPillId) { _, _ in
                scrollSelectedCategory(proxy)
            }
            .onChange(of: visibleCategories.map(\.id)) { _, _ in
                scrollSelectedCategory(proxy)
            }
        }
    }

    private func scrollSelectedCategory(_ proxy: ScrollViewProxy, animated: Bool = true) {
        let targetId = selectedCategoryPillId
        guard visibleCategories.contains(where: { $0.id == targetId }) else { return }

        DispatchQueue.main.async {
            if animated {
                withAnimation(.reflexSpring) {
                    proxy.scrollTo(targetId, anchor: .center)
                }
            } else {
                proxy.scrollTo(targetId, anchor: .center)
            }
        }
    }
}

// MARK: - Search Bar with History
struct SearchBar: View {
    @Binding var text: String
    @FocusState private var isFocused: Bool
    var onSearch: ((String) -> Void)? = nil
    /// Хайх tab shows history as mock .hist chips itself; grids keep the
    /// focused dropdown.
    var showsHistoryOnFocus = true

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Spacing.sm) {
                // Mock .srch: bare bordered field — no magnifier glyph,
                // #2A2A2A 1px border, #666 placeholder, 13px→16pt text.
                HStack(spacing: Spacing.sm) {
                    TextField("", text: $text, prompt: Text("Бараа, брэнд хайх…").foregroundColor(.tabInactive))
                        .font(.reflexBody(16))
                        .focused($isFocused)
                        .onSubmit {
                            if !text.isEmpty {
                                SearchHistoryService.shared.recordSearch(text)
                                AnalyticsService.trackSearch(query: text, resultsCount: 0)
                                onSearch?(text)
                            }
                        }

                    if !text.isEmpty {
                        Button {
                            text = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 16))
                                .foregroundColor(.textSecondary)
                        }
                        .accessibilityLabel("Хайлтын түүхийг арилгах")
                    }
                }
                // Mock .srch box is 40px tall (10px pads + 19.5px line):
                // 14pt pads around our 19pt line land the same 49pt height.
                .padding(.horizontal, 15)
                .padding(.vertical, 14)
                .background(
                    Rectangle().stroke(Color.textPrimary.opacity(0.16), lineWidth: 1)
                )

                if isFocused {
                    Button("Болих") {
                        text = ""
                        isFocused = false
                    }
                    .font(.reflexBody(14))
                    .foregroundColor(.textPrimary)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }

            if showsHistoryOnFocus && isFocused && text.isEmpty && SearchHistoryService.shared.hasHistory {
                SearchHistoryView { selectedQuery in
                    text = selectedQuery
                    SearchHistoryService.shared.recordSearch(selectedQuery)
                    onSearch?(selectedQuery)
                    isFocused = false
                }
                .padding(.top, Spacing.md)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.reflexQuick, value: isFocused)
        .animation(.reflexQuick, value: text.isEmpty)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Хайлтын талбар")
    }
}

// MARK: - Category Browser
struct CategoryBrowserSheet: View {
    let categories: [Category]
    let selectedCategoryId: String?
    let onSelect: (Category) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var categorySearch = ""

    private var visibleCategories: [Category] {
        let query = categorySearch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return categories }
        return categories.filter { category in
            category.name.localizedCaseInsensitiveContains(query) ||
            category.id.localizedCaseInsensitiveContains(query)
        }
    }

    private let columns = [
        GridItem(.adaptive(minimum: 145), spacing: Spacing.sm)
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: Spacing.md) {
                CategorySearchField(text: $categorySearch)
                    .padding(.horizontal, Spacing.screenPadding)

                ScrollView {
                    LazyVGrid(columns: columns, spacing: Spacing.sm) {
                        ForEach(visibleCategories) { category in
                            CategoryTile(
                                category: category,
                                isSelected: selectedCategoryId == category.id || (selectedCategoryId == nil && category.id == Category.allId)
                            ) {
                                onSelect(category)
                                dismiss()
                            }
                        }
                    }
                    .padding(.horizontal, Spacing.screenPadding)
                    .padding(.bottom, Spacing.xl)
                }
            }
            .padding(.top, Spacing.md)
            .navigationTitle("Ангилал")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

struct CategorySearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: Spacing.sm) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16))
                .foregroundColor(.textSecondary)

            TextField("Ангилал хайх...", text: $text)
                .font(.reflexBody(15))

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundColor(.textSecondary)
                }
                .accessibilityLabel("Ангиллын хайлт арилгах")
            }
        }
        .padding(.horizontal, Spacing.md)
        .padding(.vertical, Spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.large)
                .fill(Color.backgroundSecondary)
        )
    }
}

struct CategoryTile: View {
    let category: Category
    let isSelected: Bool
    let action: () -> Void

    private var iconName: String {
        category.icon ?? "tag.fill"
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.sm) {
                Image(systemName: iconName)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(isSelected ? .onAccent : .textPrimary)
                    .frame(width: 34, height: 34)
                    .background(
                        Circle()
                            .fill(isSelected ? Color.onAccent.opacity(0.08) : Color.textPrimary.opacity(0.08))
                    )

                Text(category.name)
                    .font(.reflexBody(14, weight: .semibold))
                    .foregroundColor(isSelected ? .onAccent : .textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Spacer(minLength: 0)
            }
            .padding(Spacing.sm)
            .frame(minHeight: 64)
            .background(
                RoundedRectangle(cornerRadius: CornerRadius.medium)
                    .fill(isSelected ? Color.accent : Color.backgroundSecondary)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(category.name)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

// MARK: - Category Pill
struct CategoryPill: View {
    let category: Category
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        // Text-only filter chip (locked design bans pill chrome): caps label,
        // primary ink when active with a matching underline, gray otherwise.
        Button(action: action) {
            Text(category.name)
                .font(.reflexBody(12, weight: .semibold))
                .tracking(1.0)
                .textCase(.uppercase)
                .foregroundColor(isSelected ? .textPrimary : .textSecondary)
                .padding(.vertical, Spacing.sm)
                .overlay(alignment: .bottom) {
                    if isSelected {
                        Rectangle().fill(Color.textPrimary).frame(height: 1.5)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(category.name)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityHint("Категори сонгох")
    }
}

// MARK: - Product Grid
/// Customer grids and rails size tiles from their own available width.
enum CustomerCatalogLayout {
    static func columnCount(in width: CGFloat) -> Int {
        // A 150-point tile and its one-point seam.
        max(1, min(6, Int((max(0, width) + 1) / 151)))
    }

    static func railTileWidth(in width: CGFloat) -> CGFloat {
        let count = max(1, min(6, Int(max(0, width) / 110)))
        return max(1, (width - CGFloat(count - 1)) / CGFloat(count))
    }
}

/// Lazy grid whose column count follows its own width. `content` receives
/// the current column count so tiles can draw their own separators.
struct CustomerProductGrid<Content: View>: View {
    let allowedColumnCounts: [Int]
    let spacing: CGFloat
    private let content: (Int) -> Content
    @State private var containerWidth: CGFloat = 320

    init(
        allowedColumnCounts: [Int] = Array(1...6),
        spacing: CGFloat = 1,
        @ViewBuilder content: @escaping (_ columnCount: Int) -> Content
    ) {
        self.allowedColumnCounts = allowedColumnCounts
        self.spacing = spacing
        self.content = content
    }

    private var columnCount: Int {
        let fittingCount = CustomerCatalogLayout.columnCount(in: containerWidth)
        return allowedColumnCounts.filter { $0 > 0 && $0 <= fittingCount }.max() ?? 1
    }

    var body: some View {
        let count = columnCount
        LazyVGrid(
            columns: Array(
                repeating: GridItem(.flexible(), spacing: spacing, alignment: .top),
                count: count
            ),
            spacing: spacing
        ) {
            content(count)
        }
        .background {
            GeometryReader { geometry in
                Color.clear
                    .onAppear { containerWidth = geometry.size.width }
                    .onChange(of: geometry.size.width) { _, width in
                        containerWidth = width
                    }
            }
        }
    }
}

/// Full-bleed tiles on the screen background, with thin separators.
/// Empty cells and space below shorter cards stay the screen color.
struct ProductGrid: View {
    let products: [Product]
    let namespace: Namespace.ID

    var body: some View {
        CustomerProductGrid(spacing: 0) { columnCount in
            ForEach(Array(products.enumerated()), id: \.element.id) { index, product in
                ProductCard(product: product, namespace: namespace)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .background(Color.backgroundPrimary)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(Color.hairline).frame(height: 1)
                            .allowsHitTesting(false)
                    }
                    .overlay(alignment: .trailing) {
                        if index % columnCount != columnCount - 1 {
                            Rectangle().fill(Color.hairline).frame(width: 1)
                                .allowsHitTesting(false)
                        }
                    }
            }
        }
        .background(Color.backgroundPrimary)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.hairline).frame(height: 1)
                .allowsHitTesting(false)
        }
    }
}

// MARK: - Active Text Filter Chip
struct ActiveTextFilterChip: View {
    let text: String
    let onClear: () -> Void

    var body: some View {
        Button(action: onClear) {
            HStack(spacing: Spacing.xs) {
                Text(text)
                    .font(.reflexBody(13, weight: .medium))
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
            }
            .foregroundColor(.onAccent)
            .padding(.horizontal, Spacing.md)
            .padding(.vertical, Spacing.xs)
            .background(
                Capsule()
                    .fill(Color.accent)
            )
        }
        .accessibilityLabel("\(text) шүүлтүүр")
        .accessibilityHint("Товшиж шүүлтүүрийг хасах")
    }
}

// MARK: - No Results View
struct NoResultsView: View {
    var body: some View {
        VStack(spacing: Spacing.md) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 48, weight: .light))
                .foregroundColor(.reflexGray)

            Text("Үр дүн олдсонгүй")
                .font(.reflexBody(16, weight: .medium))
                .foregroundColor(.textPrimary)

            Text("Өөр түлхүүр үгээр хайж үзнэ үү")
                .font(.reflexBody(14))
                .foregroundColor(.textSecondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Үр дүн олдсонгүй. Өөр түлхүүр үгээр хайж үзнэ үү.")
    }
}

#Preview {
    ShopView()
        .environment(AppState())
}
