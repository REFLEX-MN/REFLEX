import SwiftUI
import REFLEXCore

struct AdminUserListView: View {
    @Environment(AdminAppState.self) private var appState
    @State private var store = UserListStore()

    var body: some View {
        @Bindable var store = store

        ZStack {
            Color.adminBackground
                .ignoresSafeArea()

            VStack(spacing: 0) {
                VStack(spacing: Spacing.sm) {
                    AdminSearchField(title: "Нэр, утас эсвэл имэйл хайх", text: $store.searchText)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Spacing.xs) {
                            RoleFilterChip(
                                title: "Бүгд",
                                isSelected: store.selectedRole == nil,
                                count: store.users.count
                            ) {
                                store.selectedRole = nil
                            }

                            ForEach(UserRole.allCases, id: \.self) { role in
                                RoleFilterChip(
                                    title: role.displayName,
                                    isSelected: store.selectedRole == role,
                                    count: store.users.filter { $0.role == role }.count,
                                    color: roleColor(role)
                                ) {
                                    store.selectedRole = role
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, Spacing.screenPadding)
                .padding(.vertical, Spacing.sm)

                content
            }
        }
        .navigationTitle("Хэрэглэгчид")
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
            AdminCenteredLoadingView(title: "Хэрэглэгч ачааллаж байна...")
        } else if let message = store.state.errorMessage {
            AdminErrorStateView(
                title: "Хэрэглэгч ачаалагдсангүй",
                message: message
            ) {
                Task { await store.reload() }
            }
        } else if store.filteredUsers.isEmpty {
            AdminEmptyStateView(
                icon: "person.2",
                title: "Хэрэглэгч олдсонгүй",
                message: "Хайлтын нөхцөл эсвэл эрхийн шүүлтүүрээ өөрчилнө үү."
            )
        } else {
            List {
                ForEach(store.filteredUsers) { user in
                    AdminUserRow(user: user)
                        // Invisible link keeps row-tap navigation without a
                        // second, system chevron; the row draws its own.
                        .background(
                            NavigationLink {
                                AdminUserDetailView(user: user) {
                                    Task { await store.reload() }
                                }
                            } label: {
                                EmptyView()
                            }
                            .opacity(0)
                        )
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

    private func roleColor(_ role: UserRole) -> Color {
        switch role {
        case .admin: return .purple
        case .staff: return .blue
        case .customer: return .adminRed
        }
    }
}

struct RoleFilterChip: View {
    let title: String
    let isSelected: Bool
    var count: Int = 0
    var color: Color = .adminRed
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.xxs) {
                Text(title)
                    .font(.reflexBody(12, weight: isSelected ? .semibold : .medium))

                if count > 0 {
                    Text("\(count)")
                        .font(.reflexBody(10, weight: .bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill(isSelected ? Color.white.opacity(0.3) : Color.adminHairline)
                        )
                }
            }
            .foregroundColor(isSelected ? .white : .adminTextPrimary)
            .padding(.horizontal, Spacing.md)
            .padding(.vertical, Spacing.xs)
            .background(
                Capsule()
                    .fill(isSelected ? color : Color.adminSurface)
            )
        }
        .buttonStyle(.plain)
    }
}

struct AdminUserRow: View {
    let user: User

    private var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy.MM.dd"
        return formatter.string(from: user.createdAt)
    }

    private var roleColor: Color {
        switch user.role {
        case .admin: return .purple
        case .staff: return .blue
        case .customer: return .adminRed
        }
    }

    var body: some View {
        HStack(spacing: Spacing.md) {
            ZStack {
                Circle()
                    .fill(roleColor.opacity(0.15))
                    .frame(width: 48, height: 48)

                Text(String(user.displayName.prefix(1)))
                    .font(.reflexBody(18, weight: .semibold))
                    .foregroundColor(roleColor)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Spacing.xs) {
                    Text(user.displayName)
                        .font(.reflexBody(15, weight: .medium))
                        .foregroundColor(.adminTextPrimary)

                    AdminRoleBadge(role: user.role)
                }

                if let phone = user.phone {
                    Text(phone)
                        .font(.reflexBody(12))
                        .foregroundColor(.adminTextSecondary)
                }

                Text("Бүртгүүлсэн: \(formattedDate)")
                    .font(.reflexBody(11))
                    .foregroundColor(.adminTextSecondary)
            }

            Spacer()

            Image(systemName: "chevron.right")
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

#Preview {
    NavigationStack {
        AdminUserListView()
            .environment(AdminAppState())
    }
}
