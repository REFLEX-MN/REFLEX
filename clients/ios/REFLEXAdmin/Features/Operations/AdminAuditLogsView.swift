import SwiftUI
import Observation
import REFLEXCore

@MainActor
@Observable
private final class AuditLogsStore {
    private let operationsService: AdminOperationsServicing
    private var hasLoaded = false

    var actorUid = ""
    var targetType = ""
    var state: LoadState<[AdminAuditLogRecord]> = .idle
    var reloadErrorMessage: String?

    init(operationsService: AdminOperationsServicing? = nil) {
        self.operationsService = operationsService ?? LiveAdminOperationsService()
    }

    var logs: [AdminAuditLogRecord] {
        state.value ?? []
    }

    func loadIfNeeded() async {
        guard !hasLoaded else { return }
        hasLoaded = true
        await reload()
    }

    func reload() async {
        let previousLogs = logs
        let hadLoadedContent = state.hasValue
        reloadErrorMessage = nil
        if !hadLoadedContent {
            state = .loading
        }
        do {
            state = .loaded(
                try await operationsService.fetchAuditLogs(
                    actorUid: actorUid.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
                    targetType: targetType.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
                    limit: 150
                )
            )
        } catch {
            if hadLoadedContent {
                state = .loaded(previousLogs)
                reloadErrorMessage = error.localizedDescription
            } else {
                state = .failed(error.localizedDescription)
            }
        }
    }
}

struct AdminAuditLogsView: View {
    @Environment(AdminAppState.self) private var appState
    @State private var store = AuditLogsStore()

    var body: some View {
        @Bindable var store = store

        ZStack {
            Color.adminBackground
                .ignoresSafeArea()

            VStack(spacing: 0) {
                VStack(spacing: Spacing.sm) {
                    AdminSearchField(title: "Хэн өөрчилсөн (хэрэглэгчийн ID)", text: $store.actorUid)
                    AdminSearchField(title: "Юуг өөрчилсөн (жишээ: product)", text: $store.targetType)

                    Button {
                        Task { await store.reload() }
                    } label: {
                        Text("Шүүх")
                            .font(.reflexBody(13, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, Spacing.sm)
                            .background(
                                RoundedRectangle(cornerRadius: CornerRadius.medium)
                                    .fill(Color.adminRed)
                            )
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, Spacing.screenPadding)
                .padding(.vertical, Spacing.sm)

                content
            }
        }
        .navigationTitle("Өөрчлөлтийн түүх")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await store.loadIfNeeded()
        }
        .refreshable {
            await store.reload()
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
            AdminCenteredLoadingView(title: "Өөрчлөлтийн түүх ачааллаж байна...")
        } else if let message = store.state.errorMessage {
            AdminErrorStateView(
                title: "Өөрчлөлтийн түүх ачаалагдсангүй",
                message: message
            ) {
                Task { await store.reload() }
            }
        } else if store.logs.isEmpty {
            AdminEmptyStateView(
                icon: "clock.arrow.circlepath",
                title: "Өөрчлөлтийн түүх хоосон байна",
                message: "Өөр шүүлт туршиж үзнэ үү."
            )
        } else {
            List {
                ForEach(store.logs) { log in
                    AuditLogRow(log: log)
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
                }
            }
            .listStyle(.plain)
        }
    }
}

private struct AuditLogRow: View {
    let log: AdminAuditLogRecord

    private var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy.MM.dd HH:mm:ss"
        return formatter.string(from: log.createdAt)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(log.action)
                        .font(.reflexBody(14, weight: .semibold))
                        .foregroundColor(.adminTextPrimary)

                    Text("\(log.targetType) · \(log.targetId)")
                        .font(.reflexBody(11))
                        .foregroundColor(.adminTextSecondary)
                }

                Spacer()

                Text(formattedDate)
                    .font(.reflexBody(10))
                    .foregroundColor(.adminTextSecondary)
            }

            HStack(spacing: Spacing.xs) {
                AdminTagBadge(text: log.actorRole.uppercased(), color: .blue)
                Text(log.actorUid)
                    .font(.reflexBody(11, weight: .medium))
                    .foregroundColor(.adminTextSecondary)
            }

            if !log.payload.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(log.payload.keys.sorted(), id: \.self) { key in
                        HStack(alignment: .top, spacing: Spacing.xs) {
                            Text(key)
                                .font(.reflexBody(11, weight: .medium))
                                .foregroundColor(.adminTextSecondary)
                                .frame(width: 100, alignment: .leading)

                            Text(log.payload[key] ?? "")
                                .font(.reflexBody(11))
                                .foregroundColor(.adminTextPrimary)
                                .multilineTextAlignment(.leading)

                            Spacer()
                        }
                    }
                }
                .padding(Spacing.sm)
                .background(
                    RoundedRectangle(cornerRadius: CornerRadius.small)
                        .fill(Color.adminBackground)
                )
            }
        }
        .padding(Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.adminSurface)
        )
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}

#Preview {
    NavigationStack {
        AdminAuditLogsView()
            .environment(AdminAppState())
    }
}
