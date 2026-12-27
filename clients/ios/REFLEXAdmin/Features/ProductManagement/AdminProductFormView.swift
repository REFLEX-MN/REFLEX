import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import UIKit
import REFLEXCore

struct AdminProductFormView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AdminAppState.self) private var appState

    @State private var product: AdminProduct?
    @State private var showImport = false
    @State private var importLink = ""
    @State private var cargoText = ""
    @State private var markupText = ""
    @State private var isImporting = false
    let onSave: (() -> Void)?

    @State private var store: ProductFormStore
    @State private var selectedPhotos: [PhotosPickerItem] = []
    @State private var selectedVideos: [PhotosPickerItem] = []
    @State private var isShowingColorPicker = false

    init(product: AdminProduct?, onSave: (() -> Void)? = nil) {
        _product = State(initialValue: product)
        self.onSave = onSave
        _store = State(initialValue: ProductFormStore(product: product))
    }

    private var isEditing: Bool {
        product != nil
    }

    var body: some View {
        ZStack {
            Color.adminBackground
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: Spacing.lg) {
                    importToggle
                    if showImport {
                        importSection
                    } else {
                        productFields
                    }
                    formActions
                }
                .padding(.horizontal, Spacing.screenPadding)
                .padding(.vertical, Spacing.md)
                .padding(.bottom, Spacing.xl)
            }
        }
        .disabled(isImporting)
        .interactiveDismissDisabled(isImporting)
        .navigationTitle(isEditing ? "Засах" : "Шинэ бүтээгдэхүүн")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button("Болих") {
                    dismiss()
                }
                .foregroundColor(.adminTextPrimary)
                .disabled(isImporting)
            }
        }
        .task {
            await store.loadCategories()
        }
        .onChange(of: selectedPhotos) { _, newItems in
            Task { await store.loadSelectedPhotos(newItems) }
        }
        .onChange(of: selectedVideos) { _, newItems in
            Task { await store.loadSelectedVideos(newItems) }
        }
        .sheet(isPresented: $isShowingColorPicker) {
            NavigationStack {
                AdminColorPickerSheet(store: store)
            }
        }
    }

    @ViewBuilder
    private var importToggle: some View {
        if !isEditing {
            ToggleRow(title: "Нийлүүлэгчээс оруулах", isOn: $showImport)
                .disabled(!showImport && !canStartImport)
                .onChange(of: showImport) { _, _ in store.errorMessage = nil }
        }
    }

    @ViewBuilder
    private var productFields: some View {
        basicInfoSection
        if let product, product.isSupplierManaged {
            supplierSummary(product)
        } else {
            colorSection
        }
        imageSection
        videoSection
        categorySection
        if product?.isSupplierManaged != true {
            pricingSection
            sizesSection
        }
        flagsSection
        preorderSection
        externalLinkSection
    }

    @ViewBuilder
    private var formActions: some View {
        if let errorMessage = store.errorMessage {
            Text(errorMessage)
                .font(.reflexBody(12))
                .foregroundColor(.adminRed)
                .frame(maxWidth: .infinity, alignment: .leading)
        }

        if !showImport {
            AdminPrimaryButton(
                title: isEditing ? "ХАДГАЛАХ" : "НЭМЭХ",
                action: { Task { await saveProduct() } },
                isLoading: store.isSaving,
                isDisabled: !store.draft.isValid
            )
        }
    }

    private var etaFields: some View {
        HStack(spacing: Spacing.sm) {
            AdminFormTextField(
                placeholder: "Доод хоног",
                text: binding(\.preorderMinDaysText),
                icon: "calendar",
                keyboardType: .numberPad
            )

            AdminFormTextField(
                placeholder: "Дээд хоног",
                text: binding(\.preorderMaxDaysText),
                icon: "calendar",
                keyboardType: .numberPad
            )
        }
    }

    // Keep an in-progress manual entry safe. Both modes use the same ETA fields.
    private var canStartImport: Bool {
        var empty = ProductDraft()
        empty.preorderMinDaysText = store.draft.preorderMinDaysText
        empty.preorderMaxDaysText = store.draft.preorderMaxDaysText
        return selectedPhotos.isEmpty && selectedVideos.isEmpty && store.draft == empty
    }

    private var importAmounts: (cargo: Int, markup: Int)? {
        guard let cargo = Int(cargoText), let markup = Int(markupText),
              (0...100_000_000).contains(cargo), (0...100_000_000).contains(markup) else { return nil }
        return (cargo, markup)
    }

    private var importSection: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            MarketFinder(link: $importLink)
            AdminFormTextField(placeholder: "Барааны бүтэн холбоос", text: $importLink, keyboardType: .URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            HStack(spacing: Spacing.sm) {
                AdminFormTextField(placeholder: "Карго (₮)", text: $cargoText, keyboardType: .numberPad)
                AdminFormTextField(placeholder: "Нэмэх дүн (₮)", text: $markupText, keyboardType: .numberPad)
            }
            etaFields
            Text("Өнгө бүр тусдаа ноорог болно. Нийтлэхийн өмнө барааны мэдээллийг шалгаарай.")
                .font(.reflexBody(14))
                .foregroundColor(.adminTextSecondary)
            AdminPrimaryButton(
                title: "НООРОГ ҮҮСГЭХ",
                action: { Task { await importProduct() } },
                isLoading: isImporting,
                isDisabled: importLink.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || importAmounts == nil || store.draft.preorderWindow == nil
            )
        }
    }

    private func importProduct() async {
        guard !isImporting, let amounts = importAmounts, let eta = store.draft.preorderWindow else { return }
        isImporting = true
        store.errorMessage = nil
        defer { isImporting = false }
        do {
            let imported = try await AdminService.shared.importSupplierProduct(
                link: importLink.trimmingCharacters(in: .whitespacesAndNewlines),
                cargoMnt: amounts.cargo, markupMnt: amounts.markup,
                etaMinDays: eta.etaMinDays, etaMaxDays: eta.etaMaxDays
            )
            product = imported
            store.draft = ProductDraft(product: imported)
            showImport = false
            // The server saved the drafts even if staff close without publishing.
            onSave?()
        } catch {
            store.errorMessage = error.localizedDescription
        }
    }

    private func supplierSummary(_ product: AdminProduct) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            AdminSectionLabel(title: "НИЙЛҮҮЛЭГЧ")
            Text(([Decimal(product.price).formattedAsMoney] + product.colors).joined(separator: " · "))
                .font(.reflexBody(17, weight: .medium))
            ForEach(product.sizes, id: \.self) { size in
                HStack {
                    Text(size)
                    Spacer()
                    Text("\(product.stock[size] ?? 0) ш")
                }
                .font(.reflexBody(14))
                AdminHairline()
            }
            Text("Үнэ болон үлдэгдэл автоматаар шинэчлэгдэнэ.")
                .font(.reflexBody(14))
                .foregroundColor(.adminTextSecondary)
        }
        .foregroundColor(.adminTextPrimary)
    }

    private var imageSection: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            AdminSectionLabel(title: "ЗУРАГ")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Spacing.sm) {
                    ForEach(store.draft.existingImageURLs, id: \.self) { url in
                        let currentColor = store.draft.existingImageColors[url]

                        ZStack(alignment: .topTrailing) {
                            CachedImage(urlString: url)
                            .frame(width: 100, height: 100)
                            .clipShape(RoundedRectangle(cornerRadius: CornerRadius.small))

                            Button {
                                store.removeExistingImage(url)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundColor(.white)
                                    .background(Circle().fill(Color.black.opacity(0.5)))
                            }
                            .padding(4)
                        }
                        .overlay(alignment: .bottomLeading) {
                            imageColorMenu(
                                currentColor: currentColor,
                                selectedColors: selectedImageColors
                            ) { color in
                                store.setExistingImageColor(color, for: url)
                            }
                            .padding(6)
                        }
                    }

                    ForEach(Array(store.draft.imageDataList.enumerated()), id: \.offset) { index, data in
                        let currentColor = store.draft.newImageColors[index]

                        ZStack(alignment: .topTrailing) {
                            if let uiImage = UIImage(data: data) {
                                Image(uiImage: uiImage)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(width: 100, height: 100)
                                    .clipShape(RoundedRectangle(cornerRadius: CornerRadius.small))
                            }

                            Button {
                                store.removeNewImage(at: index)
                                if selectedPhotos.indices.contains(index) {
                                    selectedPhotos.remove(at: index)
                                }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundColor(.white)
                                    .background(Circle().fill(Color.black.opacity(0.5)))
                            }
                            .padding(4)
                        }
                        .overlay(alignment: .bottomLeading) {
                            imageColorMenu(
                                currentColor: currentColor,
                                selectedColors: selectedImageColors
                            ) { color in
                                store.setNewImageColor(color, at: index)
                            }
                            .padding(6)
                        }
                    }

                    PhotosPicker(
                        selection: $selectedPhotos,
                        maxSelectionCount: 5,
                        matching: .images
                    ) {
                        RoundedRectangle(cornerRadius: CornerRadius.small)
                            .fill(Color.adminSurface)
                            .frame(width: 100, height: 100)
                            .overlay {
                                VStack(spacing: 4) {
                                    Image(systemName: "plus")
                                        .font(.reflexDisplay(24, weight: .light))
                                    Text("Нэмэх")
                                        .font(.reflexBody(10))
                                }
                                .foregroundColor(.adminTextSecondary)
                            }
                    }
                }
                .padding(.vertical, 4)
            }

            if !store.draft.hasImages {
                Text("Дор хаяж 1 зураг оруулна уу")
                    .font(.reflexBody(12))
                    .foregroundColor(.adminRed)
            }
        }
    }

    private var videoSection: some View {
        let selectedVideoCount = store.draft.videoDataList.count

        return VStack(alignment: .leading, spacing: Spacing.sm) {
            AdminSectionLabel(title: "ВИДЕО")

            VStack(spacing: Spacing.sm) {
                PhotosPicker(
                    selection: $selectedVideos,
                    maxSelectionCount: 3,
                    matching: .videos
                ) {
                    HStack(spacing: Spacing.sm) {
                        Image(systemName: "video.badge.plus")
                            .foregroundColor(.adminTextSecondary)
                        Text(selectedVideoCount == 0 ? "Видео файл нэмэх" : "\(selectedVideoCount) видео сонгосон")
                            .foregroundColor(.adminTextPrimary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.reflexBody(12, weight: .medium))
                            .foregroundColor(.adminTextSecondary)
                    }
                    .font(.reflexBody(14))
                    .padding(Spacing.md)
                    .background(
                        RoundedRectangle(cornerRadius: CornerRadius.medium)
                            .fill(Color.adminSurface)
                    )
                }

                ForEach(Array(store.draft.videoDataList.enumerated()), id: \.offset) { index, video in
                    SelectedVideoRow(index: index, video: video) {
                        store.removeNewVideo(at: index)
                        if selectedVideos.indices.contains(index) {
                            selectedVideos.remove(at: index)
                        }
                    }
                }

                AdminFormTextField(
                    placeholder: "Зурагтай хамт харагдах барааны видео URL",
                    text: binding(\.productVideoURLsText),
                    icon: "play.rectangle",
                    keyboardType: .URL
                )

                // Product-level `videoUrl`: shown as an extra gallery page in
                // the customer app. Empty saves as null.
                AdminFormTextField(
                    placeholder: "Видео URL (заавал биш)",
                    text: binding(\.explanationVideoURL),
                    icon: "video",
                    keyboardType: .URL
                )
            }
        }
    }

    private var basicInfoSection: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            AdminSectionLabel(title: "ҮНДСЭН МЭДЭЭЛЭЛ")

            VStack(spacing: Spacing.sm) {
                AdminFormTextField(
                    placeholder: "Бүтээгдэхүүний нэр",
                    text: binding(\.name),
                    icon: "tag"
                )

                AdminFormTextField(
                    placeholder: "Тайлбар",
                    text: binding(\.description),
                    icon: "text.alignleft",
                    isMultiline: true
                )
            }
        }
    }

    private var categorySection: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            AdminSectionLabel(title: "АНГИЛАЛ")

            Menu {
                Button("Сонгоогүй") {
                    store.draft.selectedCategoryId = nil
                }

                ForEach(store.categories.filter(isSelectableCategory)) { category in
                    Button(category.name) {
                        store.draft.selectedCategoryId = category.id
                    }
                }
            } label: {
                HStack {
                    Image(systemName: "folder")
                        .foregroundColor(.adminTextSecondary)

                    Text(selectedCategoryName)
                        .foregroundColor(store.draft.selectedCategoryId == nil ? .adminTextSecondary : .adminTextPrimary)

                    Spacer()

                    Image(systemName: "chevron.down")
                        .foregroundColor(.adminTextSecondary)
                }
                .font(.reflexBody(14))
                .padding(Spacing.md)
                .background(
                    RoundedRectangle(cornerRadius: CornerRadius.medium)
                        .fill(Color.adminSurface)
                )
            }
            .disabled(store.categoriesState.isLoading || store.categoriesState.errorMessage != nil)

            if store.categoriesState.isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if let categoryError = store.categoriesState.errorMessage {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(categoryError)
                        .font(.reflexBody(12))
                        .foregroundColor(.adminRed)

                    Button("Ангилал дахин ачаалах") {
                        Task { await store.loadCategories() }
                    }
                    .font(.reflexBody(12, weight: .medium))
                    .foregroundColor(.adminRed)
                }
            }
        }
    }

    private var colorSection: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack {
                AdminSectionLabel(title: "ӨНГӨ")

                Spacer()

                Button {
                    isShowingColorPicker = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: selectedImageColors.isEmpty ? "paintpalette" : "plus")
                        Text(selectedImageColors.isEmpty ? "Сонгох" : "Нэмэх")
                    }
                    .font(.reflexBody(12, weight: .semibold))
                    .foregroundColor(.adminRed)
                }
                .buttonStyle(.plain)
            }

            if selectedImageColors.isEmpty {
                Button {
                    isShowingColorPicker = true
                } label: {
                    HStack(spacing: Spacing.sm) {
                        Image(systemName: "paintpalette")
                            .font(.reflexBody(18, weight: .semibold))
                            .foregroundColor(.adminRed)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(Color.adminRed.opacity(0.1)))

                        Text("Өнгө сонгох")
                            .font(.reflexBody(14, weight: .semibold))
                            .foregroundColor(.adminTextPrimary)

                        Spacer()

                        Image(systemName: "chevron.right")
                            .font(.reflexBody(12, weight: .semibold))
                            .foregroundColor(.adminTextSecondary)
                    }
                    .padding(Spacing.md)
                    .background(
                        RoundedRectangle(cornerRadius: CornerRadius.medium)
                            .fill(Color.adminSurface)
                    )
                }
                .buttonStyle(.plain)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Spacing.sm) {
                        ForEach(selectedImageColors, id: \.self) { color in
                            AdminSelectedColorChip(name: color) {
                                store.toggleColor(color)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private var selectedImageColors: [String] {
        AdminProductColorPalette.orderedColors(store.draft.selectedColors)
    }

    @ViewBuilder
    private func imageColorMenu(
        currentColor: String?,
        selectedColors: [String],
        onSelect: @escaping (String?) -> Void
    ) -> some View {
        if !selectedColors.isEmpty && product?.isSupplierManaged != true {
            Menu {
                Button("Бүх өнгө") {
                    onSelect(nil)
                }

                ForEach(selectedColors, id: \.self) { color in
                    Button(color) {
                        onSelect(color)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Circle()
                        .fill(AdminProductColorPalette.color(for: currentColor))
                        .frame(width: 10, height: 10)
                        .overlay(Circle().stroke(Color.white.opacity(0.85), lineWidth: 1))

                    Text(currentColor ?? "Бүх")
                        .font(.reflexBody(10, weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundColor(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.black.opacity(0.62)))
            }
        }
    }

    private var selectedCategoryName: String {
        guard
            let selectedCategoryId = store.draft.selectedCategoryId,
            let category = store.categories.first(where: { $0.id == selectedCategoryId })
        else {
            return "Ангилал сонгох"
        }

        return category.name
    }

    // True when the sale price is set and lower than the base price, i.e.
    // customers will see the product marked down.
    private var isSaleActive: Bool {
        guard let price = store.draft.priceValue, let salePrice = store.draft.salePriceValue else { return false }
        return salePrice > 0 && salePrice < price
    }

    private var salePercent: Int {
        guard let price = store.draft.priceValue, let salePrice = store.draft.salePriceValue, price > 0 else { return 0 }
        return Int(((price - salePrice) / price * 100).rounded())
    }

    private var pricingSection: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            AdminSectionLabel(title: "ҮНЭ")

            VStack(alignment: .leading, spacing: Spacing.sm) {
                AdminFormTextField(
                    placeholder: "Үндсэн үнэ",
                    text: binding(\.priceText),
                    icon: "tugriksign",
                    keyboardType: .numberPad
                )

                AdminFormTextField(
                    placeholder: "Хямдралтай үнэ (хоосон бол хямдралгүй)",
                    text: binding(\.salePriceText),
                    icon: "tag",
                    keyboardType: .numberPad
                )

                if isSaleActive {
                    // Red left-spine note, not a boxy border.
                    AdminSaleSpineNote(
                        caption: "ХЯМДРАЛ ИДЭВХТЭЙ",
                        detail: Text("\(Decimal(store.draft.priceValue ?? 0).formattedAsMoney)")
                            .strikethrough()
                            .foregroundColor(.adminTextSecondary)
                            + Text(" → \(Decimal(store.draft.salePriceValue ?? 0).formattedAsMoney) · −\(salePercent)%")
                    )
                } else if store.draft.salePriceValue != nil {
                    Text("Хямдралтай үнэ үндсэн үнээс бага байх ёстой.")
                        .font(.reflexBody(16))
                        .foregroundColor(.adminAmber)
                }
            }
        }
    }

    private var sizesSection: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            AdminSectionLabel(title: "РАЗМЕР & ТОО ШИРХЭГ")

            VStack(spacing: Spacing.sm) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: Spacing.xs) {
                    ForEach(ProductSize.allCases, id: \.self) { size in
                        SizeToggle(size: size, isSelected: store.draft.selectedSizes.contains(size)) {
                            store.toggleSize(size)
                        }
                    }
                }

                if !store.draft.selectedSizes.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(ProductSize.sortedByDisplayOrder(store.draft.selectedSizes), id: \.self) { size in
                            StockStepperRow(
                                size: size.rawValue,
                                stockText: stockBinding(for: size),
                                onAdjust: { delta in adjustStock(for: size, by: delta) }
                            )

                            AdminHairline()
                        }
                    }

                    // Restock alerts are handled server-side: raising a size
                    // from 0 notifies customers waiting on that size.
                    Text("Нөөц 0-оос дээш болмогц тухайн размерыг хүлээж буй хэрэглэгчдэд автоматаар мэдэгдэл очно.")
                        .font(.reflexBody(14))
                        .foregroundColor(.adminTextSecondary)
                }
            }
        }
    }

    private func adjustStock(for size: ProductSize, by delta: Int) {
        let current = Int(store.draft.stockBySize[size] ?? "0") ?? 0
        store.updateStock(String(max(0, current + delta)), for: size)
    }

    private var flagsSection: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            AdminSectionLabel(title: "ТОХИРГОО")

            VStack(spacing: 0) {
                ToggleRow(title: "Онцлох бүтээгдэхүүн", isOn: binding(\.isFeatured))

                Divider().padding(.leading, 48)

                ToggleRow(title: "Шинэ ирсэн", isOn: binding(\.isNewArrival))

                if isEditing {
                    Divider().padding(.leading, 48)
                    ToggleRow(title: "Идэвхтэй", isOn: binding(\.isActive))
                }
            }
            .background(
                RoundedRectangle(cornerRadius: CornerRadius.medium)
                    .fill(Color.adminSurface)
            )
        }
    }

    // Live stream sales: goods arrive at the store after payment. The ETA
    // window shows on the product page and the order timeline.
    private var preorderSection: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            AdminSectionLabel(title: "УРЬДЧИЛСАН ЗАХИАЛГА")

            if product?.isSupplierManaged != true {
                VStack(spacing: 0) {
                    ToggleRow(title: "Урьдчилсан захиалга", isOn: binding(\.isPreorder))
                }
                .background(
                    RoundedRectangle(cornerRadius: CornerRadius.medium)
                        .fill(Color.adminSurface)
                )
            }

            if store.draft.isPreorder {
                etaFields

                if let window = store.draft.preorderWindow {
                    Text("Төлбөр төлснөөс хойш \(window.etaText)т ирнэ гэж харагдана.")
                        .font(.reflexBody(14))
                        .foregroundColor(.adminTextSecondary)
                } else {
                    Text("Хоногийн тоо буруу байна. Доод нь 1-ээс дээш, дээд нь доодоос багагүй байх ёстой.")
                        .font(.reflexBody(14))
                        .foregroundColor(.adminAmber)
                }
            }
        }
    }

    private var externalLinkSection: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            AdminSectionLabel(title: "ГАДААД ХОЛБООС")

            AdminFormTextField(
                placeholder: "Facebook постын линк (заавал биш)",
                text: binding(\.externalURL),
                icon: "link",
                keyboardType: .URL
            )
        }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<ProductDraft, Value>) -> Binding<Value> {
        Binding(
            get: {
                MainActor.assumeIsolated {
                    store.draft[keyPath: keyPath]
                }
            },
            set: { newValue in
                MainActor.assumeIsolated {
                    store.draft[keyPath: keyPath] = newValue
                }
            }
        )
    }

    private func stockBinding(for size: ProductSize) -> Binding<String> {
        Binding(
            get: {
                MainActor.assumeIsolated {
                    store.draft.stockBySize[size] ?? "0"
                }
            },
            set: { newValue in
                MainActor.assumeIsolated {
                    store.updateStock(newValue, for: size)
                }
            }
        )
    }

    private func isSelectableCategory(_ category: REFLEXCore.Category) -> Bool {
        category.id != "all" && category.id != "new-arrivals" && category.id != "sale"
    }

    private func saveProduct() async {
        let didSave = await store.save(product: product)
        if didSave {
            appState.showToast(isEditing ? "Бүтээгдэхүүн шинэчлэгдлээ" : "Бүтээгдэхүүн нэмэгдлээ", type: .success)
            onSave?()
            dismiss()
        } else if let errorMessage = store.errorMessage {
            appState.showToast(errorMessage, type: .error)
        }
    }
}

private struct AdminProductColorOption: Identifiable, Hashable {
    let name: String
    let group: String
    let color: Color

    var id: String { key }
    var key: String { AdminProductColorPalette.normalizedKey(name) }

    init(name: String, group: String, color: Color) {
        self.name = name
        self.group = group
        self.color = color
    }
}

private struct AdminProductColorFamily: Identifiable, Hashable {
    let name: String
    let options: [AdminProductColorOption]

    var id: String { name }
    var colorKeys: Set<String> {
        Set(options.map(\.key))
    }
}

private enum AdminProductColorPalette {
    static let neutral = "Саармаг"
    static let earth = "Бор / шаргал"
    static let redPink = "Улаан / ягаан"
    static let orangeYellow = "Шар / улбар"
    static let green = "Ногоон"
    static let blue = "Цэнхэр"
    static let purple = "Нил ягаан"
    static let other = "Бусад"

    static let groups = [neutral, earth, redPink, orangeYellow, green, blue, purple, other]

    static let options: [AdminProductColorOption] = [
        AdminProductColorOption(name: "Black", group: neutral, color: .black),
        AdminProductColorOption(name: "White", group: neutral, color: .white),
        AdminProductColorOption(name: "Off White", group: neutral, color: Color(red: 0.94, green: 0.92, blue: 0.86)),
        AdminProductColorOption(name: "Ivory", group: neutral, color: Color(red: 1.00, green: 0.96, blue: 0.82)),
        AdminProductColorOption(name: "Cream", group: neutral, color: Color(red: 0.96, green: 0.90, blue: 0.78)),
        AdminProductColorOption(name: "Gray", group: neutral, color: .gray),
        AdminProductColorOption(name: "Charcoal", group: neutral, color: Color(red: 0.12, green: 0.13, blue: 0.14)),
        AdminProductColorOption(name: "Silver", group: neutral, color: Color(red: 0.72, green: 0.72, blue: 0.74)),

        AdminProductColorOption(name: "Beige", group: earth, color: Color(red: 0.74, green: 0.64, blue: 0.49)),
        AdminProductColorOption(name: "Sand", group: earth, color: Color(red: 0.78, green: 0.69, blue: 0.56)),
        AdminProductColorOption(name: "Taupe", group: earth, color: Color(red: 0.50, green: 0.43, blue: 0.38)),
        AdminProductColorOption(name: "Tan", group: earth, color: Color(red: 0.71, green: 0.50, blue: 0.32)),
        AdminProductColorOption(name: "Camel", group: earth, color: Color(red: 0.64, green: 0.43, blue: 0.21)),
        AdminProductColorOption(name: "Brown", group: earth, color: .brown),
        AdminProductColorOption(name: "Chocolate", group: earth, color: Color(red: 0.22, green: 0.11, blue: 0.05)),

        AdminProductColorOption(name: "Red", group: redPink, color: .red),
        AdminProductColorOption(name: "Burgundy", group: redPink, color: Color(red: 0.43, green: 0.02, blue: 0.12)),
        AdminProductColorOption(name: "Maroon", group: redPink, color: Color(red: 0.32, green: 0.02, blue: 0.06)),
        AdminProductColorOption(name: "Coral", group: redPink, color: Color(red: 1.00, green: 0.38, blue: 0.32)),
        AdminProductColorOption(name: "Pink", group: redPink, color: .pink),
        AdminProductColorOption(name: "Rose", group: redPink, color: Color(red: 0.86, green: 0.29, blue: 0.43)),
        AdminProductColorOption(name: "Hot Pink", group: redPink, color: Color(red: 1.00, green: 0.08, blue: 0.45)),

        AdminProductColorOption(name: "Orange", group: orangeYellow, color: .orange),
        AdminProductColorOption(name: "Rust", group: orangeYellow, color: Color(red: 0.65, green: 0.24, blue: 0.08)),
        AdminProductColorOption(name: "Peach", group: orangeYellow, color: Color(red: 1.00, green: 0.70, blue: 0.53)),
        AdminProductColorOption(name: "Yellow", group: orangeYellow, color: .yellow),
        AdminProductColorOption(name: "Mustard", group: orangeYellow, color: Color(red: 0.84, green: 0.61, blue: 0.12)),
        AdminProductColorOption(name: "Gold", group: orangeYellow, color: Color(red: 0.90, green: 0.66, blue: 0.19)),

        AdminProductColorOption(name: "Green", group: green, color: .green),
        AdminProductColorOption(name: "Olive", group: green, color: Color(red: 0.31, green: 0.36, blue: 0.16)),
        AdminProductColorOption(name: "Khaki", group: green, color: Color(red: 0.56, green: 0.54, blue: 0.35)),
        AdminProductColorOption(name: "Mint", group: green, color: Color(red: 0.47, green: 0.86, blue: 0.67)),
        AdminProductColorOption(name: "Sage", group: green, color: Color(red: 0.53, green: 0.62, blue: 0.49)),
        AdminProductColorOption(name: "Teal", group: green, color: Color(red: 0.00, green: 0.48, blue: 0.48)),

        AdminProductColorOption(name: "Blue", group: blue, color: .blue),
        AdminProductColorOption(name: "Sky Blue", group: blue, color: Color(red: 0.42, green: 0.72, blue: 0.96)),
        AdminProductColorOption(name: "Royal Blue", group: blue, color: Color(red: 0.09, green: 0.22, blue: 0.70)),
        AdminProductColorOption(name: "Navy", group: blue, color: Color(red: 0.04, green: 0.10, blue: 0.24)),
        AdminProductColorOption(name: "Denim", group: blue, color: Color(red: 0.12, green: 0.31, blue: 0.53)),
        AdminProductColorOption(name: "Turquoise", group: blue, color: Color(red: 0.11, green: 0.73, blue: 0.78)),

        AdminProductColorOption(name: "Purple", group: purple, color: .purple),
        AdminProductColorOption(name: "Lavender", group: purple, color: Color(red: 0.70, green: 0.61, blue: 0.86)),
        AdminProductColorOption(name: "Lilac", group: purple, color: Color(red: 0.78, green: 0.64, blue: 0.86)),
        AdminProductColorOption(name: "Plum", group: purple, color: Color(red: 0.36, green: 0.14, blue: 0.40))
    ]

    static var families: [AdminProductColorFamily] {
        groups
            .filter { $0 != other }
            .compactMap { group in
                let familyOptions = options.filter { $0.group == group }
                return familyOptions.isEmpty ? nil : AdminProductColorFamily(name: group, options: familyOptions)
            }
    }

    static func visibleOptions(for selectedColors: [String]) -> [AdminProductColorOption] {
        let knownKeys = Set(options.map(\.key))
        let customOptions = selectedColors.compactMap { color -> AdminProductColorOption? in
            let key = normalizedKey(color)
            guard !key.isEmpty, !knownKeys.contains(key) else { return nil }
            return AdminProductColorOption(name: color, group: other, color: .adminSurface)
        }
        return options + customOptions
    }

    static func orderedColors(_ colors: [String]) -> [String] {
        let selectedByKey = colors.reduce(into: [String: String]()) { result, color in
            let key = normalizedKey(color)
            guard !key.isEmpty, result[key] == nil else { return }
            result[key] = color
        }
        let known = options.compactMap { selectedByKey[$0.key] }
        let custom = colors.filter { color in
            !options.contains { $0.key == normalizedKey(color) }
        }
        return known + custom
    }

    static func color(for name: String?) -> Color {
        guard let name else { return .adminSurface }
        let key = normalizedKey(name)
        return options.first { $0.key == key }?.color ?? .adminSurface
    }

    static func option(for name: String) -> AdminProductColorOption? {
        let key = normalizedKey(name)
        return visibleOptions(for: [name]).first { $0.key == key }
    }

    nonisolated static func normalizedKey(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

private struct AdminSelectedColorChip: View {
    let name: String
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(AdminProductColorPalette.color(for: name))
                .frame(width: 18, height: 18)
                .overlay(Circle().stroke(Color.black.opacity(0.14), lineWidth: 1))

            Text(name)
                .font(.reflexBody(13, weight: .semibold))
                .foregroundColor(.adminTextPrimary)

            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.adminTextSecondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .frame(height: 40)
        .background(
            Capsule()
                .fill(Color.adminSurface)
        )
    }
}

private struct AdminColorPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var store: ProductFormStore
    @State private var searchText = ""

    private var filteredFamilies: [AdminProductColorFamily] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return AdminProductColorPalette.families }

        return AdminProductColorPalette.families.filter { family in
            family.name.lowercased().contains(query) ||
            family.options.contains { $0.name.lowercased().contains(query) }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            AdminColorSearchField(searchText: $searchText)
                .padding(.horizontal, Spacing.screenPadding)
                .padding(.top, Spacing.sm)

            List {
                if !store.draft.selectedColors.isEmpty {
                    Section("Сонгосон") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: Spacing.sm) {
                                ForEach(AdminProductColorPalette.orderedColors(store.draft.selectedColors), id: \.self) { color in
                                    AdminSelectedColorChip(name: color) {
                                        store.toggleColor(color)
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                Section("Ерөнхий өнгө") {
                    ForEach(filteredFamilies) { family in
                        NavigationLink {
                            AdminColorFamilyDetailView(family: family, store: store)
                        } label: {
                            AdminColorFamilyRow(
                                family: family,
                                selectedColor: selectedColor(in: family)
                            )
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.adminBackground)
        }
        .background(Color.adminBackground)
        .navigationTitle("Өнгө сонгох")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("Дуусгах") {
                    dismiss()
                }
                .foregroundColor(.adminRed)
            }
        }
    }

    private func selectedColor(in family: AdminProductColorFamily) -> String? {
        store.draft.selectedColors.first { color in
            family.colorKeys.contains(AdminProductColorPalette.normalizedKey(color))
        }
    }
}

private struct AdminColorFamilyDetailView: View {
    let family: AdminProductColorFamily
    @Bindable var store: ProductFormStore

    private var selectedColor: String? {
        store.draft.selectedColors.first { color in
            family.colorKeys.contains(AdminProductColorPalette.normalizedKey(color))
        }
    }

    var body: some View {
        List {
            Section {
                ForEach(family.options) { option in
                    AdminColorTableRow(
                        option: option,
                        isSelected: selectedColor.map(AdminProductColorPalette.normalizedKey) == option.key
                    ) {
                        store.selectColor(option.name, replacingColorKeys: family.colorKeys)
                    }
                }
            }

            if selectedColor != nil {
                Section {
                    Button(role: .destructive) {
                        store.clearColors(withKeys: family.colorKeys)
                    } label: {
                        Label("Өнгө хасах", systemImage: "trash")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.adminBackground)
        .navigationTitle(family.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct AdminColorFamilyRow: View {
    let family: AdminProductColorFamily
    let selectedColor: String?

    var body: some View {
        HStack(spacing: Spacing.md) {
            AdminColorFamilySwatches(options: Array(family.options.prefix(4)))

            VStack(alignment: .leading, spacing: 3) {
                Text(family.name)
                    .font(.reflexBody(15, weight: .semibold))
                    .foregroundColor(.adminTextPrimary)

                Text(selectedColor ?? "\(family.options.count) сонголт")
                    .font(.reflexBody(12))
                    .foregroundColor(.adminTextSecondary)
            }

            Spacer()

            if let selectedColor {
                HStack(spacing: 6) {
                    Circle()
                        .fill(AdminProductColorPalette.color(for: selectedColor))
                        .frame(width: 16, height: 16)
                        .overlay(Circle().stroke(Color.black.opacity(0.14), lineWidth: 1))

                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.adminRed)
                }
            }
        }
        .padding(.vertical, 3)
    }
}

private struct AdminColorFamilySwatches: View {
    let options: [AdminProductColorOption]

    var body: some View {
        ZStack(alignment: .leading) {
            ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                Circle()
                    .fill(option.color)
                    .frame(width: 24, height: 24)
                    .overlay(Circle().stroke(Color.black.opacity(0.14), lineWidth: 1))
                    .offset(x: CGFloat(index) * 13)
            }
        }
        .frame(width: 64, height: 28, alignment: .leading)
    }
}

private struct AdminColorSearchField: View {
    @Binding var searchText: String

    var body: some View {
        HStack(spacing: Spacing.sm) {
            Image(systemName: "magnifyingglass")
                .foregroundColor(.adminTextSecondary)

            TextField("Өнгө хайх", text: $searchText)
                .font(.reflexBody(14))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.adminTextSecondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, Spacing.md)
        .frame(height: 44)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.adminSurface)
        )
    }
}

private struct AdminColorTableRow: View {
    let option: AdminProductColorOption
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.md) {
                Circle()
                    .fill(option.color)
                    .frame(width: 26, height: 26)
                    .overlay(Circle().stroke(Color.black.opacity(0.14), lineWidth: 1))

                VStack(alignment: .leading, spacing: 2) {
                    Text(option.name)
                        .font(.reflexBody(15, weight: .semibold))
                        .foregroundColor(.adminTextPrimary)

                    Text(option.group)
                        .font(.reflexBody(11))
                        .foregroundColor(.adminTextSecondary)
                }

                Spacer(minLength: 0)

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(.adminRed)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct SizeToggle: View {
    let size: ProductSize
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(size.rawValue)
                .font(.reflexBody(16, weight: isSelected ? .bold : .medium))
                .foregroundColor(isSelected ? .adminOnAccent : .adminTextPrimary)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 44)
                .background(
                    RoundedRectangle(cornerRadius: CornerRadius.small)
                        .fill(isSelected ? Color.adminAccent : Color.adminSurface)
                )
        }
        .buttonStyle(.plain)
    }
}

// Per-size stock control: big +/- buttons around a directly editable count.
private struct StockStepperRow: View {
    let size: String
    @Binding var stockText: String
    let onAdjust: (Int) -> Void

    var body: some View {
        HStack(spacing: Spacing.md) {
            Text(size)
                .font(.reflexBody(18, weight: .bold))
                .foregroundColor(.adminTextPrimary)
                .frame(width: 56, alignment: .leading)

            Spacer()

            Button {
                onAdjust(-1)
            } label: {
                Text("−")
                    .font(.reflexBody(26, weight: .semibold))
                    .foregroundColor(.adminTextPrimary)
                    .frame(width: 52, height: 48)
                    .background(
                        RoundedRectangle(cornerRadius: CornerRadius.small)
                            .fill(Color.adminSurface)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(size) нөөц хасах")

            TextField("0", text: $stockText)
                .font(.reflexBody(20, weight: .bold))
                .foregroundColor(.adminTextPrimary)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .frame(width: 72, height: 48)
                .background(
                    RoundedRectangle(cornerRadius: CornerRadius.small)
                        .stroke(Color.adminHairline, lineWidth: 1)
                )

            Button {
                onAdjust(1)
            } label: {
                Text("+")
                    .font(.reflexBody(26, weight: .semibold))
                    .foregroundColor(.adminOnAccent)
                    .frame(width: 52, height: 48)
                    .background(
                        RoundedRectangle(cornerRadius: CornerRadius.small)
                            .fill(Color.adminAccent)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(size) нөөц нэмэх")
        }
        .padding(.vertical, Spacing.xs)
    }
}

private struct SelectedVideoRow: View {
    let index: Int
    let video: ProductVideoInput
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: Spacing.sm) {
            Image(systemName: "play.rectangle.fill")
                .foregroundColor(.adminTextSecondary)

            VStack(alignment: .leading, spacing: 2) {
                Text("Шинэ видео \(index + 1)")
                    .font(.reflexBody(13, weight: .medium))
                    .foregroundColor(.adminTextPrimary)

                Text(ByteCountFormatter.string(fromByteCount: Int64(video.data.count), countStyle: .file))
                    .font(.reflexBody(11))
                    .foregroundColor(.adminTextSecondary)
            }

            Spacer()

            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundColor(.adminTextSecondary)
            }
            .buttonStyle(.plain)
        }
        .padding(Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.adminSurface)
        )
    }
}

struct ToggleRow: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(title)
                .font(.reflexBody(14))
                .foregroundColor(.adminTextPrimary)
        }
        .toggleStyle(SwitchToggleStyle(tint: .adminRed))
        .padding(.horizontal, Spacing.md)
        .padding(.vertical, Spacing.sm)
    }
}

#Preview {
    NavigationStack {
        AdminProductFormView(product: nil)
            .environment(AdminAppState())
    }
}

private struct MarketFinder: View {
    @Environment(AdminAppState.self) private var appState
    @Binding var link: String
    @State private var query = ""
    @State private var market = ""
    @State private var sort = "recent"
    @State private var live = false
    @State private var photo: PhotosPickerItem?
    @State private var response: MarketSearchResponse?
    @State private var pickingFile = false
    @State private var busy = false
    @State private var notice = ""
    @State private var error = ""

    private let markets = ["taobao", "tmall", "1688", "pinduoduo", "alibaba", "jd", "douyin", "aliexpress"]
    private let statuses = ["ready": "Бэлэн", "sold_out": "Дууссан", "bulk": "Бөөний", "stale": "Хуучирсан"]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            AdminFormTextField(placeholder: "Нэр, түлхүүр үг эсвэл холбоос", text: $query)
                .autocorrectionDisabled()
            HStack {
                Picker("Зах зээл", selection: $market) {
                    Text("Бүгд").tag("")
                    ForEach(markets, id: \.self) { Text($0.capitalized).tag($0) }
                }
                Picker("Эрэмбэ", selection: $sort) {
                    Text("Шинэчлэлт").tag("recent")
                    Text("Шинэ бараа").tag("new")
                    Text("Борлуулалт").tag("sales")
                    Text("Үнэлгээ").tag("rating")
                    Text("Өсөлт").tag("trend")
                }
                Spacer()
                PhotosPicker(selection: $photo, matching: .images) {
                    Image(systemName: photo == nil ? "photo" : "photo.fill")
                }.accessibilityLabel("Зургаар хайх")
                if photo != nil {
                    Button { photo = nil } label: { Image(systemName: "xmark.circle") }
                        .accessibilityLabel("Зургийг хасах")
                }
            }
            ToggleRow(title: "Нээлттэй сайтаас давхар хайх", isOn: $live)
            if live {
                Text("Хайлтын үгийг сонгосон сайтууд руу илгээнэ. Зургийг зөвхөн REFLEX дотор хайна.")
                    .font(.footnote).foregroundColor(.adminTextSecondary)
            }
            AdminPrimaryButton(title: "ХАЙХ", action: { Task { await search() } }, isLoading: busy, isDisabled: busy)
            Button(appState.currentUser?.role == .admin ? "Хайлтын үр дүн эсвэл нийлүүлэгчийн JSON оруулах" : "Хайлтын үр дүнгийн JSON оруулах") {
                pickingFile = true
            }
            .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.json]) { result in
                Task { await upload(result) }
            }
            if !notice.isEmpty { Text(notice).font(.footnote) }
            if !error.isEmpty { Text(error).font(.footnote).foregroundColor(.adminRed) }
            if let response { results(response) }
        }
        .disabled(busy)
    }

    @ViewBuilder
    private func results(_ response: MarketSearchResponse) -> some View {
        if response.results.isEmpty { Text("Нийлүүлэгчийн жагсаалтаас бараа олдсонгүй.").font(.footnote) }
        if response.truncated { Text("Илэрц хязгаартай. Хайлтаа нарийвчилна уу.").font(.footnote) }
        ForEach(response.results, id: \.link) { row in
            Button {
                link = row.link
            } label: {
                HStack(alignment: .top, spacing: Spacing.sm) {
                    AsyncImage(url: URL(string: row.image)) { image in
                        image.resizable().scaledToFill()
                    } placeholder: { Color.secondary.opacity(0.1) }
                    .frame(width: 58, height: 72).clipShape(RoundedRectangle(cornerRadius: 6))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(row.localized).lineLimit(2).font(.subheadline)
                        Text("\(row.market.capitalized) · \(row.seller)").lineLimit(1)
                        Text("\(row.currency) \(Double(row.priceMinor) / 100, specifier: "%.2f") · \(row.stock) ш · Мин. \(row.minimum)")
                        Text(statuses[row.status] ?? row.status)
                        if let score = row.similarity { Text("Зургийн төстэй байдал \(score)%") }
                        if row.changeMinor != 0 {
                            Text("Үнийн өөрчлөлт \(Double(row.changeMinor) / 100, specifier: "%+.2f") \(row.currency)")
                        }
                        if let change = row.salesChange { Text("Борлуулалтын өсөлт +\(change)") }
                    }.font(.reflexBody(12))
                    Spacer()
                    if row.link == link { Image(systemName: "checkmark.circle.fill") }
                }
                .multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain)
            .disabled(row.status != "ready")
            AdminHairline()
        }
        if let saved = response.savedLeads, !saved.isEmpty {
            DisclosureGroup("Хадгалсан холбоосууд · \(saved.count)") {
                Text("Үнэ, үлдэгдэл баталгаажаагүй.")
                ForEach(saved, id: \.link) { lead in
                    if let url = URL(string: lead.link) {
                        Link("\(lead.market?.capitalized ?? "") · \(lead.title)", destination: url)
                    }
                }
            }.font(.footnote)
        }
        if live && !response.publicEnabled { Text("Сайтын хайлт идэвхгүй байна.").font(.footnote) }
        ForEach(response.publicSearch, id: \.market) { source in
            DisclosureGroup("\(source.market.capitalized) · \(source.leads.count)") {
                if source.leads.isEmpty {
                    Text(sourceMessage(source.status))
                } else {
                    Text("Үнэ, үлдэгдлийг нийлүүлэгчээр баталгаажуулна уу.")
                    Button("Бүх холбоосыг хадгалах") { Task { await save(source.leads) } }
                    ForEach(source.leads, id: \.link) { lead in
                        if let url = URL(string: lead.link) { Link(lead.title, destination: url) }
                    }
                }
            }.font(.footnote)
        }
    }

    private func sourceMessage(_ status: String) -> String {
        switch status {
        case "verification_required": return "Сайт баталгаажуулалт шаардаж байна."
        case "login_required": return "Сайтад нэвтрэх шаардлагатай."
        case "browser_required": return "Хөтчийн REFLEX өргөтгөлөөр илэрцээ хадгална уу."
        case "rate_limited": return "Хайлтын хязгаарт хүрсэн. Дараа дахин оролдоно уу."
        case "configuration_required": return "Энэ захын API холболтыг тохируулаагүй байна."
        case "api_rejected", "access_denied": return "Хайлтын хүсэлтийг хүлээн авсангүй. API эрхээ шалгана уу."
        case "no_usable_links": return "Илэрцээс хадгалах боломжтой барааны холбоос олдсонгүй."
        case "invalid_response": return "Хайлтын хариуг уншиж чадсангүй."
        case "no_public_results": return "Нээлттэй илэрц алга."
        default: return "Сайтаас мэдээлэл авч чадсангүй."
        }
    }

    private func save(_ leads: [MarketSearchResponse.Lead]) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        error = ""
        notice = ""
        do {
            let counts = try await AdminService.shared.saveMarketLeads(leads)
            notice = "Хадгалсан \(counts.updated) · Алгассан \(counts.skipped)"
        } catch { self.error = error.localizedDescription }
    }

    private func search() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        error = ""
        response = nil
        do {
            var encoded: String?
            if let photo {
                guard let data = try await photo.loadTransferable(type: Data.self),
                      let image = UIImage(data: data),
                      let preview = await image.byPreparingThumbnail(ofSize: CGSize(width: 512, height: 512)),
                      let jpeg = preview.jpegData(compressionQuality: 0.8) else { throw CocoaError(.fileReadCorruptFile) }
                encoded = jpeg.base64EncodedString()
            }
            response = try await AdminService.shared.searchMarkets(query: query, market: market.isEmpty ? nil : market,
                sort: sort, image: encoded, live: live)
        } catch { self.error = error.localizedDescription }
    }

    private func upload(_ result: Result<URL, Error>) async {
        busy = true
        defer { busy = false }
        notice = ""
        error = ""
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            guard data.count <= 900_000 else { throw CocoaError(.fileReadTooLarge) }
            let counts = try await AdminService.shared.uploadMarketFeed(data)
            notice = "Шинэчилсэн \(counts.updated) · Алгассан \(counts.skipped)"
            response = nil
        } catch { self.error = error.localizedDescription }
    }
}
