import SwiftUI
import REFLEXCore

// MARK: - Тохиргоо
/// Everything the mock's Профайл doesn't show lives here: notification
/// settings, appearance, support pages, account deletion, app version.
struct SettingsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var showDeleteAccountConfirmation = false
    @State private var isDeletingAccount = false
    @State private var deleteAccountError: String?
    @State private var showAccountDeletedAlert = false

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                // Mock .hdr style in-body title.
                Text("Тохиргоо")
                    .font(.reflexHeavy(20))
                    .foregroundColor(.textPrimary)
                    .padding(.horizontal, Spacing.screenPadding)
                    .padding(.top, 8)
                    .padding(.bottom, 12)
                    .accessibilityAddTraits(.isHeader)

                VStack(spacing: Spacing.md) {
                    ProfileMenuSection(title: nil, items: [
                        ProfileMenuItem(icon: "bell.fill", title: "Мэдэгдэл", destination: AnyView(NotificationSettingsView())),
                        ProfileMenuItem(icon: "questionmark.circle", title: "Тусламж", destination: AnyView(HelpView())),
                        ProfileMenuItem(icon: "message", title: "Холбоо барих", destination: AnyView(ContactView())),
                        ProfileMenuItem(icon: "doc.text", title: "Үйлчилгээний нөхцөл", destination: AnyView(TermsView())),
                    ])

                    appearanceSection

                    if appState.isAuthenticated {
                        DeleteAccountButton(isLoading: isDeletingAccount) {
                            showDeleteAccountConfirmation = true
                        }
                    }

                    if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                        Text("v\(version)")
                            .font(.reflexBody(12))
                            .foregroundColor(.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, Spacing.lg)
                    }
                }
            }
            .padding(.bottom, 85)
        }
        .background(Color.backgroundPrimary.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            PlainNavButton {
                dismiss()
            }
        }
        .confirmationDialog(
            "Бүртгэл устгах уу?",
            isPresented: $showDeleteAccountConfirmation,
            titleVisibility: .visible
        ) {
            Button("Бүртгэл устгах", role: .destructive) {
                Task {
                    await deleteAccount()
                }
            }
            Button("Болих", role: .cancel) {}
        } message: {
            Text("Таны профайл, хадгалсан хаяг, мэдэгдэл, сэтгэгдэл устна. Захиалгын бүртгэл үйлчилгээний зорилгоор нэргүй хадгалагдана.")
        }
        .alert("Бүртгэл устлаа", isPresented: $showAccountDeletedAlert) {
            Button("OK", role: .cancel) {
                dismiss()
            }
        } message: {
            Text("Та апп-аас гарсан байна.")
        }
        .alert(
            "Устгаж чадсангүй",
            isPresented: Binding(
                get: { deleteAccountError != nil },
                set: { if !$0 { deleteAccountError = nil } }
            )
        ) {
            Button("OK", role: .cancel) {
                deleteAccountError = nil
            }
        } message: {
            Text(deleteAccountError ?? "Дахин оролдоно уу.")
        }
    }

    /// Хар / Цагаан / Системийн, persisted via AppState.appearance.
    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            // Mock .sec caps label: regular weight, loose tracking.
            Text("ГАДААД ТӨРХ")
                .font(.reflexBody(12))
                .foregroundColor(.textSecondary)
                .tracking(1.2)

            HStack(spacing: Spacing.xs) {
                ForEach(AppAppearance.allCases) { option in
                    Button {
                        appState.appearance = option
                    } label: {
                        Text(option.label)
                            .font(.reflexBody(14, weight: appState.appearance == option ? .bold : .medium))
                            .foregroundColor(appState.appearance == option ? .textPrimary : .textSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 44)
                            .overlay(
                                Rectangle()
                                    .stroke(
                                        appState.appearance == option ? Color.textPrimary : Color.hairline,
                                        lineWidth: 1
                                    )
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(appState.appearance == option ? [.isSelected] : [])
                }
            }
        }
        // Rows self-pad to the screen gutter (full-bleed hairlines); this
        // in-body section pads itself instead.
        .padding(.horizontal, Spacing.screenPadding)
    }

    @MainActor
    private func deleteAccount() async {
        guard !isDeletingAccount else { return }
        isDeletingAccount = true
        defer {
            isDeletingAccount = false
        }

        do {
            try await AuthService.shared.deleteAccount()
            appState.onAccountDeleted()
            showAccountDeletedAlert = true
        } catch {
            deleteAccountError = error.localizedDescription
        }
    }
}

#Preview {
    NavigationStack {
        SettingsView()
    }
    .environment(AppState())
}
