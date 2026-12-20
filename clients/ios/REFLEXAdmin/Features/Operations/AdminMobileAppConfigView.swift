import SwiftUI
import Observation
import REFLEXCore

@MainActor
@Observable
private final class MobileAppConfigStore {
    private let operationsService: AdminOperationsServicing
    private var hasLoaded = false

    var state: LoadState<AdminMobileAppConfig> = .idle
    var draft = AdminMobileAppConfigInput()
    var reloadErrorMessage: String?
    var isSaving = false
    var errorMessage: String?

    init(operationsService: AdminOperationsServicing? = nil) {
        self.operationsService = operationsService ?? LiveAdminOperationsService()
    }

    func loadIfNeeded() async {
        guard !hasLoaded else { return }
        hasLoaded = true
        await reload()
    }

    func reload() async {
        let previousConfig = state.value
        let previousDraft = draft
        let hadLoadedContent = state.hasValue
        reloadErrorMessage = nil
        if !hadLoadedContent {
            state = .loading
        }
        do {
            let config = try await operationsService.fetchMobileAppConfig()
            draft = AdminMobileAppConfigInput(config: config)
            state = .loaded(config)
        } catch {
            if let previousConfig, hadLoadedContent {
                draft = previousDraft
                state = .loaded(previousConfig)
                reloadErrorMessage = error.localizedDescription
            } else {
                state = .failed(error.localizedDescription)
            }
        }
    }

    @discardableResult
    func save() async -> Bool {
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        do {
            let updated = try await operationsService.updateMobileAppConfig(draft)
            draft = AdminMobileAppConfigInput(config: updated)
            state = .loaded(updated)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}

struct AdminMobileAppConfigView: View {
    @Environment(AdminAppState.self) private var appState
    @State private var store = MobileAppConfigStore()

    var body: some View {
        @Bindable var store = store

        ZStack {
            Color.adminBackground
                .ignoresSafeArea()

            if store.state.isLoading {
                AdminCenteredLoadingView(title: "Тохиргоо ачааллаж байна...")
            } else if let message = store.state.errorMessage {
                AdminErrorStateView(
                    title: "Тохиргоо ачаалагдсангүй",
                    message: message
                ) {
                    Task { await store.reload() }
                }
            } else {
                ScrollView {
                    VStack(spacing: Spacing.md) {
                        VStack(alignment: .leading, spacing: Spacing.sm) {
                            AdminSectionLabel(title: "АППЫН ТОХИРГОО")

                            AdminFormTextField(
                                placeholder: "Хамгийн бага хувилбар",
                                text: $store.draft.minimumAppVersion,
                                icon: "arrow.down.app"
                            )

                            AdminFormTextField(
                                placeholder: "Хамгийн сүүлийн хувилбар",
                                text: $store.draft.latestAppVersion,
                                icon: "arrow.up.app"
                            )

                            Toggle(isOn: $store.draft.forceUpdate) {
                                Text("Заавал шинэчлүүлэх")
                                    .font(.reflexBody(14))
                                    .foregroundColor(.adminTextPrimary)
                            }
                            .padding(Spacing.md)
                            .background(
                                RoundedRectangle(cornerRadius: CornerRadius.medium)
                                    .fill(Color.adminSurface)
                            )

                            AdminFormTextField(
                                placeholder: "Algolia App ID",
                                text: $store.draft.algoliaAppId,
                                icon: "magnifyingglass.circle"
                            )

                            AdminFormTextField(
                                placeholder: "Algolia хайлтын түлхүүр",
                                text: $store.draft.algoliaSearchApiKey,
                                icon: "key"
                            )
                        }

                        AdminPrimaryButton(
                            title: "Хадгалах",
                            action: {
                                Task { await save() }
                            },
                            isLoading: store.isSaving,
                            isDisabled: !isValidDraft(store.draft)
                        )

                        if let current = store.state.value {
                            VStack(alignment: .leading, spacing: Spacing.xs) {
                                AdminSectionLabel(title: "СҮҮЛД ШИНЭЧИЛСЭН")
                                Text(lastUpdatedText(current.updatedAt))
                                    .font(.reflexBody(13))
                                    .foregroundColor(.adminTextSecondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.horizontal, Spacing.screenPadding)
                    .padding(.vertical, Spacing.md)
                }
            }
        }
        .navigationTitle("Аппын тохиргоо")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await store.loadIfNeeded()
        }
    }

    private func isValidDraft(_ draft: AdminMobileAppConfigInput) -> Bool {
        !draft.minimumAppVersion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !draft.latestAppVersion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !draft.algoliaAppId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !draft.algoliaSearchApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func lastUpdatedText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy.MM.dd HH:mm:ss"
        return formatter.string(from: date)
    }

    private func save() async {
        if await store.save() {
            appState.showToast("Аппын тохиргоо шинэчлэгдлээ", type: .success)
        } else {
            appState.showToast(store.errorMessage ?? "Тохиргоо хадгалахад алдаа гарлаа", type: .error)
        }
    }
}

#Preview {
    NavigationStack {
        AdminMobileAppConfigView()
            .environment(AdminAppState())
    }
}
