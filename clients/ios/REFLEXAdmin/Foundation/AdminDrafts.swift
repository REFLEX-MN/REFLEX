import Foundation
import REFLEXCore

struct ProductDraft: Equatable {
    var name = ""
    var description = ""
    var priceText = ""
    var salePriceText = ""
    var selectedCategoryId: String?
    var isFeatured = false
    var isNewArrival = false
    var isActive = true
    var externalURL = ""
    var selectedSizes: Set<ProductSize> = []
    var stockBySize: [ProductSize: String] = [:]
    private(set) var expectedStock: [String: Int]?
    private var originalSelectedSizes: Set<ProductSize> = []
    var imageDataList: [Data] = []
    var videoDataList: [ProductVideoInput] = []
    var existingImageURLs: [String] = []
    var existingImageColors: [String: String] = [:]
    var newImageColors: [Int: String] = [:]
    var productVideoURLsText = ""
    var explanationVideoURL = ""
    var selectedColors: [String] = []
    var sortOrder: Int?
    // Preorder ("Урьдчилсан захиалга"): goods arrive after payment.
    var isPreorder = false
    var preorderMinDaysText = "14"
    var preorderMaxDaysText = "21"
    // Edit only: media URLs as they were when the form opened. Save only
    // deletes media from this list that the admin removed. Nil when creating.
    var openedMediaURLs: [String]?

    init(product: AdminProduct? = nil) {
        guard let product else { return }
        load(product: product)
    }

    var hasImages: Bool {
        !imageDataList.isEmpty || !existingImageURLs.isEmpty
    }

    var isValid: Bool {
        !name.trimmed.isEmpty &&
        priceValue != nil &&
        !selectedSizes.isEmpty &&
        hasImages &&
        (!isPreorder || preorderWindow != nil)
    }

    /// Parsed ETA window when the preorder toggle is on; nil when the day
    /// fields are empty, zero, or inverted (backend rejects those).
    var preorderWindow: ProductPreorder? {
        guard let minDays = Int(preorderMinDaysText), let maxDays = Int(preorderMaxDaysText),
              minDays > 0, maxDays >= minDays else { return nil }
        return ProductPreorder(etaMinDays: minDays, etaMaxDays: maxDays)
    }

    var priceValue: Double? {
        Double(priceText)
    }

    var salePriceValue: Double? {
        guard !salePriceText.trimmed.isEmpty else { return nil }
        return Double(salePriceText)
    }

    var stock: [String: Int] {
        var value = expectedStock ?? [:]
        for size in originalSelectedSizes.subtracting(selectedSizes) {
            value[size.rawValue] = nil
        }
        for size in selectedSizes {
            let count = Int(stockBySize[size] ?? "0") ?? 0
            if !originalSelectedSizes.contains(size) || count != (expectedStock?[size.rawValue] ?? 0) {
                value[size.rawValue] = count
            }
        }
        return value
    }

    mutating func load(product: AdminProduct) {
        name = product.name
        description = product.description
        priceText = Self.formatNumber(product.price)
        salePriceText = product.salePrice.map(Self.formatNumber) ?? ""
        selectedCategoryId = product.categoryId
        isFeatured = product.isFeatured
        isNewArrival = product.isNewArrival
        isActive = product.isActive
        externalURL = product.externalUrl ?? ""
        imageDataList = []
        videoDataList = []
        existingImageURLs = product.images
        existingImageColors = product.imageColors.filter { product.images.contains($0.key) }
        newImageColors = [:]
        productVideoURLsText = product.productVideoURLs.joined(separator: ", ")
        explanationVideoURL = product.videoURL ?? ""
        selectedColors = Self.uniqueList(product.colors)
        sortOrder = product.sortOrder
        isPreorder = product.preorder != nil
        preorderMinDaysText = String(product.preorder?.etaMinDays ?? 14)
        preorderMaxDaysText = String(product.preorder?.etaMaxDays ?? 21)
        selectedSizes = Set(product.sizes.compactMap(ProductSize.init(rawValue:)))
        originalSelectedSizes = selectedSizes
        expectedStock = product.stock
        stockBySize = [:]
        for size in selectedSizes {
            stockBySize[size] = String(product.stock[size.rawValue] ?? 0)
        }
        openedMediaURLs = product.images + product.productVideoURLs
    }

    func makeInput() -> ProductInput {
        var input = ProductInput()
        input.expectedStock = expectedStock
        input.name = name.trimmed
        input.description = description.trimmed
        input.price = priceValue ?? 0
        input.salePrice = salePriceValue
        input.images = imageDataList
        input.videos = videoDataList
        input.existingImageURLs = existingImageURLs
        input.existingImageColors = existingImageColors.filter { entry in
            existingImageURLs.contains(entry.key) && Self.contains(selectedColors, entry.value)
        }
        input.newImageColors = newImageColors.filter { entry in
            imageDataList.indices.contains(entry.key) && Self.contains(selectedColors, entry.value)
        }
        input.existingProductVideoURLs = Self.splitList(productVideoURLsText)
        input.videoURL = explanationVideoURL.trimmed.isEmpty ? nil : explanationVideoURL.trimmed
        input.colors = Self.uniqueList(selectedColors)
        input.sizes = ProductSize.sortedByDisplayOrder(selectedSizes)
        input.stock = stock
        input.openedMediaURLs = openedMediaURLs
        input.categoryId = selectedCategoryId
        input.isFeatured = isFeatured
        input.isNewArrival = isNewArrival
        input.isActive = isActive
        input.externalUrl = externalURL.trimmed.isEmpty ? nil : externalURL.trimmed
        input.sortOrder = sortOrder
        // Toggle off saves nil, which the backend stores as explicit null
        // (cleared); the toggle on requires a valid window via isValid.
        input.preorder = isPreorder ? preorderWindow : nil
        return input
    }

    nonisolated private static func formatNumber(_ value: Double) -> String {
        if value.rounded() == value {
            return String(Int(value))
        }
        return String(value)
    }

    nonisolated private static func splitList(_ value: String) -> [String] {
        value
            .split(whereSeparator: { $0 == "," || $0 == "\n" })
            .map { String($0).trimmed }
            .filter { !$0.isEmpty }
    }

    nonisolated private static func uniqueList(_ values: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for value in values {
            let trimmed = value.trimmed
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            result.append(trimmed)
        }
        return result
    }

    nonisolated private static func contains(_ values: [String], _ color: String) -> Bool {
        let key = color.trimmed.lowercased()
        return values.contains { $0.trimmed.lowercased() == key }
    }
}

struct CategoryDraft: Equatable {
    var name = ""
    var categoryId = ""
    var icon = ""
    var imageURL: String?
    var sortOrder = 100

    init(category: REFLEXCore.Category? = nil) {
        guard let category else { return }
        load(category: category)
    }

    var isEditing: Bool {
        !categoryId.trimmed.isEmpty
    }

    var isValid: Bool {
        !name.trimmed.isEmpty && !normalizedCategoryID.isEmpty
    }

    var normalizedCategoryID: String {
        categoryId.trimmed.lowercased().replacingOccurrences(of: " ", with: "-")
    }

    mutating func load(category: REFLEXCore.Category) {
        name = category.name
        categoryId = category.id
        icon = category.icon ?? ""
        imageURL = category.imageURL
        sortOrder = category.sortOrder
    }
}

struct CampaignDraft: Equatable {
    var title = ""
    var subtitle = ""
    var ctaText = "ҮЗЭХ"
    var linkType: CampaignLinkType = .none
    var linkId = ""
    var externalURL = ""
    var isActive = true
    var selectedImageData: Data?
    var existingImageURL: String?
    var sortOrder = 100

    init(campaign: AdminCampaign? = nil) {
        guard let campaign else { return }
        load(campaign: campaign)
    }

    var isValid: Bool {
        !title.trimmed.isEmpty &&
        hasImage &&
        hasValidDestination
    }

    mutating func load(campaign: AdminCampaign) {
        title = campaign.title
        subtitle = campaign.subtitle ?? ""
        ctaText = campaign.ctaText
        linkType = campaign.linkType
        linkId = campaign.linkId ?? ""
        externalURL = campaign.externalURL ?? (campaign.linkType == .external ? (campaign.linkId ?? "") : "")
        isActive = campaign.isActive
        selectedImageData = nil
        existingImageURL = campaign.imageURL
        sortOrder = campaign.sortOrder
    }

    func makeInput() -> CampaignInput {
        var input = CampaignInput()
        input.title = title.trimmed
        input.subtitle = subtitle.trimmed.isEmpty ? nil : subtitle.trimmed
        input.imageData = selectedImageData
        input.existingImageURL = existingImageURL
        input.ctaText = ctaText.trimmed.isEmpty ? "ҮЗЭХ" : ctaText.trimmed
        input.linkType = linkType
        if linkType == .external {
            let normalizedURL = externalURL.trimmed
            input.externalURL = normalizedURL.isEmpty ? nil : normalizedURL
            input.linkId = normalizedURL.isEmpty ? nil : normalizedURL
        } else {
            input.externalURL = nil
            input.linkId = linkId.trimmed.isEmpty ? nil : linkId.trimmed
        }
        input.isActive = isActive
        input.sortOrder = sortOrder
        return input
    }

    private var hasImage: Bool {
        selectedImageData != nil || !(existingImageURL ?? "").trimmed.isEmpty
    }

    private var hasValidDestination: Bool {
        switch linkType {
        case .none:
            return true
        case .category, .collection, .product:
            return !linkId.trimmed.isEmpty
        case .external:
            return !externalURL.trimmed.isEmpty
        }
    }
}

struct HomeContentDraft: Equatable {
    var featuredHeader = "Трэнд"
    var featuredLinkMode: FeaturedLinkMode = .sameAsHero
    var featuredHeroCampaignId = ""
    var featuredCustomCategoryId = REFLEXCore.Category.allId
    var featuredProductIds: [String] = []
    var showFeaturedSection = true
    var showNewArrivalsSection = true
    var showSaleSection = true
    var showRecentlyViewedSection = true
    var homeSections: [HomeSectionSettings] = []

    init(settings: HomeSettings = .default) {
        load(settings: settings)
    }

    mutating func load(settings: HomeSettings) {
        featuredHeader = settings.featuredHeader
        featuredLinkMode = settings.featuredLinkMode
        featuredHeroCampaignId = settings.featuredHeroCampaignId ?? ""
        featuredCustomCategoryId = settings.featuredCustomCategoryId
        featuredProductIds = settings.featuredProductIds
        showFeaturedSection = settings.showFeaturedSection
        showNewArrivalsSection = settings.showNewArrivalsSection
        showSaleSection = settings.showSaleSection
        showRecentlyViewedSection = settings.showRecentlyViewedSection
        homeSections = settings.homeSections.sorted { $0.sortOrder < $1.sortOrder }
    }

    mutating func toggleFeaturedProduct(_ productId: String) {
        if featuredProductIds.contains(productId) {
            featuredProductIds.removeAll { $0 == productId }
        } else if featuredProductIds.count < 20 {
            featuredProductIds.append(productId)
        }
    }

    mutating func removeFeaturedProduct(_ productId: String) {
        featuredProductIds.removeAll { $0 == productId }
    }

    mutating func moveFeaturedProduct(from index: Int, direction: Int) {
        let target = index + direction
        guard featuredProductIds.indices.contains(index), featuredProductIds.indices.contains(target) else { return }
        let item = featuredProductIds.remove(at: index)
        featuredProductIds.insert(item, at: target)
    }

    mutating func moveHomeSection(from index: Int, direction: Int) {
        let target = index + direction
        guard homeSections.indices.contains(index), homeSections.indices.contains(target) else { return }
        let item = homeSections.remove(at: index)
        homeSections.insert(item, at: target)
        normalizeHomeSectionOrder()
    }

    mutating func normalizeHomeSectionOrder() {
        for index in homeSections.indices {
            homeSections[index].sortOrder = index * 10
        }
    }

    func makeSettings() -> HomeSettings {
        var normalizedSections = homeSections
        for index in normalizedSections.indices {
            normalizedSections[index].title = normalizedSections[index].title.trimmed.isEmpty
                ? "Нүүр хэсэг"
                : normalizedSections[index].title.trimmed
            normalizedSections[index].sortOrder = index * 10
        }

        return HomeSettings(
            featuredHeader: featuredHeader.trimmed.isEmpty ? "Трэнд" : featuredHeader.trimmed,
            featuredProductIds: featuredProductIds,
            featuredLinkMode: featuredLinkMode,
            featuredHeroCampaignId: featuredHeroCampaignId.trimmed.isEmpty ? nil : featuredHeroCampaignId.trimmed,
            featuredCustomCategoryId: featuredCustomCategoryId,
            showFeaturedSection: showFeaturedSection,
            showNewArrivalsSection: showNewArrivalsSection,
            showSaleSection: showSaleSection,
            showRecentlyViewedSection: showRecentlyViewedSection,
            homeSections: normalizedSections
        )
    }
}

private extension String {
    nonisolated var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
