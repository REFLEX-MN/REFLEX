import SwiftUI
import REFLEXCore

struct AdminNotificationsView: View {
    @Environment(AdminAppState.self) private var appState
    @State private var store = AdminNotificationComposerStore()
    @State private var isConfirmingSendToAll = false

    var body: some View {
        @Bindable var store = store

        ZStack {
            Color.adminBackground
                .ignoresSafeArea()

            if store.usersState.isLoading && store.users.isEmpty {
                AdminCenteredLoadingView(title: "Хэрэглэгч ачааллаж байна...")
            } else if let message = store.usersState.errorMessage, store.users.isEmpty {
                AdminErrorStateView(
                    title: "Мэдэгдлийн модуль ачаалагдсангүй",
                    message: message
                ) {
                    Task { await store.reload() }
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: Spacing.lg) {
                        summaryCard
                        recipientSection(store: $store)
                        typeSection(store: $store)
                        messageSection(store: $store)

                        if store.draft.type == .orderUpdate || store.draft.type == .newArrival {
                            routingSection(store: $store)
                        }

                        if let result = store.deliveryResult {
                            deliveryResultCard(result: result)
                        }

                        if let errorMessage = store.errorMessage {
                            Text(errorMessage)
                                .font(.reflexBody(12))
                                .foregroundColor(.adminRed)
                        }
                    }
                    .padding(.horizontal, Spacing.screenPadding)
                    .padding(.top, Spacing.md)
                    .padding(.bottom, 120)
                }
                .refreshable {
                    await store.reload()
                }
            }
        }
        .navigationTitle("Мэдэгдэл")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await store.loadIfNeeded()
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: Spacing.xs) {
                AdminPrimaryButton(
                    title: "ИЛГЭЭХ",
                    action: {
                        // Sending to everyone cannot be undone, so it is
                        // always confirmed first.
                        if store.draft.sendToAll {
                            isConfirmingSendToAll = true
                        } else {
                            sendNotification()
                        }
                    },
                    isLoading: store.isSending,
                    isDisabled: !store.canSend
                )
            }
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.vertical, Spacing.sm)
            .background(Color.adminBackground.opacity(0.96))
        }
        .alert("Бүх хэрэглэгч рүү илгээх үү?", isPresented: $isConfirmingSendToAll) {
            Button("Тийм, илгээх") { sendNotification() }
            Button("Болих", role: .cancel) {}
        } message: {
            Text("\(store.users.count) хэрэглэгч бүгд энэ мэдэгдлийг авна. Буцаах боломжгүй.")
        }
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack(spacing: Spacing.sm) {
                Image(systemName: "bell.badge.fill")
                    .font(.reflexBody(18, weight: .semibold))
                    .foregroundColor(.adminRed)

                Text("Нэг эсвэл бүх хэрэглэгч рүү илгээнэ")
                    .font(.reflexBody(15, weight: .semibold))
                    .foregroundColor(.adminTextPrimary)
            }

            Text("“Захиалгын мэдээлэл” эсвэл “Шинэ бүтээгдэхүүн” төрөлд ID бөглөвөл мэдэгдэл дээр дарахад тухайн хуудас нээгдэнэ. “Бүх хэрэглэгч рүү илгээх”-ийг асаавал бүх хэрэглэгчид нэг дор илгээнэ.")
                .font(.reflexBody(12))
                .foregroundColor(.adminTextSecondary)
        }
        .padding(Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.adminSurface)
        )
    }

    private func recipientSection(store: Bindable<AdminNotificationComposerStore>) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            AdminSectionLabel(title: "ХҮЛЭЭН АВАГЧ")

            Toggle(isOn: Binding(
                get: { store.wrappedValue.draft.sendToAll },
                set: { store.wrappedValue.setSendToAll($0) }
            )) {
                Text("Бүх хэрэглэгч рүү илгээх")
                    .font(.reflexBody(13, weight: .medium))
                    .foregroundColor(.adminTextPrimary)
            }
            .tint(.adminRed)

            if store.wrappedValue.draft.sendToAll {
                Text("Одоогоор \(store.wrappedValue.users.count) хэрэглэгч сонгогдоно.")
                    .font(.reflexBody(12))
                    .foregroundColor(.adminTextSecondary)
            } else {
                AdminSearchField(title: "Нэр, утас эсвэл имэйл хайх", text: store.searchText)

                if let selectedUser = store.wrappedValue.selectedUser {
                    SelectedRecipientCard(user: selectedUser) {
                        store.wrappedValue.clearSelectedUser()
                    }
                }

                if store.wrappedValue.filteredUsers.isEmpty {
                    if store.wrappedValue.users.isEmpty {
                        AdminEmptyStateView(
                            icon: "person.crop.circle.badge.exclamationmark",
                            title: "Хэрэглэгч алга",
                            message: "Мэдэгдэл илгээхийн өмнө хэрэглэгчийн жагсаалтыг ачаална уу."
                        )
                        .frame(height: 180)
                    } else if !store.wrappedValue.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        AdminEmptyStateView(
                            icon: "magnifyingglass",
                            title: "Хэрэглэгч олдсонгүй",
                            message: "Хайлтын үгээ өөрчилж дахин оролдоно уу."
                        )
                        .frame(height: 180)
                    }
                } else {
                    VStack(spacing: Spacing.xs) {
                        ForEach(store.wrappedValue.filteredUsers, id: \.id) { user in
                            Button {
                                store.wrappedValue.selectUser(user)
                            } label: {
                                NotificationRecipientRow(user: user, isSelected: user.id == store.wrappedValue.selectedUser?.id)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func typeSection(store: Bindable<AdminNotificationComposerStore>) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            AdminSectionLabel(title: "ТӨРӨЛ")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Spacing.xs) {
                    ForEach(NotificationType.adminComposerTypes, id: \.rawValue) { type in
                        NotificationTypeChip(
                            type: type,
                            isSelected: store.wrappedValue.draft.type == type
                        ) {
                            store.wrappedValue.updateType(type)
                        }
                    }
                }
            }
        }
    }

    private func messageSection(store: Bindable<AdminNotificationComposerStore>) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            AdminSectionLabel(title: "АГУУЛГА")

            AdminFormTextField(
                placeholder: "Гарчиг",
                text: store.draft.title,
                icon: "text.bubble"
            )

            AdminFormTextField(
                placeholder: "Мэдэгдлийн текст",
                text: store.draft.body,
                icon: "text.justify",
                isMultiline: true
            )
        }
    }

    private func routingSection(store: Bindable<AdminNotificationComposerStore>) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            AdminSectionLabel(title: "ДАРАХАД НЭЭГДЭХ ХУУДАС")

            if store.wrappedValue.draft.type == .orderUpdate {
                AdminFormTextField(
                    placeholder: "Захиалгын ID",
                    text: store.draft.orderId,
                    icon: "number"
                )

                Text("Хэрэглэгч мэдэгдэл дээр дарахад энэ захиалгын дэлгэрэнгүй нээгдэнэ.")
                    .font(.reflexBody(11))
                    .foregroundColor(.adminTextSecondary)
            } else if store.wrappedValue.draft.type == .newArrival {
                AdminFormTextField(
                    placeholder: "Бүтээгдэхүүний ID",
                    text: store.draft.productId,
                    icon: "tshirt"
                )

                Text("Хэрэглэгч мэдэгдэл дээр дарахад энэ бүтээгдэхүүний дэлгэрэнгүй нээгдэнэ.")
                    .font(.reflexBody(11))
                    .foregroundColor(.adminTextSecondary)
            }
        }
    }

    private func deliveryResultCard(result: AdminNotificationDispatchResult) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack {
                Text("Илгээлтийн дүн")
                    .font(.reflexBody(14, weight: .semibold))
                    .foregroundColor(.adminTextPrimary)

                Spacer()

                Text(result.notification.type.localizedTitle)
                    .font(.reflexBody(11, weight: .medium))
                    .foregroundColor(.adminRed)
            }

            HStack(spacing: Spacing.sm) {
                DeliveryMetricPill(
                    title: "Амжилттай",
                    value: "\(result.successCount)",
                    color: .adminSuccess
                )

                DeliveryMetricPill(
                    title: "Алдаа",
                    value: "\(result.failureCount)",
                    color: .adminAmber
                )

                if let recipientCount = result.recipientCount {
                    DeliveryMetricPill(
                        title: "Хүлээн авагч",
                        value: "\(recipientCount)",
                        color: .adminRed
                    )
                }

                if result.skippedByPreference == true, let skippedByPreferenceCount = result.skippedByPreferenceCount {
                    DeliveryMetricPill(
                        title: "Алгассан",
                        value: "\(skippedByPreferenceCount)",
                        color: .blue
                    )
                } else if result.skippedByPreference == true {
                    DeliveryMetricPill(
                        title: "Алгассан",
                        value: "1",
                        color: .blue
                    )
                }
            }

            Text(deliverySummaryText(result))
                .font(.reflexBody(12))
                .foregroundColor(.adminTextSecondary)
        }
        .padding(Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.adminSurface)
        )
    }

    private func deliverySummaryText(_ result: AdminNotificationDispatchResult) -> String {
        if let recipientCount = result.recipientCount, recipientCount > 1 {
            if let skippedByPreferenceCount = result.skippedByPreferenceCount, skippedByPreferenceCount > 0 {
                return "\(recipientCount) хэрэглэгчид илгээхийг оролдлоо. \(skippedByPreferenceCount) хэрэглэгч мэдэгдлээ хаасан тул алгаслаа."
            }
            if result.successCount > 0 {
                return "\(recipientCount) хэрэглэгчид илгээх оролдлого амжилттай хийгдлээ."
            }
            return "\(recipientCount) хэрэглэгчид мэдэгдэл хадгалагдсан ч утас руу хүргэх боломжгүй байна (идэвхтэй төхөөрөмж алга)."
        }

        if result.skippedByPreference == true {
            return "Мэдэгдэл хадгалагдсан ч хэрэглэгч мэдэгдлээ хаасан тул утас руу илгээгээгүй."
        }

        if result.successCount > 0 {
            return "Мэдэгдэл утас руу амжилттай очлоо."
        }

        return "Мэдэгдэл хадгалагдсан ч утас руу хүргэх боломжгүй байна (идэвхтэй төхөөрөмж алга)."
    }

    private func sendNotification() {
        Task {
            let didSend = await store.send()
            guard didSend else {
                if let errorMessage = store.errorMessage {
                    appState.showToast(errorMessage, type: .error)
                }
                return
            }

            if let result = store.deliveryResult, result.skippedByPreference == true {
                appState.showToast("Мэдэгдэл хадгалагдлаа. Хэрэглэгч мэдэгдлээ хаасан тул утас руу илгээгээгүй.", type: .success)
            } else {
                appState.showToast("Мэдэгдэл илгээгдлээ", type: .success)
            }
        }
    }
}

private struct SelectedRecipientCard: View {
    let user: User
    let clearAction: () -> Void

    var body: some View {
        HStack(spacing: Spacing.sm) {
            recipientAvatar

            VStack(alignment: .leading, spacing: 2) {
                Text(user.displayName)
                    .font(.reflexBody(14, weight: .semibold))
                    .foregroundColor(.adminTextPrimary)

                if let phone = user.phone {
                    Text(phone)
                        .font(.reflexBody(12))
                        .foregroundColor(.adminTextSecondary)
                } else if let email = user.email {
                    Text(email)
                        .font(.reflexBody(12))
                        .foregroundColor(.adminTextSecondary)
                }
            }

            Spacer()

            AdminRoleBadge(role: user.role)

            Button("Солих", action: clearAction)
                .font(.reflexBody(12, weight: .medium))
                .foregroundColor(.adminRed)
        }
        .padding(Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.adminSurface)
        )
    }

    private var recipientAvatar: some View {
        ZStack {
            Circle()
                .fill(Color.adminRed.opacity(0.12))
                .frame(width: 40, height: 40)

            Text(String(user.displayName.prefix(1)))
                .font(.reflexBody(16, weight: .semibold))
                .foregroundColor(.adminRed)
        }
    }
}

private struct NotificationRecipientRow: View {
    let user: User
    let isSelected: Bool

    var body: some View {
        HStack(spacing: Spacing.sm) {
            Circle()
                .fill(roleColor.opacity(0.14))
                .frame(width: 38, height: 38)
                .overlay {
                    Text(String(user.displayName.prefix(1)))
                        .font(.reflexBody(14, weight: .semibold))
                        .foregroundColor(roleColor)
                }

            VStack(alignment: .leading, spacing: 2) {
                Text(user.displayName)
                    .font(.reflexBody(14, weight: .medium))
                    .foregroundColor(.adminTextPrimary)

                Text(user.phone ?? user.email ?? user.id)
                    .font(.reflexBody(11))
                    .foregroundColor(.adminTextSecondary)
                    .lineLimit(1)
            }

            Spacer()

            AdminRoleBadge(role: user.role)

            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.adminSuccess)
            }
        }
        .padding(Spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.adminSurface)
        )
    }

    private var roleColor: Color {
        switch user.role {
        case .admin: return .purple
        case .staff: return .blue
        case .customer: return .adminRed
        }
    }
}

private struct NotificationTypeChip: View {
    let type: NotificationType
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.xs) {
                Image(systemName: type.iconName)
                    .font(.reflexBody(12, weight: .medium))

                Text(type.localizedTitle)
                    .font(.reflexBody(12, weight: isSelected ? .semibold : .medium))
            }
            .foregroundColor(isSelected ? .white : .adminTextPrimary)
            .padding(.horizontal, Spacing.md)
            .padding(.vertical, Spacing.xs)
            .background(
                Capsule()
                    .fill(isSelected ? Color.adminRed : Color.adminSurface)
            )
        }
        .buttonStyle(.plain)
    }
}

private struct DeliveryMetricPill: View {
    let title: String
    let value: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.reflexBody(10, weight: .medium))
                .foregroundColor(.adminTextSecondary)

            Text(value)
                .font(.reflexBody(14, weight: .semibold))
                .foregroundColor(color)
        }
        .padding(.horizontal, Spacing.sm)
        .padding(.vertical, Spacing.xs)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.small)
                .fill(color.opacity(0.1))
        )
    }
}

#Preview {
    NavigationStack {
        AdminNotificationsView()
            .environment(AdminAppState())
    }
}
