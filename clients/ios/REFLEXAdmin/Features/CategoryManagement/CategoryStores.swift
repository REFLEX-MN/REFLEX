import Foundation
import Observation
import SwiftUI
import REFLEXCore

@MainActor
@Observable
final class CategoryListStore {
    private let categoryService: AdminCategoryServicing
    private var hasLoaded = false

    var state: LoadState<[REFLEXCore.Category]> = .idle
    var reloadErrorMessage: String?

    init(categoryService: AdminCategoryServicing? = nil) {
        self.categoryService = categoryService ?? LiveAdminCategoryService()
    }

    var categories: [REFLEXCore.Category] {
        state.value ?? []
    }

    func loadIfNeeded() async {
        guard !hasLoaded else { return }
        hasLoaded = true
        await reload()
    }

    func reload() async {
        let previousCategories = categories
        let hadLoadedContent = state.hasValue
        reloadErrorMessage = nil
        if !hadLoadedContent {
            state = .loading
        }
        do {
            state = .loaded(try await categoryService.fetchAllCategories())
        } catch {
            if hadLoadedContent {
                state = .loaded(previousCategories)
                reloadErrorMessage = error.localizedDescription
            } else {
                state = .failed(error.localizedDescription)
            }
        }
    }

    @discardableResult
    func moveCategories(from source: IndexSet, to destination: Int) async -> Bool {
        let previousCategories = categories
        var reorderedCategories = previousCategories
        reorderedCategories.move(fromOffsets: source, toOffset: destination)
        state = .loaded(reorderedCategories)

        do {
            try await categoryService.updateCategorySortOrders(reorderedCategories)
            return true
        } catch {
            state = .loaded(previousCategories)
            return false
        }
    }

    @discardableResult
    func deleteCategory(_ category: REFLEXCore.Category) async -> Bool {
        let previousState = state
        let previousCategories = categories
        do {
            try await categoryService.deleteCategory(id: category.id)
            state = .loaded(previousCategories.filter { $0.id != category.id })
            return true
        } catch {
            state = previousState
            return false
        }
    }
}

@MainActor
@Observable
final class CategoryFormStore {
    private let categoryService: AdminCategoryServicing

    var draft: CategoryDraft
    var isSaving = false
    var errorMessage: String?

    init(category: REFLEXCore.Category? = nil, categoryService: AdminCategoryServicing? = nil) {
        self.categoryService = categoryService ?? LiveAdminCategoryService()
        self.draft = CategoryDraft(category: category)
    }

    @discardableResult
    func save(existingCategory: REFLEXCore.Category?) async -> Bool {
        guard draft.isValid else {
            errorMessage = "Талбаруудыг бүрэн бөглөнө үү"
            return false
        }

        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        do {
            if let existingCategory {
                try await categoryService.updateCategory(
                    id: existingCategory.id,
                    name: draft.name.trimmingCharacters(in: .whitespacesAndNewlines),
                    icon: draft.icon.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : draft.icon.trimmingCharacters(in: .whitespacesAndNewlines),
                    imageURL: existingCategory.imageURL,
                    sortOrder: existingCategory.sortOrder
                )
            } else {
                try await categoryService.createCategory(
                    id: draft.normalizedCategoryID,
                    name: draft.name.trimmingCharacters(in: .whitespacesAndNewlines),
                    icon: draft.icon.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : draft.icon.trimmingCharacters(in: .whitespacesAndNewlines),
                    imageURL: nil,
                    sortOrder: draft.sortOrder
                )
            }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
