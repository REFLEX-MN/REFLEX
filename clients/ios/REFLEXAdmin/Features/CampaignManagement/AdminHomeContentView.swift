import SwiftUI
import REFLEXCore

struct AdminHomeContentView: View {
    @Environment(AdminAppState.self) private var appState
    @State private var store = HomeContentStore()

    @State private var showAddCampaign = false

    var body: some View {
        @Bindable var store = store

        ZStack {
            Color.adminBackground
                .ignoresSafeArea()

            content
        }
        .navigationTitle("Нүүрний хэсгүүд")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await store.loadIfNeeded()
        }
        .sheet(isPresented: $showAddCampaign) {
            NavigationStack {
                AdminCampaignFormView(campaign: nil) {
                    Task { await store.reload() }
                }
            }
        }
        .onChange(of: store.loadState.errorMessage) { _, message in
            guard let message else { return }
            appState.showToast(message, type: .error)
        }
        .onChange(of: store.reloadErrorMessage) { _, message in
            guard let message else { return }
            appState.showToast(message, type: .error)
        }
    }

    @ViewBuilder
    private var content: some View {
        if store.loadState.isLoading {
            AdminCenteredLoadingView(title: "Нүүр контент ачааллаж байна...")
        } else if let message = store.loadState.errorMessage {
            AdminErrorStateView(
                title: "Нүүр контент ачаалагдсангүй",
                message: message
            ) {
                Task { await store.reload() }
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.lg) {
                    heroSection
                    visibilitySection
                    sectionsSection
                    Divider().padding(.vertical, Spacing.sm)
                    featuredSection
                    saveButton
                }
                .padding(.horizontal, Spacing.screenPadding)
                .padding(.vertical, Spacing.md)
            }
        }
    }

    private var heroSection: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Text("Нүүрний баннерууд")
                .font(.reflexBody(20, weight: .semibold))
                .foregroundColor(.adminTextPrimary)

            ForEach(Array(store.campaigns.enumerated()), id: \.element.id) { index, campaign in
                VStack(spacing: Spacing.sm) {
                    NavigationLink {
                        AdminCampaignFormView(campaign: campaign) {
                            Task { await store.reload() }
                        }
                    } label: {
                        AdminCampaignRow(campaign: campaign)
                    }
                    .buttonStyle(.plain)

                    HStack(spacing: Spacing.sm) {
                        Button("↑ Дээш") {
                            Task { await moveCampaign(from: index, direction: -1) }
                        }
                        .disabled(index == 0 || store.isSaving)

                        Button("↓ Доош") {
                            Task { await moveCampaign(from: index, direction: 1) }
                        }
                        .disabled(index == store.campaigns.count - 1 || store.isSaving)
                    }
                    .font(.reflexBody(13, weight: .medium))
                    .foregroundColor(.adminRed)
                }
            }

            Button {
                showAddCampaign = true
            } label: {
                Text("Баннер нэмэх")
                    .font(.reflexBody(14, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Spacing.md)
                    .background(
                        RoundedRectangle(cornerRadius: CornerRadius.medium)
                            .fill(Color.adminRed)
                    )
            }
        }
    }

    private var featuredSection: some View {
        @Bindable var store = store

        return VStack(alignment: .leading, spacing: Spacing.md) {
            Text("Онцлох хэсэг")
                .font(.reflexBody(20, weight: .semibold))
                .foregroundColor(.adminTextPrimary)

            AdminFormTextField(
                placeholder: "Онцлох хэсгийн гарчиг",
                text: $store.draft.featuredHeader,
                icon: "textformat"
            )

            Picker("Онцлох хэсгийн холбоос", selection: $store.draft.featuredLinkMode) {
                Text("Баннертай ижил").tag(FeaturedLinkMode.sameAsHero)
                Text("Өөр холбоос/ангилал").tag(FeaturedLinkMode.custom)
            }
            .pickerStyle(.segmented)

            Text(store.draft.featuredLinkMode == .sameAsHero
                ? "Баннертай ижил: Онцлох хэсгийн “Бүгдийг үзэх” нь сонгосон баннерын (эсвэл эхний баннерын) ангилал руу орно."
                : "Өөр холбоос: Онцлох хэсгийн “Бүгдийг үзэх” нь таны сонгосон ангилал руу орно.")
                .font(.reflexBody(12))
                .foregroundColor(.adminTextSecondary)

            if store.draft.featuredLinkMode == .sameAsHero {
                Picker("Баннер сонгох", selection: $store.draft.featuredHeroCampaignId) {
                    Text("Эхний баннер").tag("")
                    ForEach(store.campaigns) { campaign in
                        Text(campaign.title).tag(campaign.id)
                    }
                }
                .pickerStyle(.menu)
                .padding(Spacing.sm)
                .background(
                    RoundedRectangle(cornerRadius: CornerRadius.medium)
                        .fill(Color.adminSurface)
                )
            } else {
                Picker("Онцлох ангилал", selection: $store.draft.featuredCustomCategoryId) {
                    Text("Бүгд").tag(REFLEXCore.Category.allId)
                    ForEach(store.categories) { category in
                        Text(category.name).tag(category.id)
                    }
                }
                .pickerStyle(.menu)
                .padding(Spacing.sm)
                .background(
                    RoundedRectangle(cornerRadius: CornerRadius.medium)
                        .fill(Color.adminSurface)
                )
            }

            AdminSearchField(title: "Онцлох бараа хайх", text: $store.productSearch)

            VStack(alignment: .leading, spacing: Spacing.sm) {
                Text("Сонгосон онцлох бараа")
                    .font(.reflexBody(13, weight: .medium))
                    .foregroundColor(.adminTextSecondary)

                if store.draft.featuredProductIds.isEmpty {
                    Text("Одоогоор сонголт алга. Онцлох гэж тэмдэглэсэн бараа харагдана.")
                        .font(.reflexBody(13))
                        .foregroundColor(.adminTextSecondary)
                } else {
                    ForEach(Array(store.draft.featuredProductIds.enumerated()), id: \.element) { index, productId in
                        let product = store.products.first { $0.id == productId }

                        HStack(spacing: Spacing.sm) {
                            Text("\(index + 1). \(product?.name ?? productId)")
                                .font(.reflexBody(13))
                                .foregroundColor(.adminTextPrimary)
                                .lineLimit(2)

                            Spacer()

                            Button("↑") {
                                store.moveFeaturedProduct(from: index, direction: -1)
                            }
                            .disabled(index == 0 || store.isSaving)

                            Button("↓") {
                                store.moveFeaturedProduct(from: index, direction: 1)
                            }
                            .disabled(index == store.draft.featuredProductIds.count - 1 || store.isSaving)

                            Button("✕") {
                                store.removeFeaturedProduct(productId)
                            }
                            .disabled(store.isSaving)
                        }
                    }
                }
            }
            .padding(Spacing.md)
            .background(
                RoundedRectangle(cornerRadius: CornerRadius.medium)
                    .fill(Color.adminSurface)
            )

            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Бүтээгдэхүүнээс нэмэх")
                    .font(.reflexBody(13, weight: .medium))
                    .foregroundColor(.adminTextSecondary)

                ForEach(store.filteredProducts, id: \.id) { product in
                    let isSelected = store.draft.featuredProductIds.contains(product.id)

                    Button {
                        store.toggleFeaturedProduct(product.id)
                    } label: {
                        HStack {
                            Text(product.name)
                                .font(.reflexBody(13))
                                .foregroundColor(.adminTextPrimary)

                            Spacer()

                            if isSelected {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.adminRed)
                            }
                        }
                        .padding(.vertical, Spacing.xs)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(Spacing.md)
            .background(
                RoundedRectangle(cornerRadius: CornerRadius.medium)
                    .fill(Color.adminSurface)
            )
        }
    }

    private var visibilitySection: some View {
        @Bindable var store = store

        return VStack(alignment: .leading, spacing: Spacing.md) {
            Text("Харагдах хэсгүүд")
                .font(.reflexBody(20, weight: .semibold))
                .foregroundColor(.adminTextPrimary)

            VStack(spacing: Spacing.sm) {
                Toggle("Онцлох хэсэг", isOn: $store.draft.showFeaturedSection)
                Toggle("Сүүлд үзсэн", isOn: $store.draft.showRecentlyViewedSection)
                Toggle("Шинэ нэмэгдсэн", isOn: $store.draft.showNewArrivalsSection)
                Toggle("Хямдрал", isOn: $store.draft.showSaleSection)
            }
            .font(.reflexBody(14, weight: .medium))
            .tint(.adminRed)
            .padding(Spacing.md)
            .background(
                RoundedRectangle(cornerRadius: CornerRadius.medium)
                    .fill(Color.adminSurface)
            )
        }
    }

    private var sectionsSection: some View {
        @Bindable var store = store

        return VStack(alignment: .leading, spacing: Spacing.md) {
            Text("Нүүр хэсгүүд")
                .font(.reflexBody(20, weight: .semibold))
                .foregroundColor(.adminTextPrimary)

            Text("Нүүр хуудасны хэсгүүдийн гарчиг, дараалал, харагдах байдал, “Бүгдийг үзэх” холбоосыг эндээс удирдана.")
                .font(.reflexBody(13))
                .foregroundColor(.adminTextSecondary)

            if store.draft.homeSections.isEmpty {
                Text("Хэсгүүд ачаалагдсангүй. Дахин ачаалаад үзнэ үү.")
                    .font(.reflexBody(13))
                    .foregroundColor(.adminTextSecondary)
                    .padding(Spacing.md)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: CornerRadius.medium)
                            .fill(Color.adminSurface)
                    )
            } else {
                ForEach(store.draft.homeSections.indices, id: \.self) { index in
                    sectionEditor(index: index)
                }
            }
        }
    }

    private func sectionEditor(index: Int) -> some View {
        @Bindable var store = store
        let section = store.draft.homeSections[index]

        return VStack(alignment: .leading, spacing: Spacing.sm) {
            Toggle(isOn: $store.draft.homeSections[index].isVisible) {
                Text("\(index + 1). \(section.title)")
                    .font(.reflexBody(14, weight: .semibold))
                    .foregroundColor(.adminTextPrimary)
            }
            .tint(.adminRed)

            AdminFormTextField(
                placeholder: "Хэсгийн гарчиг",
                text: $store.draft.homeSections[index].title,
                icon: "textformat"
            )

            Picker("Харагдах байдал", selection: $store.draft.homeSections[index].layout) {
                Text("Хэвтээ").tag(HomeSectionLayout.horizontal)
                Text("4 бараа").tag(HomeSectionLayout.showcase)
            }
            .pickerStyle(.segmented)

            Picker("Бүгдийг үзэх", selection: $store.draft.homeSections[index].linkMode) {
                Text("Бүгд").tag(HomeSectionLinkMode.all)
                Text("Ангилал").tag(HomeSectionLinkMode.category)
                Text("Шинэ").tag(HomeSectionLinkMode.newArrivals)
                Text("Хямдрал").tag(HomeSectionLinkMode.sale)
                Text("Нуух").tag(HomeSectionLinkMode.none)
            }
            .pickerStyle(.menu)

            if store.draft.homeSections[index].linkMode == .category {
                Picker("Ангилал", selection: Binding(
                    get: { store.draft.homeSections[index].linkCategoryId ?? store.draft.homeSections[index].categoryId ?? REFLEXCore.Category.allId },
                    set: { store.draft.homeSections[index].linkCategoryId = $0 }
                )) {
                    Text("Бүгд").tag(REFLEXCore.Category.allId)
                    ForEach(store.categories) { category in
                        Text(category.name).tag(category.id)
                    }
                }
                .pickerStyle(.menu)
            }

            HStack(spacing: Spacing.sm) {
                Button("↑ Дээш") {
                    store.moveHomeSection(from: index, direction: -1)
                }
                .disabled(index == 0 || store.isSaving)

                Button("↓ Доош") {
                    store.moveHomeSection(from: index, direction: 1)
                }
                .disabled(index == store.draft.homeSections.count - 1 || store.isSaving)
            }
            .font(.reflexBody(13, weight: .medium))
            .foregroundColor(.adminRed)
        }
        .padding(Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.adminSurface)
        )
    }

    private var saveButton: some View {
        Button {
            Task { await saveSettings() }
        } label: {
            HStack {
                if store.isSaving {
                    ProgressView()
                        .tint(.white)
                }

                Text("НҮҮР ТОХИРГОО ХАДГАЛАХ")
                    .font(.buttonText)
                    .tracking(1)
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Spacing.md)
            .background(
                RoundedRectangle(cornerRadius: CornerRadius.medium)
                    .fill(Color.adminRed)
            )
        }
        .disabled(store.isSaving)
    }

    private func moveCampaign(from index: Int, direction: Int) async {
        let didMove = await store.moveCampaign(from: index, direction: direction)
        if !didMove {
            appState.showToast(store.errorMessage ?? "Баннерын дараалал хадгалахад алдаа гарлаа", type: .error)
        }
    }

    private func saveSettings() async {
        let didSave = await store.save()
        if didSave {
            appState.showToast("Нүүр тохиргоо хадгалагдлаа", type: .success)
        } else {
            appState.showToast(store.errorMessage ?? "Нүүр тохиргоо хадгалахад алдаа гарлаа", type: .error)
        }
    }
}
