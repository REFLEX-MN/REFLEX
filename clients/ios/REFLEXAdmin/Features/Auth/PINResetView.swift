import SwiftUI
import REFLEXCore

/// Forgot-password / forgot-PIN flow. Re-verifies the admin via SMS OTP and
/// then forces them through `PINSetupView` so they can pick a brand new PIN
/// (i.e. a brand new password).
///
/// Reachable from two places:
/// 1. `PINEntryView` — when the admin has logged in but cannot remember their PIN.
/// 2. `AdminLoginView` — when the admin gets stuck before they reach PIN entry.
struct PINResetView: View {
    @Environment(AdminAppState.self) private var appState
    @Binding var isPresented: Bool

    /// Optional: prefill the phone field. Used when the user is already
    /// authenticated and we know their phone (e.g. from the PIN entry screen).
    let prefilledPhone: String?

    @State private var store: AdminLoginStore

    init(isPresented: Binding<Bool>, prefilledPhone: String? = nil) {
        self._isPresented = isPresented
        self.prefilledPhone = prefilledPhone
        self._store = State(initialValue: AdminLoginStore(initialPhone: prefilledPhone ?? ""))
    }

    var body: some View {
        @Bindable var store = store

        NavigationStack {
            VStack(spacing: Spacing.lg) {
                Image(systemName: "lock.rotation")
                    .font(.reflexDisplay(44, weight: .light))
                    .foregroundColor(.adminRed)

                VStack(spacing: Spacing.xs) {
                    Text("Шинэ нууц үг үүсгэх")
                        .font(.reflexDisplay(24, weight: .medium))
                        .foregroundColor(.adminTextPrimary)

                    Text("Утасны кодоо баталгаажуулаад шинэ нууц үгээ оруулна уу")
                        .font(.reflexBody(14))
                        .foregroundColor(.adminTextSecondary)
                        .multilineTextAlignment(.center)
                }

                if store.step == .phone {
                    phoneInput(store: $store)
                } else {
                    otpInput(store: $store)
                }

                Spacer()
            }
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.top, Spacing.xxxl)
            .background(Color.adminBackground)
            .navigationTitle("")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Болих") {
                        isPresented = false
                    }
                }
            }
            .onAppear {
                if let prefilledPhone, !prefilledPhone.isEmpty {
                    store.updatePhone(prefilledPhone)
                }
            }
        }
    }

    @ViewBuilder
    private func phoneInput(store: Bindable<AdminLoginStore>) -> some View {
        VStack(spacing: Spacing.md) {
            HStack(spacing: 0) {
                Text("+976")
                    .font(.reflexBody(16, weight: .medium))
                    .foregroundColor(.adminTextSecondary)
                    .padding(.horizontal, Spacing.md)
                    .padding(.vertical, Spacing.md)
                    .background(Color.adminSurface)

                TextField("Утасны дугаар", text: store.phone)
                    .font(.reflexBody(16, weight: .medium))
                    .keyboardType(.phonePad)
                    .padding(.horizontal, Spacing.md)
                    .padding(.vertical, Spacing.md)
                    .onChange(of: store.wrappedValue.phone) { _, newValue in
                        store.wrappedValue.updatePhone(newValue)
                    }
            }
            .background(
                RoundedRectangle(cornerRadius: CornerRadius.medium)
                    .stroke(Color.adminHairline, lineWidth: 1.5)
            )
            .clipShape(RoundedRectangle(cornerRadius: CornerRadius.medium))

            if let message = store.wrappedValue.errorMessage {
                Text(message)
                    .font(.reflexBody(12))
                    .foregroundColor(.adminRed)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            AdminPrimaryButton(
                title: "КОД АВАХ",
                action: { Task { await store.wrappedValue.sendOTP() } },
                isLoading: store.wrappedValue.isLoading,
                isDisabled: !store.wrappedValue.canSendOTP
            )
        }
    }

    @ViewBuilder
    private func otpInput(store: Bindable<AdminLoginStore>) -> some View {
        VStack(spacing: Spacing.md) {
            Text("Код илгээгдлээ: \(store.wrappedValue.formattedPhone)")
                .font(.reflexBody(13))
                .foregroundColor(.adminTextSecondary)

            OTPInputField(code: store.otp) {
                Task { await verifyOTP() }
            }
            .onChange(of: store.wrappedValue.otp) { _, newValue in
                store.wrappedValue.updateOTP(newValue)
            }

            if let message = store.wrappedValue.errorMessage {
                Text(message)
                    .font(.reflexBody(12))
                    .foregroundColor(.adminRed)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            AdminPrimaryButton(
                title: "ШИНЭ НУУЦ ҮГ ҮҮСГЭХ",
                action: { Task { await verifyOTP() } },
                isLoading: store.wrappedValue.isLoading,
                isDisabled: !store.wrappedValue.canVerifyOTP
            )

            Button("Өөр дугаар оруулах") {
                store.wrappedValue.resetToPhoneStep()
            }
            .font(.reflexBody(12, weight: .medium))
            .foregroundColor(.adminTextSecondary)
        }
    }

    private func verifyOTP() async {
        guard let userId = await store.verifyOTP() else { return }

        // If the admin is already signed in and just forgot their PIN, the
        // existing session can clear the local PIN hash directly. After that
        // `PINSetupView` will be presented automatically by the root flow
        // because `isPINSetup` flips to false.
        if let currentUserId = appState.currentUser?.id, currentUserId == userId {
            if appState.resetPINAfterReauthentication(userId: userId) {
                isPresented = false
            } else {
                store.resetToPhoneStep()
            }
            return
        }

        // Otherwise the admin re-verified themselves from the login screen —
        // re-run the full admin access check. Once it succeeds the root view
        // will land them on PIN setup automatically (since their stored PIN
        // for this device may still be valid; if so we explicitly clear it
        // so they really do "enter a new password now").
        await appState.verifyAdminAccess(userId: userId)
        if appState.isAuthenticated, appState.currentUser?.id == userId {
            _ = appState.resetPINAfterReauthentication(userId: userId)
            isPresented = false
        } else {
            store.resetToPhoneStep()
        }
    }
}
