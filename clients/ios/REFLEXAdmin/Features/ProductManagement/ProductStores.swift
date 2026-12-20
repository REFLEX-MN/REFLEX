import Foundation
import Observation
import SwiftUI
import PhotosUI
import UIKit
import UniformTypeIdentifiers
import REFLEXCore

@MainActor
@Observable
final class ProductListStore {
    private let productService: AdminProductServicing
    private var hasLoaded = false

    var state: LoadState<[AdminProduct]> = .idle
    var reloadErrorMessage: String?
    var searchText = ""

    init(productService: AdminProductServicing? = nil) {
        self.productService = productService ?? LiveAdminProductService()
    }

    var products: [AdminProduct] {
        state.value ?? []
    }

    var filteredProducts: [AdminProduct] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return products }
        return products.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    func loadIfNeeded() async {
        guard !hasLoaded else { return }
        hasLoaded = true
        await reload()
    }

    func reload() async {
        let previousProducts = products
        let hadLoadedContent = state.hasValue
        reloadErrorMessage = nil
        if !hadLoadedContent {
            state = .loading
        }
        do {
            state = .loaded(try await productService.fetchAllProducts())
        } catch {
            if hadLoadedContent {
                state = .loaded(previousProducts)
                reloadErrorMessage = error.localizedDescription
            } else {
                state = .failed(error.localizedDescription)
            }
        }
    }

    @discardableResult
    func deleteProduct(_ product: AdminProduct) async -> Bool {
        let previousProducts = products
        do {
            try await productService.deleteProduct(id: product.id)
            state = .loaded(previousProducts.filter { $0.id != product.id })
            return true
        } catch {
            state = .loaded(previousProducts)
            return false
        }
    }
}

@MainActor
@Observable
final class ProductFormStore {
    private let productService: AdminProductServicing
    private let categoryService: AdminCategoryServicing

    var draft: ProductDraft
    var categoriesState: LoadState<[REFLEXCore.Category]> = .idle
    var isSaving = false
    var errorMessage: String?

    init(
        product: AdminProduct? = nil,
        productService: AdminProductServicing? = nil,
        categoryService: AdminCategoryServicing? = nil
    ) {
        self.productService = productService ?? LiveAdminProductService()
        self.categoryService = categoryService ?? LiveAdminCategoryService()
        self.draft = ProductDraft(product: product)
    }

    var categories: [REFLEXCore.Category] {
        categoriesState.value ?? []
    }

    func loadCategories() async {
        categoriesState = .loading
        do {
            categoriesState = .loaded(try await categoryService.fetchAllCategories())
        } catch {
            categoriesState = .failed("Ангилал ачаалахад алдаа гарлаа. Бүтээгдэхүүнийг ангилалгүй хадгалж болно.")
        }
    }

    func toggleSize(_ size: ProductSize) {
        if draft.selectedSizes.contains(size) {
            draft.selectedSizes.remove(size)
            draft.stockBySize[size] = nil
        } else {
            draft.selectedSizes.insert(size)
            draft.stockBySize[size] = draft.stockBySize[size] ?? "10"
        }
    }

    func toggleColor(_ color: String) {
        let key = normalizedColorKey(color)
        if draft.selectedColors.contains(where: { normalizedColorKey($0) == key }) {
            draft.selectedColors.removeAll { normalizedColorKey($0) == key }
            draft.existingImageColors = draft.existingImageColors.filter { normalizedColorKey($0.value) != key }
            draft.newImageColors = draft.newImageColors.filter { normalizedColorKey($0.value) != key }
        } else {
            draft.selectedColors.append(color)
        }
    }

    func selectColor(_ color: String, replacingColorKeys colorKeys: Set<String>) {
        let targetKey = normalizedColorKey(color)
        guard !targetKey.isEmpty else { return }

        let removedKeys = Set(draft.selectedColors.map(normalizedColorKey).filter(colorKeys.contains))
        draft.selectedColors.removeAll { colorKeys.contains(normalizedColorKey($0)) }
        draft.selectedColors.append(color)

        guard !removedKeys.isEmpty else { return }
        for (url, imageColor) in draft.existingImageColors where removedKeys.contains(normalizedColorKey(imageColor)) {
            draft.existingImageColors[url] = color
        }
        for (index, imageColor) in draft.newImageColors where removedKeys.contains(normalizedColorKey(imageColor)) {
            draft.newImageColors[index] = color
        }
    }

    func clearColors(withKeys colorKeys: Set<String>) {
        draft.selectedColors.removeAll { colorKeys.contains(normalizedColorKey($0)) }
        draft.existingImageColors = draft.existingImageColors.filter { !colorKeys.contains(normalizedColorKey($0.value)) }
        draft.newImageColors = draft.newImageColors.filter { !colorKeys.contains(normalizedColorKey($0.value)) }
    }

    func setExistingImageColor(_ color: String?, for url: String) {
        guard draft.existingImageURLs.contains(url), let color = normalizedSelectedColor(color) else {
            draft.existingImageColors.removeValue(forKey: url)
            return
        }
        draft.existingImageColors[url] = color
    }

    func setNewImageColor(_ color: String?, at index: Int) {
        guard draft.imageDataList.indices.contains(index), let color = normalizedSelectedColor(color) else {
            draft.newImageColors.removeValue(forKey: index)
            return
        }
        draft.newImageColors[index] = color
    }

    func updateStock(_ value: String, for size: ProductSize) {
        draft.stockBySize[size] = String(value.filter(\.isNumber).prefix(4))
    }

    func removeExistingImage(_ url: String) {
        draft.existingImageURLs.removeAll { $0 == url }
        draft.existingImageColors.removeValue(forKey: url)
    }

    func removeNewImage(at index: Int) {
        guard draft.imageDataList.indices.contains(index) else { return }
        draft.imageDataList.remove(at: index)
        draft.newImageColors.removeValue(forKey: index)
        draft.newImageColors = draft.newImageColors.reduce(into: [Int: String]()) { result, entry in
            result[entry.key > index ? entry.key - 1 : entry.key] = entry.value
        }
    }

    func removeNewVideo(at index: Int) {
        guard draft.videoDataList.indices.contains(index) else { return }
        draft.videoDataList.remove(at: index)
    }

    func loadSelectedPhotos(_ items: [PhotosPickerItem]) async {
        var newImages: [Data] = []
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data),
               let compressed = AdminService.compressImage(image, maxSizeKB: 450, maxDimension: 1800) {
                newImages.append(compressed)
            }
        }
        draft.imageDataList = newImages
        draft.newImageColors = draft.newImageColors.filter { $0.key < newImages.count }
    }

    func loadSelectedVideos(_ items: [PhotosPickerItem]) async {
        var newVideos: [ProductVideoInput] = []
        for item in items {
            guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
            let type = item.supportedContentTypes.first {
                $0.conforms(to: .movie) || $0.conforms(to: .video)
            } ?? .mpeg4Movie
            newVideos.append(
                ProductVideoInput(
                    data: data,
                    fileExtension: type.preferredFilenameExtension ?? "mp4",
                    contentType: type.preferredMIMEType ?? "video/mp4"
                )
            )
        }
        draft.videoDataList = newVideos
    }

    @discardableResult
    func save(product: AdminProduct?) async -> Bool {
        guard draft.isValid else {
            errorMessage = "Талбаруудыг бүрэн бөглөнө үү"
            return false
        }

        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        do {
            let input = draft.makeInput()
            if let product {
                try await productService.updateProduct(id: product.id, input)
            } else {
                _ = try await productService.createProduct(input)
            }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    private func normalizedSelectedColor(_ color: String?) -> String? {
        guard let color else { return nil }
        let key = normalizedColorKey(color)
        return draft.selectedColors.first { normalizedColorKey($0) == key }
    }

    private func normalizedColorKey(_ color: String) -> String {
        color.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
