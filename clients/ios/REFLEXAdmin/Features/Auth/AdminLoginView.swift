import SwiftUI
import REFLEXCore

struct AdminLoginView: View {
    @Environment(AdminAppState.self) private var appState
    @State private var store = AdminLoginStore()
    @State private var showAppReviewDemoPrompt = false
    @State private var isShowingPasswordReset = false

    private var isAppReviewAccessVisible: Bool {
        switch Bundle.main.object(forInfoDictionaryKey: "REFLEX_APP_REVIEW_DEMO_ENABLED") {
        case let value as Bool:
            value
        case let value as String:
            ["1", "true", "yes"].contains(value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
        default:
            false
        }
    }

    var body: some View {
        @Bindable var store = store

        NavigationStack {
            GeometryReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        Spacer(minLength: Spacing.xxl)

                        VStack(spacing: Spacing.sm) {
                            Image(systemName: "lock.shield.fill")
                                .font(.reflexDisplay(56, weight: .light))
                                .foregroundColor(.adminRed)
                                .onLongPressGesture(minimumDuration: 1.5) {
                                    guard isAppReviewAccessVisible else { return }
                                    showAppReviewDemoPrompt = true
                                }

                            Text("REFLEX ADMIN")
                                .font(.reflexDisplay(28, weight: .medium))
                                .foregroundColor(.adminTextPrimary)
                                .tracking(2)

                            Text("Зөвхөн админ хэрэглэгчид")
                                .font(.reflexBody(14))
                                .foregroundColor(.adminTextSecondary)
                        }

                        VStack(spacing: Spacing.lg) {
                            if store.step == .phone {
                                phoneInput(store: $store)
                            } else {
                                otpInput(store: $store)
                            }

                            if isAppReviewAccessVisible {
                                appReviewAccessButton
                            }
                        }
                        .padding(.top, Spacing.xxl)
                        .padding(.horizontal, Spacing.screenPadding)

                        Spacer(minLength: Spacing.xxxl)
                    }
                    .frame(minHeight: proxy.size.height)
                }
                .scrollDismissesKeyboard(.interactively)
                .background(Color.adminBackground)
            }
            .ignoresSafeArea(.keyboard, edges: .bottom)
            .sheet(isPresented: $isShowingPasswordReset) {
                PINResetView(
                    isPresented: $isShowingPasswordReset,
                    prefilledPhone: store.phone
                )
                .environment(appState)
            }
            .confirmationDialog(
                "Open App Review demo mode?",
                isPresented: $showAppReviewDemoPrompt,
                titleVisibility: .visible
            ) {
                Button("Open Demo") {
                    guard isAppReviewAccessVisible else { return }
                    appState.enableAppReviewDemo()
                }

                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This mode lets App Review browse representative admin screens without OTP.")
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

            if let message = store.wrappedValue.errorMessage ?? appState.error {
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

            Button("Нууц үг мартсан уу?") {
                isShowingPasswordReset = true
            }
            .font(.reflexBody(13, weight: .medium))
            .foregroundColor(.adminRed)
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

            if let message = store.wrappedValue.errorMessage ?? appState.error {
                Text(message)
                    .font(.reflexBody(12))
                    .foregroundColor(.adminRed)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            AdminPrimaryButton(
                title: "НЭВТРЭХ",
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

    private var appReviewAccessButton: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack(alignment: .top, spacing: Spacing.sm) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.reflexBody(20, weight: .semibold))
                    .foregroundColor(.adminRed)

                VStack(alignment: .leading, spacing: 4) {
                    Text("App Review Access")
                        .font(.reflexBody(15, weight: .semibold))
                        .foregroundColor(.adminTextPrimary)

                    Text("Use demo mode to browse the full admin surface without OTP, PIN, or an allowlisted operator account.")
                        .font(.reflexBody(12))
                        .foregroundColor(.adminTextSecondary)
                }
            }

            Button {
                showAppReviewDemoPrompt = true
            } label: {
                Text("Enter Demo Mode")
                    .font(.reflexBody(13, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Spacing.sm)
            }
            .background(
                RoundedRectangle(cornerRadius: CornerRadius.medium)
                    .fill(Color.adminRed)
            )

            Text("Demo mode includes dashboard, orders, products, users, operations, and the internal admin workspaces summarized inside the review build.")
                .font(.reflexBody(11))
                .foregroundColor(.adminTextSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.large)
                .fill(Color.adminSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: CornerRadius.large)
                .stroke(Color.adminRed.opacity(0.18), lineWidth: 1)
        )
    }

    private func verifyOTP() async {
        if let userId = await store.verifyOTP() {
            await appState.verifyAdminAccess(userId: userId)
        }
    }
}
