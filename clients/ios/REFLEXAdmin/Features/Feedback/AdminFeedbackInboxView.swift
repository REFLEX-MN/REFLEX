import SwiftUI
import Observation
import REFLEXCore

private enum FeedbackInboxFilter: String, CaseIterable {
    case all = "Бүгд"
    case bug = "Алдаа"
    case nps = "Үнэлгээ"
    case featureRequest = "Хүсэлт"
    case general = "Ерөнхий"

    var backendValue: String? {
        switch self {
        case .all: return nil
        case .bug: return "bug"
        case .nps: return "nps"
        case .featureRequest: return "feature_request"
        case .general: return "general"
        }
    }
}

@MainActor
@Observable
private final class FeedbackInboxStore {
    private let feedbackService: AdminFeedbackServicing
    private var hasLoaded = false

    var selectedFilter: FeedbackInboxFilter = .all
    var searchText = ""
    var state: LoadState<AdminFeedbackListResponse> = .idle
    var reloadErrorMessage: String?

    init(feedbackService: AdminFeedbackServicing? = nil) {
        self.feedbackService = feedbackService ?? LiveAdminFeedbackService()
    }

    var response: AdminFeedbackListResponse? {
        state.value
    }

    var items: [AdminFeedbackRecord] {
        let allItems = response?.items ?? []
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return allItems }
        return allItems.filter {
            $0.message.lowercased().contains(query)
                || $0.userId.lowercased().contains(query)
                || ($0.appVersion?.lowercased().contains(query) ?? false)
                || ($0.deviceInfo?.lowercased().contains(query) ?? false)
        }
    }

    func loadIfNeeded() async {
        guard !hasLoaded else { return }
        hasLoaded = true
        await reload()
    }

    func reload() async {
        let previousResponse = response
        let hadLoadedContent = state.hasValue
        reloadErrorMessage = nil
        if !hadLoadedContent {
            state = .loading
        }
        do {
            state = .loaded(
                try await feedbackService.fetchFeedback(
                    type: selectedFilter.backendValue,
                    userId: nil,
                    limit: 150
                )
            )
        } catch {
            if let previousResponse, hadLoadedContent {
                state = .loaded(previousResponse)
                reloadErrorMessage = error.localizedDescription
            } else {
                state = .failed(error.localizedDescription)
            }
        }
    }
}

struct AdminFeedbackInboxView: View {
    @Environment(AdminAppState.self) private var appState
    @State private var store = FeedbackInboxStore()

    var body: some View {
        @Bindable var store = store

        ZStack {
            Color.adminBackground
                .ignoresSafeArea()

            VStack(spacing: 0) {
                VStack(spacing: Spacing.sm) {
                    AdminSearchField(title: "Мессеж, хэрэглэгчийн ID, хувилбар", text: $store.searchText)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Spacing.xs) {
                            ForEach(FeedbackInboxFilter.allCases, id: \.self) { filter in
                                OrderFilterChip(
                                    title: filter.rawValue,
                                    count: count(for: filter),
                                    isSelected: store.selectedFilter == filter
                                ) {
                                    store.selectedFilter = filter
                                }
                            }
                        }
                    }

                    summaryRow
                }
                .padding(.horizontal, Spacing.screenPadding)
                .padding(.vertical, Spacing.sm)

                content
            }
        }
        .navigationTitle("Санал хүсэлт")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await store.loadIfNeeded()
        }
        .refreshable {
            await store.reload()
        }
        .onChange(of: store.selectedFilter) { _, _ in
            Task { await store.reload() }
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
            AdminCenteredLoadingView(title: "Санал хүсэлт ачааллаж байна...")
        } else if let message = store.state.errorMessage {
            AdminErrorStateView(
                title: "Санал хүсэлт ачаалагдсангүй",
                message: message
            ) {
                Task { await store.reload() }
            }
        } else if store.items.isEmpty {
            AdminEmptyStateView(
                icon: "tray",
                title: "Санал хүсэлт олдсонгүй",
                message: "Шүүлт эсвэл хайлтаа өөрчлөөд дахин оролдоно уу."
            )
        } else {
            List {
                ForEach(store.items) { item in
                    FeedbackInboxRow(item: item)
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
            .scrollContentBackground(.hidden)
        }
    }

    private var summaryRow: some View {
        HStack(spacing: Spacing.sm) {
            inboxSummaryCard(title: "Нийт", value: "\(store.response?.summary.total ?? 0)")
            inboxSummaryCard(title: "Алдаа", value: "\(store.response?.summary.bugs ?? 0)")
            inboxSummaryCard(title: "Хүсэлт", value: "\(store.response?.summary.featureRequests ?? 0)")
            inboxSummaryCard(title: "Үнэлгээ", value: "\(store.response?.summary.npsScore ?? 0)")
        }
    }

    private func inboxSummaryCard(title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.reflexBody(16, weight: .semibold))
                .foregroundColor(.adminTextPrimary)
            Text(title)
                .font(.reflexBody(11))
                .foregroundColor(.adminTextSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.adminSurface)
        )
    }

    private func count(for filter: FeedbackInboxFilter) -> Int {
        guard let summary = store.response?.summary else { return 0 }
        switch filter {
        case .all: return summary.total
        case .bug: return summary.bugs
        case .nps: return summary.npsResponses
        case .featureRequest: return summary.featureRequests
        case .general: return summary.general
        }
    }
}

private struct FeedbackInboxRow: View {
    let item: AdminFeedbackRecord

    private var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy.MM.dd HH:mm"
        return formatter.string(from: item.createdAt)
    }

    private var tagColor: Color {
        switch item.type {
        case "bug": return .adminRed
        case "feature_request": return .blue
        case "nps": return .adminAmber
        default: return .adminTextSecondary
        }
    }

    private var typeLabel: String {
        switch item.type {
        case "bug": return "АЛДАА"
        case "feature_request": return "ХҮСЭЛТ"
        case "nps": return "ҮНЭЛГЭЭ"
        default: return "ЕРӨНХИЙ"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: Spacing.xs) {
                        AdminTagBadge(text: typeLabel, color: tagColor)

                        if let npsRating = item.npsRating {
                            AdminTagBadge(text: "Үнэлгээ \(npsRating)", color: .adminAmber)
                        }
                    }

                    Text(item.userId)
                        .font(.reflexBody(11, weight: .medium))
                        .foregroundColor(.adminTextSecondary)
                }

                Spacer()

                Text(formattedDate)
                    .font(.reflexBody(10))
                    .foregroundColor(.adminTextSecondary)
            }

            Text(item.message)
                .font(.reflexBody(13))
                .foregroundColor(.adminTextPrimary)

            HStack(spacing: Spacing.sm) {
                if let appVersion = item.appVersion, !appVersion.isEmpty {
                    detailPill(icon: "app.badge", text: appVersion)
                }

                if let deviceInfo = item.deviceInfo, !deviceInfo.isEmpty {
                    detailPill(icon: "iphone", text: deviceInfo)
                }
            }
        }
        .padding(Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.adminSurface)
        )
    }

    private func detailPill(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.reflexBody(10, weight: .medium))
            Text(text)
                .font(.reflexBody(10))
        }
        .foregroundColor(.adminTextSecondary)
        .padding(.horizontal, Spacing.xs)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color.adminBackground))
    }
}

#Preview {
    NavigationStack {
        AdminFeedbackInboxView()
            .environment(AdminAppState())
    }
}
