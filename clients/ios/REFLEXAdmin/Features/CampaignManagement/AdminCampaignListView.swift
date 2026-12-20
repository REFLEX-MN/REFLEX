import SwiftUI
import PhotosUI
import UIKit
import REFLEXCore

struct AdminCampaignListView: View {
    @Environment(AdminAppState.self) private var appState
    @State private var store = CampaignListStore()

    @State private var showAddCampaign = false
    @State private var campaignToDelete: AdminCampaign?

    var body: some View {
        ZStack {
            Color.adminBackground
                .ignoresSafeArea()

            content
        }
        .navigationTitle("Кампейн")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                HStack(spacing: Spacing.sm) {
                    AdminEditButton()
                        .foregroundColor(.adminRed)

                    Button {
                        showAddCampaign = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.reflexBody(16, weight: .semibold))
                            .foregroundColor(.adminRed)
                    }
                }
            }
        }
        .sheet(isPresented: $showAddCampaign) {
            NavigationStack {
                AdminCampaignFormView(campaign: nil) {
                    Task { await store.reload() }
                }
            }
        }
        .task {
            await store.loadIfNeeded()
        }
        .refreshable {
            await store.reload()
        }
        .alert("Устгах уу?", isPresented: deleteAlertIsPresented) {
            Button("Болих", role: .cancel) {
                campaignToDelete = nil
            }
            Button("Устгах", role: .destructive) {
                guard let campaign = campaignToDelete else { return }
                Task { await deleteCampaign(campaign) }
                campaignToDelete = nil
            }
        } message: {
            Text(campaignToDelete.map { "\($0.title) кампейныг устгах уу?" } ?? "")
        }
        .onChange(of: store.state.errorMessage) { _, message in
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
        if store.state.isLoading {
            AdminCenteredLoadingView(title: "Кампейн ачааллаж байна...")
        } else if let message = store.state.errorMessage {
            AdminErrorStateView(
                title: "Кампейн ачаалагдсангүй",
                message: message
            ) {
                Task { await store.reload() }
            }
        } else if store.campaigns.isEmpty {
            AdminEmptyStateView(
                icon: "photo.stack",
                title: "Кампейн олдсонгүй",
                message: "Нүүр хуудасны дээд хэсгийн баннеруудыг эндээс удирдана."
            )
        } else {
            List {
                ForEach(store.campaigns) { campaign in
                    NavigationLink {
                        AdminCampaignFormView(campaign: campaign) {
                            Task { await store.reload() }
                        }
                    } label: {
                        AdminCampaignRow(campaign: campaign)
                    }
                    .listRowBackground(Color.adminBackground)
                    .listRowSeparator(.hidden)
                    .listRowInsets(
                        EdgeInsets(
                            top: Spacing.xs,
                            leading: Spacing.screenPadding,
                            bottom: Spacing.xs,
                            trailing: Spacing.screenPadding
                        )
                    )
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            campaignToDelete = campaign
                        } label: {
                            Label("Устгах", systemImage: "trash")
                        }
                    }
                }
                .onMove(perform: moveCampaigns)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    private var deleteAlertIsPresented: Binding<Bool> {
        Binding(
            get: { campaignToDelete != nil },
            set: { if !$0 { campaignToDelete = nil } }
        )
    }

    private func moveCampaigns(from source: IndexSet, to destination: Int) {
        Task {
            let didMove = await store.moveCampaigns(from: source, to: destination)
            if !didMove {
                appState.showToast("Дараалал хадгалахад алдаа гарлаа", type: .error)
            }
        }
    }

    private func deleteCampaign(_ campaign: AdminCampaign) async {
        let didDelete = await store.deleteCampaign(campaign)
        if didDelete {
            appState.showToast("Кампейн устгагдлаа", type: .success)
        } else {
            appState.showToast("Устгахад алдаа гарлаа", type: .error)
        }
    }
}

struct AdminCampaignRow: View {
    let campaign: AdminCampaign

    var body: some View {
        HStack(spacing: Spacing.md) {
            if let imageURL = campaign.imageURL {
                AsyncImage(url: URL(string: imageURL)) { image in
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } placeholder: {
                    Rectangle()
                        .fill(Color.adminHairline)
                }
                .frame(width: 80, height: 60)
                .clipShape(RoundedRectangle(cornerRadius: CornerRadius.small))
            } else {
                RoundedRectangle(cornerRadius: CornerRadius.small)
                    .fill(Color.adminSurface)
                    .frame(width: 80, height: 60)
                    .overlay {
                        Image(systemName: "photo")
                            .foregroundColor(.adminTextSecondary)
                    }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(campaign.title)
                    .font(.reflexBody(14, weight: .medium))
                    .foregroundColor(.adminTextPrimary)
                    .lineLimit(1)

                if let subtitle = campaign.subtitle {
                    Text(subtitle)
                        .font(.reflexBody(12))
                        .foregroundColor(.adminTextSecondary)
                        .lineLimit(1)
                }

                HStack(spacing: Spacing.xs) {
                    Circle()
                        .fill(campaign.isActive ? Color.adminSuccess : Color.adminTextSecondary)
                        .frame(width: 8, height: 8)

                    Text(campaign.isActive ? "Идэвхтэй" : "Идэвхгүй")
                        .font(.reflexBody(11))
                        .foregroundColor(campaign.isActive ? .adminSuccess : .adminTextSecondary)
                }
            }

            Spacer()

            Image(systemName: "line.3.horizontal")
                .font(.reflexBody(14, weight: .medium))
                .foregroundColor(.adminTextSecondary)
        }
        .padding(Spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.adminSurface)
        )
    }
}

struct AdminCampaignFormView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AdminAppState.self) private var appState

    let campaign: AdminCampaign?
    let onSave: (() -> Void)?

    @State private var store: CampaignFormStore
    @State private var selectedImageItem: PhotosPickerItem?

    init(campaign: AdminCampaign?, onSave: (() -> Void)? = nil) {
        self.campaign = campaign
        self.onSave = onSave
        _store = State(initialValue: CampaignFormStore(campaign: campaign))
    }

    private var isEditing: Bool {
        campaign != nil
    }

    var body: some View {
        @Bindable var store = store

        ZStack {
            Color.adminBackground
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: Spacing.lg) {
                    imageSection
                    infoSection
                    linkSection
                    settingsSection

                    if let errorMessage = store.errorMessage {
                        Text(errorMessage)
                            .font(.reflexBody(12))
                            .foregroundColor(.adminRed)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Button {
                        Task { await saveCampaign() }
                    } label: {
                        HStack {
                            if store.isSaving {
                                ProgressView()
                                    .tint(.white)
                            }

                            Text(isEditing ? "ХАДГАЛАХ" : "НЭМЭХ")
                                .font(.buttonText)
                                .tracking(2)
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, Spacing.md)
                        .background(
                            RoundedRectangle(cornerRadius: CornerRadius.medium)
                                .fill(store.draft.isValid ? Color.adminRed : Color.adminTextSecondary)
                        )
                    }
                    .disabled(store.isSaving)
                }
                .padding(.horizontal, Spacing.screenPadding)
                .padding(.vertical, Spacing.md)
            }
        }
        .navigationTitle(isEditing ? "Засах" : "Шинэ кампейн")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button("Болих") {
                    dismiss()
                }
                .foregroundColor(.adminTextPrimary)
            }
        }
        .task {
            await store.loadCategories()
        }
        .onChange(of: selectedImageItem) { _, newItem in
            Task { await store.loadSelectedImage(newItem) }
        }
    }

    private var imageSection: some View {
        let selectedImageData = store.draft.selectedImageData
        let existingImageURL = store.draft.existingImageURL

        return VStack(alignment: .leading, spacing: Spacing.sm) {
            AdminSectionLabel(title: "ЗУРАГ")

            PhotosPicker(selection: $selectedImageItem, matching: .images) {
                ZStack {
                    if let imageData = selectedImageData,
                       let uiImage = UIImage(data: imageData) {
                        Image(uiImage: uiImage)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(height: 180)
                            .clipShape(RoundedRectangle(cornerRadius: CornerRadius.medium))
                    } else if let existingURL = existingImageURL {
                        AsyncImage(url: URL(string: existingURL)) { image in
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                        } placeholder: {
                            ProgressView()
                        }
                        .frame(height: 180)
                        .clipShape(RoundedRectangle(cornerRadius: CornerRadius.medium))
                    } else {
                        RoundedRectangle(cornerRadius: CornerRadius.medium)
                            .fill(Color.adminSurface)
                            .frame(height: 180)
                            .overlay {
                                VStack(spacing: Spacing.sm) {
                                    Image(systemName: "photo.badge.plus")
                                        .font(.reflexDisplay(40, weight: .light))
                                        .foregroundColor(.adminTextSecondary)

                                    Text("Баннер зураг нэмэх")
                                        .font(.reflexBody(14))
                                        .foregroundColor(.adminTextSecondary)
                                }
                            }
                    }
                }
            }

            if !(selectedImageData != nil || !(existingImageURL ?? "").isEmpty) {
                Text("Баннер зураг шаардлагатай")
                    .font(.reflexBody(12))
                    .foregroundColor(.adminRed)
            }
        }
    }

    private var infoSection: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            AdminSectionLabel(title: "МЭДЭЭЛЭЛ")

            AdminFormTextField(
                placeholder: "Гарчиг",
                text: binding(\.title),
                icon: "textformat"
            )

            AdminFormTextField(
                placeholder: "Дэд гарчиг",
                text: binding(\.subtitle),
                icon: "text.alignleft"
            )

            AdminFormTextField(
                placeholder: "Товчлуурын текст (жишээ: ҮЗЭХ)",
                text: binding(\.ctaText),
                icon: "hand.tap"
            )
        }
    }

    private var linkSection: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            AdminSectionLabel(title: "ХОЛБООС")

            VStack(spacing: Spacing.xs) {
                ForEach(
                    [CampaignLinkType.none, .category, .collection, .product, .external],
                    id: \.self
                ) { type in
                    Button {
                        store.draft.linkType = type
                        if type == .none {
                            store.draft.linkId = ""
                            store.draft.externalURL = ""
                        } else if type != .external {
                            store.draft.externalURL = ""
                        }
                    } label: {
                        HStack {
                            Text(linkTypeName(type))
                                .font(.reflexBody(14, weight: store.draft.linkType == type ? .semibold : .regular))
                                .foregroundColor(.adminTextPrimary)

                            Spacer()

                            if store.draft.linkType == type {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.adminRed)
                            }
                        }
                        .padding(.horizontal, Spacing.md)
                        .padding(.vertical, Spacing.sm)
                        .background(
                            RoundedRectangle(cornerRadius: CornerRadius.small)
                                .fill(store.draft.linkType == type ? Color.adminRed.opacity(0.1) : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(Spacing.xs)
            .background(
                RoundedRectangle(cornerRadius: CornerRadius.medium)
                    .fill(Color.adminSurface)
            )

            if (store.draft.linkType == .category || store.draft.linkType == .collection) && !store.categories.isEmpty {
                Picker("Ангилал", selection: binding(\.linkId)) {
                    Text("Сонгох").tag("")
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

            if store.draft.linkType == .product {
                AdminFormTextField(
                    placeholder: "Бүтээгдэхүүний ID",
                    text: binding(\.linkId),
                    icon: "tag"
                )
            }

            if store.draft.linkType == .external {
                AdminFormTextField(
                    placeholder: "https://example.com",
                    text: binding(\.externalURL),
                    icon: "link",
                    keyboardType: .URL
                )
            }

            if let categoryError = store.categoriesState.errorMessage,
               store.draft.linkType == .category || store.draft.linkType == .collection {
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

    private var settingsSection: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            AdminSectionLabel(title: "ТОХИРГОО")

            ToggleRow(title: "Идэвхтэй", isOn: binding(\.isActive))
                .background(
                    RoundedRectangle(cornerRadius: CornerRadius.medium)
                        .fill(Color.adminSurface)
                )
        }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<CampaignDraft, Value>) -> Binding<Value> {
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

    private func linkTypeName(_ type: CampaignLinkType) -> String {
        switch type {
        case .none: return "Холбоосгүй"
        case .category: return "Ангилал руу"
        case .product: return "Бүтээгдэхүүн рүү"
        case .collection: return "Цуглуулга руу"
        case .external: return "Гадаад холбоос"
        }
    }

    private func saveCampaign() async {
        let didSave = await store.save(campaign: campaign)
        if didSave {
            appState.showToast(isEditing ? "Кампейн шинэчлэгдлээ" : "Кампейн нэмэгдлээ", type: .success)
            onSave?()
            dismiss()
        } else if let errorMessage = store.errorMessage {
            appState.showToast(errorMessage, type: .error)
        }
    }
}

#Preview {
    NavigationStack {
        AdminCampaignListView()
            .environment(AdminAppState())
    }
}
