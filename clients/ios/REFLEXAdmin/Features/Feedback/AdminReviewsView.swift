import SwiftUI
import REFLEXCore

struct AdminReviewsView: View {
    @Environment(AdminAppState.self) private var appState
    @State private var store = ReviewListStore()

    var body: some View {
        ZStack {
            Color.adminBackground
                .ignoresSafeArea()

            VStack(spacing: 0) {
                filterTabs

                if store.state.isLoading {
                    AdminCenteredLoadingView()
                } else if let loadError = store.state.errorMessage {
                    AdminErrorStateView(title: "Сэтгэгдэл ачаалагдсангүй", message: loadError) {
                        Task { await store.reload() }
                    }
                } else if store.reviews.isEmpty {
                    AdminEmptyStateView(
                        icon: "star.bubble",
                        title: "Сэтгэгдэл байхгүй",
                        message: "Шүүлт өөрчлөн үзээрэй"
                    )
                } else {
                    reviewsList
                }
            }
        }
        .navigationTitle("Сэтгэгдлүүд")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await store.loadIfNeeded()
        }
        .onChange(of: store.selectedFilter) { _, _ in
            Task { await store.reload() }
        }
        .onChange(of: store.reloadErrorMessage) { _, message in
            guard let message else { return }
            appState.showToast(message, type: .error)
        }
    }

    private var filterTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Spacing.xs) {
                ForEach(ReviewFilter.allCases, id: \.self) { filter in
                    Button {
                        withAnimation(.reflexQuick) {
                            store.selectedFilter = filter
                        }
                    } label: {
                        Text(filter.rawValue)
                            .font(.reflexBody(13, weight: store.selectedFilter == filter ? .semibold : .regular))
                            .foregroundColor(store.selectedFilter == filter ? .white : .adminTextPrimary)
                            .padding(.horizontal, Spacing.md)
                            .padding(.vertical, Spacing.xs)
                            .background(
                                Capsule()
                                    .fill(store.selectedFilter == filter ? Color.adminRed : Color.adminSurface)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.vertical, Spacing.sm)
        }
    }

    private var reviewsList: some View {
        ScrollView {
            LazyVStack(spacing: Spacing.sm) {
                ForEach(store.reviews) { review in
                    AdminReviewCard(review: review) { newStatus in
                        await updateReviewStatus(review: review, to: newStatus)
                    }
                }
            }
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.vertical, Spacing.sm)
        }
    }

    private func updateReviewStatus(review: AdminReviewRecord, to newStatus: String) async {
        if await store.updateReviewStatus(review: review, to: newStatus) {
            appState.showToast("Сэтгэгдэл шинэчлэгдлээ", type: .success)
        } else {
            appState.showToast("Алдаа гарлаа", type: .error)
        }
    }
}

struct AdminReviewCard: View {
    let review: AdminReviewRecord
    let onStatusChange: (String) async -> Void

    @State private var isUpdating = false

    private var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy.MM.dd HH:mm"
        return formatter.string(from: review.createdAt)
    }

    private var statusColor: Color {
        switch review.status {
        case "approved": return .adminSuccess
        case "rejected": return .adminRed
        default: return .adminAmber
        }
    }

    private var statusText: String {
        switch review.status {
        case "approved": return "Зөвшөөрсөн"
        case "rejected": return "Татгалзсан"
        default: return "Хүлээгдэж буй"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: Spacing.xs) {
                        Text(review.userName)
                            .font(.reflexBody(14, weight: .semibold))
                            .foregroundColor(.adminTextPrimary)

                        if review.isVerifiedPurchase {
                            AdminTagBadge(text: "Худалдан авсан", color: .adminSuccess)
                        }
                    }

                    Text(formattedDate)
                        .font(.reflexBody(11))
                        .foregroundColor(.adminTextSecondary)
                }

                Spacer()

                Text(statusText)
                    .font(.reflexBody(11, weight: .semibold))
                    .foregroundColor(statusColor)
                    .padding(.horizontal, Spacing.xs)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(statusColor.opacity(0.12)))
            }

            HStack(spacing: 4) {
                ForEach(0..<5, id: \.self) { index in
                    Image(systemName: index < review.rating ? "star.fill" : "star")
                        .font(.reflexBody(12, weight: .medium))
                        .foregroundColor(.adminAmber)
                }
            }

            if let title = review.title, !title.isEmpty {
                Text(title)
                    .font(.reflexBody(14, weight: .medium))
                    .foregroundColor(.adminTextPrimary)
            }

            if let comment = review.comment, !comment.isEmpty {
                Text(comment)
                    .font(.reflexBody(13))
                    .foregroundColor(.adminTextSecondary)
            }

            if review.status == "pending" {
                HStack(spacing: Spacing.sm) {
                    Button {
                        updateStatus("approved")
                    } label: {
                        Text("Зөвшөөрөх")
                            .font(.reflexBody(12, weight: .semibold))
                            .foregroundColor(.adminSuccess)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, Spacing.xs)
                            .background(
                                RoundedRectangle(cornerRadius: CornerRadius.medium)
                                    .stroke(Color.adminSuccess, lineWidth: 1.5)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(isUpdating)

                    Button {
                        updateStatus("rejected")
                    } label: {
                        Text("Татгалзах")
                            .font(.reflexBody(12, weight: .semibold))
                            .foregroundColor(.adminRed)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, Spacing.xs)
                            .background(
                                RoundedRectangle(cornerRadius: CornerRadius.medium)
                                    .stroke(Color.adminRed, lineWidth: 1.5)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(isUpdating)
                }
            }
        }
        .padding(Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.adminSurface)
        )
    }

    private func updateStatus(_ status: String) {
        isUpdating = true
        Task {
            await onStatusChange(status)
            await MainActor.run {
                isUpdating = false
            }
        }
    }
}
