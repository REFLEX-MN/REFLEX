import Foundation
import Observation
import SwiftUI
import PhotosUI
import UIKit
import REFLEXCore

@MainActor
@Observable
final class CampaignListStore {
    private let campaignService: AdminCampaignServicing
    private var hasLoaded = false

    var state: LoadState<[AdminCampaign]> = .idle
    var reloadErrorMessage: String?

    init(campaignService: AdminCampaignServicing? = nil) {
        self.campaignService = campaignService ?? LiveAdminCampaignService()
    }

    var campaigns: [AdminCampaign] {
        state.value ?? []
    }

    func loadIfNeeded() async {
        guard !hasLoaded else { return }
        hasLoaded = true
        await reload()
    }

    func reload() async {
        let previousCampaigns = campaigns
        let hadLoadedContent = state.hasValue
        reloadErrorMessage = nil
        if !hadLoadedContent {
            state = .loading
        }
        do {
            state = .loaded(try await campaignService.fetchAllCampaigns())
        } catch {
            if hadLoadedContent {
                state = .loaded(previousCampaigns)
                reloadErrorMessage = error.localizedDescription
            } else {
                state = .failed(error.localizedDescription)
            }
        }
    }

    @discardableResult
    func moveCampaigns(from source: IndexSet, to destination: Int) async -> Bool {
        let previousCampaigns = campaigns
        var reorderedCampaigns = previousCampaigns
        reorderedCampaigns.move(fromOffsets: source, toOffset: destination)
        state = .loaded(reorderedCampaigns)

        do {
            try await campaignService.updateCampaignSortOrders(reorderedCampaigns)
            return true
        } catch {
            state = .loaded(previousCampaigns)
            return false
        }
    }

    @discardableResult
    func deleteCampaign(_ campaign: AdminCampaign) async -> Bool {
        let previousState = state
        let previousCampaigns = campaigns
        do {
            try await campaignService.deleteCampaign(id: campaign.id)
            state = .loaded(previousCampaigns.filter { $0.id != campaign.id })
            return true
        } catch {
            state = previousState
            return false
        }
    }
}

@MainActor
@Observable
final class CampaignFormStore {
    private let campaignService: AdminCampaignServicing
    private let categoryService: AdminCategoryServicing

    var draft: CampaignDraft
    var categoriesState: LoadState<[REFLEXCore.Category]> = .idle
    var isSaving = false
    var errorMessage: String?

    init(
        campaign: AdminCampaign? = nil,
        campaignService: AdminCampaignServicing? = nil,
        categoryService: AdminCategoryServicing? = nil
    ) {
        self.campaignService = campaignService ?? LiveAdminCampaignService()
        self.categoryService = categoryService ?? LiveAdminCategoryService()
        self.draft = CampaignDraft(campaign: campaign)
    }

    var categories: [REFLEXCore.Category] {
        categoriesState.value ?? []
    }

    func loadCategories() async {
        categoriesState = .loading
        do {
            categoriesState = .loaded(try await categoryService.fetchAllCategories())
        } catch {
            categoriesState = .failed(error.localizedDescription)
        }
    }

    func loadSelectedImage(_ item: PhotosPickerItem?) async {
        guard let item,
              let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data),
              let compressed = AdminService.compressImage(image, maxSizeKB: 800) else {
            return
        }

        draft.selectedImageData = compressed
        draft.existingImageURL = nil
    }

    @discardableResult
    func save(campaign: AdminCampaign?) async -> Bool {
        guard draft.isValid else {
            errorMessage = "Талбаруудыг бүрэн бөглөнө үү"
            return false
        }

        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        do {
            let input = draft.makeInput()
            if let campaign {
                try await campaignService.updateCampaign(id: campaign.id, input)
            } else {
                _ = try await campaignService.createCampaign(input)
            }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}

@MainActor
@Observable
final class HomeContentStore {
    private let campaignService: AdminCampaignServicing
    private let categoryService: AdminCategoryServicing
    private let productService: AdminProductServicing
    private var hasLoaded = false

    var loadState: LoadState<Void> = .idle
    var campaigns: [AdminCampaign] = []
    var categories: [REFLEXCore.Category] = []
    var products: [AdminProduct] = []
    var draft = HomeContentDraft()
    var productSearch = ""
    var isSaving = false
    var reloadErrorMessage: String?
    var errorMessage: String?

    init(
        campaignService: AdminCampaignServicing? = nil,
        categoryService: AdminCategoryServicing? = nil,
        productService: AdminProductServicing? = nil
    ) {
        self.campaignService = campaignService ?? LiveAdminCampaignService()
        self.categoryService = categoryService ?? LiveAdminCategoryService()
        self.productService = productService ?? LiveAdminProductService()
    }

    var filteredProducts: [AdminProduct] {
        let query = productSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = products.filter(\.isActive)
        if query.isEmpty {
            return Array(base.prefix(20))
        }
        return Array(base.filter { $0.name.localizedCaseInsensitiveContains(query) }.prefix(20))
    }

    func loadIfNeeded() async {
        guard !hasLoaded else { return }
        hasLoaded = true
        await reload()
    }

    func reload() async {
        let hadLoadedContent = loadState.hasValue
        let previousCampaigns = campaigns
        let previousCategories = categories
        let previousProducts = products
        let previousDraft = draft

        reloadErrorMessage = nil
        if !hadLoadedContent {
            loadState = .loading
        }

        do {
            async let campaignsTask = campaignService.fetchAllCampaigns()
            async let categoriesTask = categoryService.fetchAllCategories()
            async let productsTask = productService.fetchAllProducts()
            async let settingsTask = campaignService.fetchHomeSettings()

            let loadedCampaigns = try await campaignsTask
            let loadedCategories = try await categoriesTask
            let loadedProducts = try await productsTask
            let loadedSettings = try await settingsTask

            campaigns = loadedCampaigns
            categories = loadedCategories
            products = loadedProducts
            draft.load(settings: loadedSettings)
            loadState = .loaded(())
        } catch {
            if hadLoadedContent {
                campaigns = previousCampaigns
                categories = previousCategories
                products = previousProducts
                draft = previousDraft
                reloadErrorMessage = error.localizedDescription
                loadState = .loaded(())
            } else {
                loadState = .failed(error.localizedDescription)
            }
        }
    }

    @discardableResult
    func moveCampaign(from index: Int, direction: Int) async -> Bool {
        let target = index + direction
        guard campaigns.indices.contains(index), campaigns.indices.contains(target) else { return false }

        let previousCampaigns = campaigns
        let campaign = campaigns.remove(at: index)
        campaigns.insert(campaign, at: target)

        do {
            try await campaignService.updateCampaignSortOrders(campaigns)
            return true
        } catch {
            campaigns = previousCampaigns
            errorMessage = error.localizedDescription
            return false
        }
    }

    func toggleFeaturedProduct(_ productId: String) {
        draft.toggleFeaturedProduct(productId)
    }

    func removeFeaturedProduct(_ productId: String) {
        draft.removeFeaturedProduct(productId)
    }

    func moveFeaturedProduct(from index: Int, direction: Int) {
        draft.moveFeaturedProduct(from: index, direction: direction)
    }

    func moveHomeSection(from index: Int, direction: Int) {
        draft.moveHomeSection(from: index, direction: direction)
    }

    @discardableResult
    func save() async -> Bool {
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        do {
            try await campaignService.saveHomeSettings(draft.makeSettings())
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
