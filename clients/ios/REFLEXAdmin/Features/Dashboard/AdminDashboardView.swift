import SwiftUI
import REFLEXCore
import Observation

struct AdminDashboardView: View {
    @Environment(AdminAppState.self) private var appState
    @State private var store = DashboardStore()
    @State private var seedStore = AdminSeedOperationStore()
    @State private var showSeedSheet = false

    var body: some View {
        Group {
            if store.state.isLoading {
                AdminCenteredLoadingView(title: "Хяналтын самбар ачааллаж байна...")
                    .padding(.vertical, Spacing.xl)
            } else if let loadError = store.state.errorMessage {
                AdminErrorStateView(
                    title: "Хяналтын самбар ачаалагдсангүй",
                    message: loadError
                ) {
                    Task { await store.reload() }
                }
            } else {
                ScrollView {
                    VStack(spacing: Spacing.md) {
                        StatsGrid(stats: store.adminStats)
                            .padding(.horizontal, Spacing.screenPadding)

                        AdminWorkspaceShortcutsCard()
                            .padding(.horizontal, Spacing.screenPadding)

                        if let overview = store.snapshot?.overview {
                            RevenueSummaryCard(overview: overview)
                                .padding(.horizontal, Spacing.screenPadding)

                            if let market = overview.marketInsights {
                                MarketInsightsCard(insights: market)
                                    .padding(.horizontal, Spacing.screenPadding)
                            }

                            DashboardStatusSectionCard(title: "ЗАХИАЛГЫН ТӨЛӨВ", rows: overview.orderStatusRows)
                                .padding(.horizontal, Spacing.screenPadding)

                            DashboardStatusSectionCard(title: "ТӨЛБӨР", rows: overview.paymentStatusRows)
                                .padding(.horizontal, Spacing.screenPadding)

                            DashboardStatusSectionCard(title: "ХҮРГЭЛТ", rows: overview.deliveryStatusRows)
                                .padding(.horizontal, Spacing.screenPadding)

                            CatalogHealthCard(overview: overview)
                                .padding(.horizontal, Spacing.screenPadding)

                            if let insights = overview.productInsights {
                                ProductInsightsSection(insights: insights)
                                    .padding(.horizontal, Spacing.screenPadding)
                            }

                            FeedbackOverviewCard(overview: overview)
                                .padding(.horizontal, Spacing.screenPadding)
                        }

                        MaintenanceToolsPanelView()
                            .padding(.horizontal, Spacing.screenPadding)

                        if appState.currentUser?.role == .admin {
                            AdminSensitiveOperationsCard {
                                showSeedSheet = true
                            }
                            .padding(.horizontal, Spacing.screenPadding)
                        }
                    }
                    .padding(.vertical, Spacing.md)
                }
                .refreshable {
                    await store.reload()
                }
                .sheet(isPresented: $showSeedSheet) {
                    NavigationStack {
                        AdminSeedOperationsView(store: seedStore)
                    }
                    .presentationDetents([.large])
                }
            }
        }
        .navigationTitle("Хяналт")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await store.loadIfNeeded()
        }
        .onChange(of: store.reloadErrorMessage) { _, message in
            guard let message else { return }
            appState.showToast(message, type: .error)
        }
    }
}

#Preview {
    ScrollView {
        AdminDashboardView()
            .padding(.vertical)
    }
    .background(Color.adminBackground)
    .environment(AdminAppState())
}

@MainActor
@Observable
final class AdminSeedOperationStore {
    private let operationsService: AdminOperationsServicing

    let confirmationPhrase = "APPLY SEED"
    var manifestJSON = """
{
  "categories": [],
  "products": [],
  "campaigns": [],
  "bootstrapAdmins": []
}
"""
    var confirmationText = ""
    var isSubmitting = false
    var errorMessage: String?
    var lastResult: AdminSeedJobResult?

    init(operationsService: AdminOperationsServicing? = nil) {
        self.operationsService = operationsService ?? LiveAdminOperationsService()
    }

    var canSubmit: Bool {
        !manifestJSON.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        confirmationText.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == confirmationPhrase &&
        !isSubmitting
    }

    @discardableResult
    func applySeed() async -> Bool {
        guard canSubmit else {
            errorMessage = "JSON болон баталгаажуулах үгээ шалгана уу"
            return false
        }

        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }

        do {
            lastResult = try await operationsService.applySeedManifest(json: manifestJSON)
            confirmationText = ""
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}

private struct AdminSensitiveOperationsCard: View {
    let onOpenSeed: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack(spacing: Spacing.sm) {
                Image(systemName: "exclamationmark.shield")
                    .font(.reflexBody(18, weight: .semibold))
                    .foregroundColor(.adminAmber)
                Text("Эрсдэлтэй үйлдэл")
                    .font(.reflexBody(16, weight: .semibold))
                    .foregroundColor(.adminTextPrimary)
            }

            Text("Өгөгдөл оруулах үйлдэл бараа, ангилал, админ эрх, хайлтыг нэг дор өөрчилж болно. Зөвхөн бүрэн эрхтэй админд харагдана.")
                .font(.reflexBody(13))
                .foregroundColor(.adminTextSecondary)

            Button(action: onOpenSeed) {
                HStack {
                    Text("Өгөгдөл оруулах")
                        .font(.reflexBody(14, weight: .semibold))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.reflexBody(12, weight: .medium))
                }
                .foregroundColor(.adminAmber)
                .padding(.horizontal, Spacing.md)
                .padding(.vertical, Spacing.sm)
                .background(
                    RoundedRectangle(cornerRadius: CornerRadius.medium)
                        .fill(Color.adminAmber.opacity(0.1))
                )
            }
            .buttonStyle(.plain)
        }
        .padding(Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.large)
                .fill(Color.adminSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: CornerRadius.large)
                .stroke(Color.adminAmber.opacity(0.3), lineWidth: 1)
        )
    }
}

private struct AdminWorkspaceShortcutsCard: View {
    private let groups: [AdminWorkspaceShortcutGroup] = [
        AdminWorkspaceShortcutGroup(
            title: "Каталог",
            items: [
                AdminWorkspaceShortcut(
                    title: "Ангилал",
                    subtitle: "Ангилал, дүрс, дараалал",
                    icon: "square.grid.2x2.fill",
                    destination: AnyView(AdminCategoryListView())
                ),
                AdminWorkspaceShortcut(
                    title: "Кампанит баннерууд",
                    subtitle: "Нүүрний дээд хэсгийн баннерууд",
                    icon: "megaphone.fill",
                    destination: AnyView(AdminCampaignListView())
                ),
                AdminWorkspaceShortcut(
                    title: "Нүүрний хэсгүүд",
                    subtitle: "Онцлох хэсгийн гарчиг ба холбоос",
                    icon: "house.fill",
                    destination: AnyView(AdminHomeContentView())
                ),
            ]
        ),
        AdminWorkspaceShortcutGroup(
            title: "Үйл ажиллагаа",
            items: [
                AdminWorkspaceShortcut(
                    title: "Мэдэгдэл илгээх",
                    subtitle: "Нэг эсвэл бүх хэрэглэгч рүү",
                    icon: "bell.fill",
                    destination: AnyView(AdminNotificationsView())
                ),
                AdminWorkspaceShortcut(
                    title: "Санал хүсэлтийн хайрцаг",
                    subtitle: "Алдаа, санал, үнэлгээ",
                    icon: "tray.full.fill",
                    destination: AnyView(AdminFeedbackInboxView())
                ),
                AdminWorkspaceShortcut(
                    title: "Сэтгэгдэл хянах",
                    subtitle: "Барааны сэтгэгдэл батлах",
                    icon: "star.bubble.fill",
                    destination: AnyView(AdminReviewsView())
                ),
                AdminWorkspaceShortcut(
                    title: "Аппын тохиргоо",
                    subtitle: "Хувилбар, заавал шинэчлэх, хайлт",
                    icon: "iphone.gen3",
                    destination: AnyView(AdminMobileAppConfigView())
                ),
                AdminWorkspaceShortcut(
                    title: "Өөрчлөлтийн түүх",
                    subtitle: "Хэн, юуг, хэзээ өөрчилсөн",
                    icon: "clock.arrow.circlepath",
                    destination: AnyView(AdminAuditLogsView())
                ),
            ]
        ),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            HStack(alignment: .top, spacing: Spacing.sm) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Админ хэрэгслүүд")
                        .font(.reflexBody(16, weight: .semibold))
                        .foregroundColor(.adminTextPrimary)

                    Text("Түгээлтэд гаргах үед хэрэгтэй бүх удирдлагыг эндээс шууд нээнэ.")
                        .font(.reflexBody(12))
                        .foregroundColor(.adminTextSecondary)
                }

                Spacer()

                Image(systemName: "square.grid.3x3.fill")
                    .font(.reflexBody(16, weight: .medium))
                    .foregroundColor(.adminRed)
            }

            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: Spacing.sm) {
                    AdminSectionLabel(title: group.title.uppercased())

                    VStack(spacing: Spacing.xs) {
                        ForEach(group.items) { item in
                            NavigationLink {
                                item.destination
                            } label: {
                                HStack(spacing: Spacing.md) {
                                    Image(systemName: item.icon)
                                        .font(.reflexBody(16, weight: .medium))
                                        .foregroundColor(.adminRed)
                                        .frame(width: 24)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .font(.reflexBody(13, weight: .semibold))
                                            .foregroundColor(.adminTextPrimary)

                                        Text(item.subtitle)
                                            .font(.reflexBody(11))
                                            .foregroundColor(.adminTextSecondary)
                                            .multilineTextAlignment(.leading)
                                    }

                                    Spacer()

                                    Image(systemName: "chevron.right")
                                        .font(.reflexBody(11, weight: .medium))
                                        .foregroundColor(.adminTextSecondary)
                                }
                                .padding(.horizontal, Spacing.sm)
                                .padding(.vertical, 10)
                                .background(
                                    RoundedRectangle(cornerRadius: CornerRadius.medium)
                                        .fill(Color.adminBackground)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.large)
                .fill(Color.adminSurface)
        )
    }
}

private struct AdminWorkspaceShortcutGroup: Identifiable {
    let id = UUID()
    let title: String
    let items: [AdminWorkspaceShortcut]
}

private struct AdminWorkspaceShortcut: Identifiable {
    let id = UUID()
    let title: String
    let subtitle: String
    let icon: String
    let destination: AnyView
}

private struct AdminSeedOperationsView: View {
    @Environment(AdminAppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    let store: AdminSeedOperationStore

    var body: some View {
        @Bindable var store = store

        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                VStack(alignment: .leading, spacing: Spacing.sm) {
                    Text("Өгөгдөл оруулах")
                        .font(.reflexDisplay(26, weight: .regular))
                        .foregroundColor(.adminTextPrimary)

                    Text("Энд бичсэн JSON өгөгдлийг шууд сервер рүү илгээнэ. Бараа, ангилал, кампанит баннер, хүргэлтийн мэдээлэл, админ эрх, хайлт өөрчлөгдөж болно.")
                        .font(.reflexBody(14))
                        .foregroundColor(.adminTextSecondary)
                }

                VStack(alignment: .leading, spacing: Spacing.sm) {
                    AdminSectionLabel(title: "Анхааруулга")
                    Text("1. Зөвхөн зөв бэлтгэсэн JSON оруулна.")
                        .font(.reflexBody(13))
                        .foregroundColor(.adminTextSecondary)
                    Text("2. Ижил JSON-ийг дахин илгээвэл давхардахгүй. Өөр JSON бол үр дүн өөр байна.")
                        .font(.reflexBody(13))
                        .foregroundColor(.adminTextSecondary)
                    Text("3. Баталгаажуулахын тулд `\(store.confirmationPhrase)` гэж бичнэ.")
                        .font(.reflexBody(13))
                        .foregroundColor(.adminTextSecondary)
                }

                VStack(alignment: .leading, spacing: Spacing.sm) {
                    AdminSectionLabel(title: "JSON өгөгдөл")
                    TextEditor(text: $store.manifestJSON)
                        .font(.system(.body, design: .monospaced))
                        .frame(minHeight: 280)
                        .padding(Spacing.sm)
                        .background(
                            RoundedRectangle(cornerRadius: CornerRadius.medium)
                                .fill(Color.adminSurface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: CornerRadius.medium)
                                .stroke(Color.adminTextSecondary.opacity(0.2), lineWidth: 1)
                        )
                }

                VStack(alignment: .leading, spacing: Spacing.sm) {
                    AdminSectionLabel(title: "Баталгаажуулах")
                    TextField("APPLY SEED", text: $store.confirmationText)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .font(.reflexBody(14))
                        .padding(Spacing.md)
                        .background(
                            RoundedRectangle(cornerRadius: CornerRadius.medium)
                                .fill(Color.adminSurface)
                        )
                }

                if let errorMessage = store.errorMessage {
                    Text(errorMessage)
                        .font(.reflexBody(13))
                        .foregroundColor(.adminRed)
                }

                if let result = store.lastResult {
                    VStack(alignment: .leading, spacing: Spacing.sm) {
                        AdminSectionLabel(title: "Сүүлийн үр дүн")
                        SeedResultRow(title: "Ангилал", value: result.categoriesUpserted)
                        SeedResultRow(title: "Бараа", value: result.productsUpserted)
                        SeedResultRow(title: "Кампанит баннер", value: result.campaignsUpserted)
                        SeedResultRow(title: "Хүргэлтийн мэдээлэл", value: result.deliveryMetadataSynced)
                        SeedResultRow(title: "Анхны админ", value: result.bootstrapAdminsUpdated)
                        SeedResultRow(title: "Хайлтад шинэчилсэн бараа", value: result.reindexedProducts)
                    }
                    .padding(Spacing.md)
                    .background(
                        RoundedRectangle(cornerRadius: CornerRadius.large)
                            .fill(Color.adminSurface)
                    )
                }

                AdminPrimaryButton(
                    title: "Оруулах",
                    action: {
                        Task {
                            guard await store.applySeed() else { return }
                            appState.showToast("Өгөгдөл амжилттай орлоо", type: .success)
                        }
                    },
                    isLoading: store.isSubmitting,
                    isDisabled: !store.canSubmit
                )
            }
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.vertical, Spacing.lg)
        }
        .background(Color.adminBackground.ignoresSafeArea())
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Хаах") {
                    dismiss()
                }
            }
        }
        .navigationTitle("Өгөгдөл оруулах")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct SeedResultRow: View {
    let title: String
    let value: Int

    var body: some View {
        HStack {
            Text(title)
                .font(.reflexBody(13))
                .foregroundColor(.adminTextSecondary)
            Spacer()
            Text("\(value)")
                .font(.reflexBody(14, weight: .semibold))
                .foregroundColor(.adminTextPrimary)
        }
    }
}
