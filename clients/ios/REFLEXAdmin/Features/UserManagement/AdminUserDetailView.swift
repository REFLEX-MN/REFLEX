import SwiftUI
import UIKit
import REFLEXCore

struct AdminUserDetailView: View {
    @Environment(AdminAppState.self) private var appState

    let user: User
    let onRoleChange: (() -> Void)?

    @State private var store: UserDetailStore

    init(user: User, onRoleChange: (() -> Void)? = nil) {
        self.user = user
        self.onRoleChange = onRoleChange
        _store = State(initialValue: UserDetailStore(user: user))
    }

    private var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy.MM.dd HH:mm"
        return formatter.string(from: user.createdAt)
    }

    private var roleColor: Color {
        switch store.currentRole {
        case .admin: return .purple
        case .staff: return .blue
        case .customer: return .adminRed
        }
    }

    var body: some View {
        ZStack {
            Color.adminBackground
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: Spacing.lg) {
                    VStack(spacing: Spacing.md) {
                        ZStack {
                            Circle()
                                .fill(roleColor.opacity(0.15))
                                .frame(width: 80, height: 80)

                            Text(String(user.displayName.prefix(1)))
                                .font(.reflexDisplay(32, weight: .regular))
                                .foregroundColor(roleColor)
                        }

                        VStack(spacing: Spacing.xxs) {
                            Text(user.displayName)
                                .font(.reflexDisplay(24, weight: .regular))
                                .foregroundColor(.adminTextPrimary)

                            AdminRoleBadge(role: store.currentRole)
                        }
                    }
                    .padding(.vertical, Spacing.md)

                    VStack(alignment: .leading, spacing: Spacing.sm) {
                        AdminSectionLabel(title: "ХОЛБОО БАРИХ")

                        VStack(spacing: 0) {
                            if let phone = user.phone {
                                AdminInfoRow(icon: "phone", title: "Утас", value: phone) {
                                    callUser(phone)
                                }

                                Divider().padding(.leading, 48)
                            }

                            AdminInfoRow(icon: "envelope", title: "Имэйл", value: user.email ?? "Бүртгээгүй")
                        }
                        .background(
                            RoundedRectangle(cornerRadius: CornerRadius.medium)
                                .fill(Color.adminSurface)
                        )
                    }

                    VStack(alignment: .leading, spacing: Spacing.sm) {
                        AdminSectionLabel(title: "БҮРТГЭЛИЙН МЭДЭЭЛЭЛ")

                        VStack(spacing: 0) {
                            AdminInfoRow(icon: "person.badge.key", title: "ID", value: String(user.id.prefix(8)).uppercased())

                            Divider().padding(.leading, 48)

                            AdminInfoRow(icon: "calendar", title: "Бүртгүүлсэн", value: formattedDate)
                        }
                        .background(
                            RoundedRectangle(cornerRadius: CornerRadius.medium)
                                .fill(Color.adminSurface)
                        )
                    }

                    if appState.currentUser?.role == .admin {
                        staffAccessSection
                    }

                    VStack(alignment: .leading, spacing: Spacing.sm) {
                        AdminSectionLabel(title: "ЗАХИАЛГЫН ТҮҮХ")
                        orderSummarySection
                    }
                }
                .padding(.horizontal, Spacing.screenPadding)
                .padding(.vertical, Spacing.md)
                .padding(.bottom, Spacing.xl)
            }
        }
        .navigationTitle("Хэрэглэгчийн мэдээлэл")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await store.loadOrderSummary(for: user)
        }
    }

    @ViewBuilder
    private var staffAccessSection: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            AdminSectionLabel(title: "АЖИЛТНЫ ЭРХ")

            VStack(alignment: .leading, spacing: Spacing.sm) {
                HStack(spacing: Spacing.sm) {
                    Circle()
                        .fill(roleButtonColor(store.currentRole))
                        .frame(width: 12, height: 12)

                    Text(store.currentRole.displayName)
                        .font(.reflexBody(14, weight: .semibold))
                        .foregroundColor(.adminTextPrimary)

                    Spacer()

                    if store.isUpdating {
                        ProgressView()
                            .scaleEffect(0.8)
                    }
                }

                switch store.currentRole {
                case .staff:
                    // Only workers an admin allows here see the Борлуулалт
                    // tab (after their next sign-in or app start).
                    Toggle(isOn: Binding(
                        get: { store.canRecordSales },
                        set: { enabled in Task { await updateSalesAccess(enabled) } }
                    )) {
                        Text("Борлуулалт бүртгэх")
                            .font(.reflexBody(14, weight: .semibold))
                            .foregroundColor(.adminTextPrimary)
                    }
                    // The app tint is white in dark mode, which hides the
                    // switch knob; green reads as "on" in both modes.
                    .tint(.adminSuccess)
                    .disabled(store.isUpdating)

                    Button(role: .destructive) {
                        Task { await updateRole(to: .customer) }
                    } label: {
                        HStack {
                            Text("Ажилтны эрхийг хасах")
                                .font(.reflexBody(14, weight: .semibold))
                            Spacer()
                            Image(systemName: "person.badge.minus")
                                .font(.reflexBody(14, weight: .medium))
                        }
                        .foregroundColor(.adminRed)
                        .padding(.horizontal, Spacing.md)
                        .padding(.vertical, Spacing.sm)
                        .background(
                            RoundedRectangle(cornerRadius: CornerRadius.small)
                                .fill(Color.adminRed.opacity(0.1))
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isUpdating)

                case .customer:
                    Button {
                        Task { await updateRole(to: .staff) }
                    } label: {
                        HStack {
                            Text("Ажилтны эрх өгөх")
                                .font(.reflexBody(14, weight: .semibold))
                            Spacer()
                            Image(systemName: "person.badge.plus")
                                .font(.reflexBody(14, weight: .medium))
                        }
                        .foregroundColor(.blue)
                        .padding(.horizontal, Spacing.md)
                        .padding(.vertical, Spacing.sm)
                        .background(
                            RoundedRectangle(cornerRadius: CornerRadius.small)
                                .fill(Color.blue.opacity(0.1))
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isUpdating)

                case .admin:
                    Text("Бүрэн админ эрхийг эндээс өөрчлөх боломжгүй.")
                        .font(.reflexBody(12))
                        .foregroundColor(.adminTextSecondary)
                }
            }
            .padding(Spacing.md)
            .background(
                RoundedRectangle(cornerRadius: CornerRadius.medium)
                    .fill(Color.adminSurface)
            )
        }
    }

    @ViewBuilder
    private var orderSummarySection: some View {
        switch store.orderSummaryState {
        case .idle, .loading:
            AdminCenteredLoadingView(title: "Захиалгын түүх ачааллаж байна...")
                .frame(height: 120)

        case let .failed(message):
            AdminErrorStateView(
                title: "Захиалгын түүх ачаалагдсангүй",
                message: message
            ) {
                Task { await store.loadOrderSummary(for: user) }
            }
            .frame(minHeight: 180)

        case let .loaded(summary):
            VStack(alignment: .leading, spacing: Spacing.sm) {
                HStack(spacing: Spacing.md) {
                    AdminMiniStatCard(title: "Захиалга", value: "\(summary.orderCount)")
                    AdminMiniStatCard(title: "Зарцуулсан", value: Decimal(summary.totalSpent).formattedAsMoney)
                }

                if let latestOrderAt = summary.latestOrderAt {
                    Text("Сүүлийн захиалга: \(formatDate(latestOrderAt))")
                        .font(.reflexBody(12))
                        .foregroundColor(.adminTextSecondary)
                }
            }
        }
    }

    private func roleButtonColor(_ role: UserRole) -> Color {
        switch role {
        case .admin: return .purple
        case .staff: return .blue
        case .customer: return .adminRed
        }
    }

    private func updateRole(to newRole: UserRole) async {
        let didUpdate = await store.updateRole(for: user, to: newRole)
        if didUpdate {
            appState.showToast("Эрх шинэчлэгдлээ", type: .success)
            onRoleChange?()
        } else {
            appState.showToast(store.errorMessage ?? "Эрх шинэчлэхэд алдаа гарлаа", type: .error)
        }
    }

    private func updateSalesAccess(_ enabled: Bool) async {
        if await store.setSalesAccess(for: user, enabled: enabled) {
            appState.showToast(enabled ? "Борлуулалт бүртгэх эрх өглөө" : "Борлуулалт бүртгэх эрх хаслаа", type: .success)
            onRoleChange?()
        } else {
            appState.showToast(store.errorMessage ?? "Эрх шинэчлэхэд алдаа гарлаа", type: .error)
        }
    }

    private func callUser(_ phone: String) {
        let cleaned = phone.replacingOccurrences(of: " ", with: "")
        guard let url = URL(string: "tel://\(cleaned)") else { return }
        UIApplication.shared.open(url)
    }

    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy.MM.dd HH:mm"
        return formatter.string(from: date)
    }
}

#Preview {
    NavigationStack {
        AdminUserDetailView(
            user: User(
                id: "preview-user-123",
                phone: "+976 99123456",
                email: "test@reflex.example",
                fullName: "Тест Хэрэглэгч",
                role: .customer,
                createdAt: Date().addingTimeInterval(-10 * 24 * 3600)
            )
        )
        .environment(AdminAppState())
    }
}
