import SwiftUI
import REFLEXCore

struct EditProfileView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var fullName = ""
    @State private var phone = ""
    @State private var email = ""
    @State private var isLoading = false
    @State private var errorMessage: String?

    private var isValid: Bool {
        !fullName.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var hasChanges: Bool {
        let user = appState.currentUser
        return fullName != (user?.fullName ?? "") ||
               email != (user?.email ?? "")
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.backgroundPrimary
                    .ignoresSafeArea()

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: Spacing.lg) {
                        // Avatar
                        ZStack {
                            Circle()
                                .fill(Color.backgroundSecondary)
                                .frame(width: 100, height: 100)

                            Text(String(fullName.prefix(1).uppercased()))
                                .font(.reflexDisplay(36, weight: .bold))
                                .foregroundColor(.textPrimary)
                        }
                        .padding(.top, Spacing.lg)

                        // Form
                        VStack(spacing: Spacing.md) {
                            VStack(alignment: .leading, spacing: Spacing.xs) {
                                Text("НЭР")
                                    .font(.reflexBody(12, weight: .medium))
                                    .foregroundColor(.textSecondary)
                                    .tracking(1)

                                AuthTextField(placeholder: "Овог, нэр", text: $fullName, icon: "person")
                            }

                            VStack(alignment: .leading, spacing: Spacing.xs) {
                                Text("УТАС")
                                    .font(.reflexBody(12, weight: .medium))
                                    .foregroundColor(.textSecondary)
                                    .tracking(1)

                                HStack(spacing: Spacing.sm) {
                                    Image(systemName: "phone")
                                        .foregroundColor(.textSecondary)
                                    Text(phone.isEmpty ? "-" : phone)
                                        .font(.reflexBody(15))
                                        .foregroundColor(.textPrimary)
                                    Spacer()
                                }
                                .padding(.horizontal, Spacing.md)
                                .padding(.vertical, Spacing.md)
                                .background(
                                    RoundedRectangle(cornerRadius: CornerRadius.medium)
                                        .fill(Color.backgroundSecondary)
                                )
                            }

                            VStack(alignment: .leading, spacing: Spacing.xs) {
                                Text("ИМЭЙЛ")
                                    .font(.reflexBody(12, weight: .medium))
                                    .foregroundColor(.textSecondary)
                                    .tracking(1)

                                AuthTextField(placeholder: "Имэйл хаяг", text: $email, icon: "envelope", keyboardType: .emailAddress)
                            }
                        }
                        .padding(.horizontal, Spacing.screenPadding)

                        if let error = errorMessage {
                            Text(error)
                                .font(.reflexBody(14))
                                .foregroundColor(.destructive)
                                .padding(.horizontal, Spacing.screenPadding)
                        }

                        Spacer()
                    }
                }
            }
            .navigationTitle("Профайл засах")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Болих") {
                        dismiss()
                    }
                    .foregroundColor(.textSecondary)
                }

                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        saveProfile()
                    } label: {
                        if isLoading {
                            ProgressView()
                                .tint(.accent)
                        } else {
                            Text("Хадгалах")
                                .foregroundColor(isValid && hasChanges ? .accent : .textSecondary)
                        }
                    }
                    .disabled(!isValid || !hasChanges || isLoading)
                }
            }
            .onAppear {
                loadCurrentUser()
            }
        }
    }

    private func loadCurrentUser() {
        if let user = appState.currentUser {
            fullName = user.fullName ?? ""
            phone = user.phone ?? ""
            email = user.email ?? ""
        }
    }

    private func saveProfile() {
        guard let userId = appState.currentUser?.id else { return }

        isLoading = true
        errorMessage = nil

        Task {
            do {
                try await ProfileService.shared.updateProfile(
                    userId: userId,
                    fullName: fullName.isEmpty ? nil : fullName,
                    email: email.isEmpty ? nil : email
                )

                await MainActor.run {
                    appState.currentUser = User(
                        id: userId,
                        phone: phone.isEmpty ? nil : phone,
                        email: email.isEmpty ? nil : email,
                        fullName: fullName.isEmpty ? nil : fullName,
                        role: appState.currentUser?.role ?? .customer,
                        createdAt: appState.currentUser?.createdAt ?? Date()
                    )
                    isLoading = false
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    errorMessage = "Алдаа гарлаа. Дахин оролдоно уу."
                    isLoading = false
                }
            }
        }
    }
}
