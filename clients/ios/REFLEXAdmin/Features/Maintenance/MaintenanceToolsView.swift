import Observation
import SwiftUI
import REFLEXCore

@MainActor
@Observable
final class MaintenanceToolsStore {
    enum Action: String {
        case reindexSearch
        case syncDeliveryMetadata
        case reconcilePayments
        case syncSalesSheet
    }

    private let maintenanceService: AdminMaintenanceServicing

    var runningAction: Action?

    enum MaintenanceActionError: LocalizedError {
        case alreadyRunning

        var errorDescription: String? {
            "Өмнөх үйлдэл дуусаагүй байна"
        }
    }

    init(maintenanceService: AdminMaintenanceServicing? = nil) {
        self.maintenanceService = maintenanceService ?? LiveAdminMaintenanceService()
    }

    func isRunning(_ action: Action) -> Bool {
        runningAction == action
    }

    var isBusy: Bool {
        runningAction != nil
    }

    func run(_ action: Action) async throws -> String {
        guard runningAction == nil else {
            throw MaintenanceActionError.alreadyRunning
        }

        runningAction = action
        defer { runningAction = nil }

        switch action {
        case .reindexSearch:
            let result = try await maintenanceService.reindexSearch()
            return "\(result.indexed) бүтээгдэхүүнийг хайлтад дахин индексэллээ"
        case .syncDeliveryMetadata:
            let result = try await maintenanceService.syncDeliveryMetadata()
            return "\(result.districtsSynced) дүүрэг, \(result.khoroosSynced) хороог шинэчиллээ"
        case .reconcilePayments:
            let result = try await maintenanceService.reconcilePayments()
            return "\(result.checked) төлбөр шалгаж, \(result.finalized) захиалгыг шинэчиллээ"
        case .syncSalesSheet:
            let result = try await maintenanceService.syncSalesSheet()
            return "Sheet шинэчлэгдлээ: \(result.saleRows) борлуулалт, \(result.stockRows) үлдэгдлийн мөр"
        }
    }
}

@MainActor
@Observable
final class DuplicateProductsStore {
    private let maintenanceService: AdminMaintenanceServicing
    private var hasLoaded = false

    var state: LoadState<DuplicateProductReport> = .idle
    var selectedProductIDs: Set<String> = []
    var deleteStorageObjects = false
    var isDeleting = false

    init(maintenanceService: AdminMaintenanceServicing? = nil) {
        self.maintenanceService = maintenanceService ?? LiveAdminMaintenanceService()
    }

    var report: DuplicateProductReport? {
        state.value
    }

    var selectedCount: Int {
        selectedProductIDs.count
    }

    var duplicateGroupCount: Int {
        report?.duplicateGroups.count ?? 0
    }

    var duplicateCandidateCount: Int {
        report?.duplicateGroups.reduce(0) { $0 + $1.products.count } ?? 0
    }

    func loadIfNeeded() async {
        guard !hasLoaded else { return }
        hasLoaded = true
        await reload()
    }

    func reload() async {
        state = .loading
        do {
            let report = try await maintenanceService.fetchDuplicateProductReport()
            state = .loaded(report)
            // Never pick products for the admin: keep only choices they made
            // that still exist in the fresh report.
            let reportIDs = Set(report.duplicateGroups.flatMap { $0.products.map(\.id) })
            selectedProductIDs.formIntersection(reportIDs)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// Explicit admin action: selects every product except the oldest in
    /// each group.
    func applySuggestedSelection() {
        guard let report else {
            selectedProductIDs = []
            return
        }
        selectedProductIDs = Set(
            report.duplicateGroups.flatMap { group in
                group.products.dropFirst().map(\.id)
            }
        )
    }

    func clearSelection() {
        selectedProductIDs.removeAll()
    }

    func toggleSelection(for productID: String) {
        if selectedProductIDs.contains(productID) {
            selectedProductIDs.remove(productID)
        } else {
            selectedProductIDs.insert(productID)
        }
    }

    func deleteSelected() async throws -> DeleteDuplicateProductsResult {
        guard !selectedProductIDs.isEmpty else {
            return DeleteDuplicateProductsResult(deleted: 0, storageObjectsDeleted: 0)
        }

        isDeleting = true
        defer { isDeleting = false }

        let result = try await maintenanceService.deleteDuplicateProducts(
            productIDs: Array(selectedProductIDs).sorted(),
            deleteStorageObjects: deleteStorageObjects
        )
        await reload()
        return result
    }
}

struct MaintenanceToolsPanelView: View {
    @Environment(AdminAppState.self) private var appState
    @State private var store = MaintenanceToolsStore()

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Text("ЗАСВАРЫН ХЭРЭГСЛҮҮД")
                .font(.reflexBody(12, weight: .medium))
                .foregroundColor(.adminTextSecondary)
                .tracking(2)

            MaintenanceActionButton(
                icon: "magnifyingglass.circle",
                title: "Хайлт дахин индекслэх",
                subtitle: "Algolia дээрх идэвхтэй бүтээгдэхүүнүүдийг шинэчилнэ.",
                isLoading: store.isRunning(.reindexSearch),
                isDisabled: store.isBusy
            ) {
                run(.reindexSearch)
            }

            MaintenanceActionButton(
                icon: "map.circle",
                title: "Хүргэлтийн мэдээлэл шинэчлэх",
                subtitle: "Boxfox дүүрэг, хороо мэдээллийг дахин татна.",
                isLoading: store.isRunning(.syncDeliveryMetadata),
                isDisabled: store.isBusy
            ) {
                run(.syncDeliveryMetadata)
            }

            MaintenanceActionButton(
                icon: "creditcard.circle",
                title: "Төлбөр тулгах",
                subtitle: "QPay дээр хүлээгдэж буй захиалгуудыг шалгана.",
                isLoading: store.isRunning(.reconcilePayments),
                isDisabled: store.isBusy
            ) {
                run(.reconcilePayments)
            }

            MaintenanceActionButton(
                icon: "tablecells",
                title: "Google Sheet шинэчлэх",
                subtitle: "Борлуулалт, үлдэгдлийг Sheet рүү одоо бичнэ. Шөнө бүр өөрөө шинэчлэгддэг.",
                isLoading: store.isRunning(.syncSalesSheet),
                isDisabled: store.isBusy
            ) {
                run(.syncSalesSheet)
            }

            NavigationLink(destination: DuplicateProductManagerView()) {
                HStack(spacing: Spacing.md) {
                    Image(systemName: "square.on.square.badge.person.crop")
                        .font(.reflexBody(18, weight: .medium))
                        .foregroundColor(.adminRed)
                        .frame(width: 28)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Давхардсан бүтээгдэхүүн")
                            .font(.reflexBody(14, weight: .medium))
                            .foregroundColor(.adminTextPrimary)

                        Text("Ижил нэртэй бараануудыг шалгаж, цэвэрлэх самбар.")
                            .font(.reflexBody(12))
                            .foregroundColor(.adminTextSecondary)
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.reflexBody(12, weight: .medium))
                        .foregroundColor(.adminTextSecondary)
                }
                .padding(Spacing.md)
                .background(
                    RoundedRectangle(cornerRadius: CornerRadius.medium)
                        .fill(Color.adminBackground)
                )
            }
            .buttonStyle(.plain)
        }
        .padding(Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.adminSurface)
        )
    }

    private func run(_ action: MaintenanceToolsStore.Action) {
        Task {
            do {
                let message = try await store.run(action)
                appState.showToast(message, type: .success)
            } catch {
                appState.showToast(error.localizedDescription, type: .error)
            }
        }
    }
}

private struct MaintenanceActionButton: View {
    let icon: String
    let title: String
    let subtitle: String
    let isLoading: Bool
    let isDisabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.md) {
                Image(systemName: icon)
                    .font(.reflexBody(18, weight: .medium))
                    .foregroundColor(.adminRed)
                    .frame(width: 28)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.reflexBody(14, weight: .medium))
                        .foregroundColor(.adminTextPrimary)

                    Text(subtitle)
                        .font(.reflexBody(12))
                        .foregroundColor(.adminTextSecondary)
                        .multilineTextAlignment(.leading)
                }

                Spacer()

                if isLoading {
                    ProgressView()
                        .tint(.adminRed)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.reflexBody(12, weight: .medium))
                        .foregroundColor(.adminTextSecondary)
                }
            }
            .padding(Spacing.md)
            .background(
                RoundedRectangle(cornerRadius: CornerRadius.medium)
                    .fill(Color.adminBackground)
            )
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
    }
}

struct DuplicateProductManagerView: View {
    @Environment(AdminAppState.self) private var appState
    @State private var store = DuplicateProductsStore()
    @State private var showDeleteConfirmation = false

    private var canDeleteDuplicates: Bool {
        appState.currentUser?.role == .admin
    }

    var body: some View {
        Group {
            if store.state.isLoading {
                AdminCenteredLoadingView(title: "Давхардсан бүтээгдэхүүн шалгаж байна...")
            } else if let message = store.state.errorMessage {
                AdminErrorStateView(title: "Мэдээлэл ачаалагдсангүй", message: message) {
                    Task { await store.reload() }
                }
            } else {
                ScrollView {
                    VStack(spacing: Spacing.md) {
                        HStack(spacing: Spacing.sm) {
                            AdminMiniStatCard(title: "Нийт бараа", value: "\(store.report?.totalProducts ?? 0)")
                            AdminMiniStatCard(title: "Давхардсан бүлэг", value: "\(store.duplicateGroupCount)")
                            AdminMiniStatCard(title: "Сонгосон", value: "\(store.selectedCount)")
                        }

                        duplicateToolbar

                        if let report = store.report, report.duplicateGroups.isEmpty {
                            AdminEmptyStateView(
                                icon: "checkmark.seal",
                                title: "Давхардсан бүтээгдэхүүн олдсонгүй",
                                message: "Одоогоор ижил нэртэй давхардсан бараа бүртгэгдээгүй байна."
                            )
                            .frame(minHeight: 220)
                        } else {
                            VStack(spacing: Spacing.md) {
                                ForEach(store.report?.duplicateGroups ?? [], id: \.key) { group in
                                    DuplicateProductGroupCard(
                                        group: group,
                                        selectedProductIDs: store.selectedProductIDs
                                    ) { productID in
                                        store.toggleSelection(for: productID)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, Spacing.screenPadding)
                    .padding(.vertical, Spacing.md)
                }
                .refreshable {
                    await store.reload()
                }
            }
        }
        .navigationTitle("Давхардсан бараа")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    Task { await store.reload() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .foregroundColor(.adminRed)
                }
            }
        }
        .task {
            await store.loadIfNeeded()
        }
        .alert("Сонгосон бүтээгдэхүүнүүдийг устгах уу?", isPresented: $showDeleteConfirmation) {
            Button("Болих", role: .cancel) {}
            Button("Устгах", role: .destructive) {
                Task { await deleteSelectedProducts() }
            }
        } message: {
            Text("Энэ үйлдэл буцаагдахгүй. \(store.selectedCount) бүтээгдэхүүн устгагдана.")
        }
    }

    private var duplicateToolbar: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Text(store.report.map { "Тайлан: \($0.generatedAt.formatted(date: .abbreviated, time: .shortened))" } ?? "")
                .font(.reflexBody(11))
                .foregroundColor(.adminTextSecondary)

            Toggle("Зургийг нь хамт устгах", isOn: $store.deleteStorageObjects)
                .font(.reflexBody(13))
                .foregroundColor(.adminTextPrimary)
                .tint(.adminRed)

            HStack(spacing: Spacing.sm) {
                Button("Санал болгосон сонголт") {
                    store.applySuggestedSelection()
                }
                .font(.reflexBody(12, weight: .medium))
                .foregroundColor(.adminRed)

                Spacer()

                Button("Цэвэрлэх") {
                    store.clearSelection()
                }
                .font(.reflexBody(12, weight: .medium))
                .foregroundColor(.adminTextSecondary)
            }

            if !canDeleteDuplicates {
                Text("Давхардсан бараа устгах эрх зөвхөн админ хэрэглэгчид нээлттэй.")
                    .font(.reflexBody(12))
                    .foregroundColor(.adminAmber)
            }

            AdminPrimaryButton(
                title: store.isDeleting ? "Устгаж байна..." : "Сонгосныг устгах",
                action: { showDeleteConfirmation = true },
                isLoading: store.isDeleting,
                isDisabled: store.selectedCount == 0 || !canDeleteDuplicates
            )
        }
        .padding(Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.adminSurface)
        )
    }

    private func deleteSelectedProducts() async {
        do {
            let result = try await store.deleteSelected()
            appState.showToast(
                "\(result.deleted) бүтээгдэхүүн устгалаа, \(result.storageObjectsDeleted) зураг файл цэвэрлэлээ",
                type: .success
            )
        } catch {
            appState.showToast(error.localizedDescription, type: .error)
        }
    }
}

private struct DuplicateProductGroupCard: View {
    let group: DuplicateProductGroup
    let selectedProductIDs: Set<String>
    let onToggleSelection: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(group.products.first?.name ?? group.key)
                        .font(.reflexBody(15, weight: .semibold))
                        .foregroundColor(.adminTextPrimary)

                    Text("\(group.products.count) хувилбар • бүлэг: \(group.key)")
                        .font(.reflexBody(11))
                        .foregroundColor(.adminTextSecondary)
                }

                Spacer()
            }

            ForEach(Array(group.products.enumerated()), id: \.element.id) { index, product in
                Button {
                    onToggleSelection(product.id)
                } label: {
                    HStack(spacing: Spacing.sm) {
                        Group {
                            if selectedProductIDs.contains(product.id) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.adminRed)
                            } else {
                                Image(systemName: "circle")
                                    .foregroundColor(.adminTextSecondary)
                            }
                        }
                        .font(.reflexBody(18, weight: .medium))

                        if let imageURL = product.primaryImageURL, let url = URL(string: imageURL) {
                            AsyncImage(url: url) { image in
                                image
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                            } placeholder: {
                                Color.adminBackground
                            }
                            .frame(width: 44, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: CornerRadius.small))
                        } else {
                            RoundedRectangle(cornerRadius: CornerRadius.small)
                                .fill(Color.adminBackground)
                                .frame(width: 44, height: 56)
                                .overlay {
                                    Image(systemName: "photo")
                                        .foregroundColor(.adminTextSecondary)
                                }
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: Spacing.xs) {
                                Text(product.name)
                                    .font(.reflexBody(13, weight: .medium))
                                    .foregroundColor(.adminTextPrimary)
                                    .lineLimit(1)

                                if index == 0 && !selectedProductIDs.contains(product.id) {
                                    AdminTagBadge(text: "Хадгал", color: .adminSuccess)
                                }
                            }

                            Text(product.id)
                                .font(.reflexBody(11))
                                .foregroundColor(.adminTextSecondary)

                            Text(product.createdAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.reflexBody(11))
                                .foregroundColor(.adminTextSecondary)
                        }

                        Spacer()
                    }
                    .padding(.vertical, Spacing.xxs)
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
