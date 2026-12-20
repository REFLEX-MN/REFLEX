import SwiftUI

#if os(iOS)

public struct PhoneOTPView: View {
    public enum Mode {
        case checkout
        case login
    }

    public enum Step {
        case phone
        case otp
    }

    public let mode: Mode
    public var initialPhone: String = ""
    public let onSuccess: (User) -> Void
    public let onCancel: () -> Void

    public init(mode: Mode, initialPhone: String = "", onSuccess: @escaping (User) -> Void, onCancel: @escaping () -> Void) {
        self.mode = mode
        self.initialPhone = initialPhone
        // Seed once so reappearing or resizing cannot replace current edits.
        self._phone = State(initialValue: String(initialPhone.filter { $0.isNumber }.prefix(8)))
        self.onSuccess = onSuccess
        self.onCancel = onCancel
    }

    @State private var step: Step = .phone
    @State private var phone: String = ""
    @State private var otpCode: String = ""
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var resendTimer: Int = 0
    @State private var resendTimerHandle: Timer?

    @Environment(\.dismiss) private var dismiss

    private let authService = AuthService.shared

    public var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                ScrollView {
                    VStack(spacing: 0) {
                        Spacer(minLength: Spacing.lg)

                        // The brand wordmark, same face as the splash and headers.
                        ReflexWordmark(size: 40)
                            .padding(.bottom, Spacing.xl)

                        Group {
                            switch step {
                            case .phone:
                                phoneInputContent
                            case .otp:
                                otpInputContent
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)

                        Spacer(minLength: Spacing.lg)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, Spacing.screenPadding)
                    .frame(maxWidth: 440)
                    .frame(minHeight: geometry.size.height)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .background(Color.backgroundPrimary.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // iOS 26 wraps toolbar buttons in glass circles; the locked
                // design has no floating chrome discs.
                if #available(iOS 26.0, *) {
                    ToolbarItem(placement: .navigationBarLeading) { backButton }
                        .sharedBackgroundVisibility(.hidden)
                    ToolbarItem(placement: .navigationBarTrailing) { closeButton }
                        .sharedBackgroundVisibility(.hidden)
                } else {
                    ToolbarItem(placement: .navigationBarLeading) { backButton }
                    ToolbarItem(placement: .navigationBarTrailing) { closeButton }
                }
            }
        }
        .onDisappear {
            resendTimerHandle?.invalidate()
            resendTimerHandle = nil
        }
    }

    @ViewBuilder
    private var backButton: some View {
        if step == .otp {
            Button {
                withAnimation(.reflexQuick) {
                    step = .phone
                    otpCode = ""
                    errorMessage = nil
                }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(.textPrimary)
            }
        }
    }

    private var closeButton: some View {
        Button {
            onCancel()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.textPrimary)
        }
    }

    // MARK: - Phone Input

    private var phoneInputContent: some View {
        VStack(spacing: Spacing.lg) {
            Text("Нэвтрэх")
                .font(.sectionTitle)
                .foregroundColor(.textPrimary)

            Text("Утасны дугаараа оруулна уу")
                .font(.reflexBody(14, weight: .regular))
                .foregroundColor(.textSecondary)
                .padding(.bottom, Spacing.sm)

            // Phone input field
            HStack(spacing: 0) {
                Text("+976")
                    .font(.reflexBody(16, weight: .medium))
                    .foregroundColor(.textSecondary)
                    .padding(.horizontal, Spacing.md)
                    .padding(.vertical, Spacing.md)
                    .background(Color.reflexLightGray)

                TextField("99001122", text: $phone)
                    .font(.reflexBody(16, weight: .medium))
                    .keyboardType(.phonePad)
                    .padding(.horizontal, Spacing.md)
                    .padding(.vertical, Spacing.md)
                    .onChange(of: phone) { _, newValue in
                        // Limit to 8 digits
                        let filtered = String(newValue.filter { $0.isNumber }.prefix(8))
                        if filtered != newValue {
                            phone = filtered
                        }
                        errorMessage = nil
                    }
            }
            // Sharp 1pt input border, the system's field treatment.
            .background(
                Rectangle()
                    .stroke(Color.textPrimary.opacity(0.16), lineWidth: 1)
            )

            // Error message
            if let error = errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundColor(.destructive)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Send OTP button
            AuthCTA(
                title: "Код илгээх",
                action: sendOTP,
                isLoading: isLoading,
                isDisabled: phone.count != 8
            )
            .padding(.top, Spacing.sm)
        }
    }

    // MARK: - OTP Input

    private var otpInputContent: some View {
        VStack(spacing: Spacing.lg) {
            Text("Баталгаажуулах код")
                .font(.sectionTitle)
                .foregroundColor(.textPrimary)

            Text("\(formattedPhone) дугаарт илгээсэн\n6 оронтой кодыг оруулна уу")
                .font(.reflexBody(14, weight: .regular))
                .foregroundColor(.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.bottom, Spacing.sm)

            // OTP input
            OTPInputField(code: $otpCode, cornerRadius: 0) {
                verifyOTP()
            }
            .onChange(of: otpCode) { _, _ in
                errorMessage = nil
            }

            // Error message
            if let error = errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundColor(.destructive)
            }

            // Resend button
            if resendTimer > 0 {
                Text("Дахин илгээх (\(resendTimer) сек)")
                    .font(.reflexBody(14, weight: .medium))
                    .foregroundColor(.textSecondary)
            } else {
                Button {
                    sendOTP()
                } label: {
                    Text("Дахин илгээх")
                        .font(.reflexBody(14, weight: .medium))
                        .foregroundColor(.accent)
                }
            }

            // Verify button
            AuthCTA(
                title: "Баталгаажуулах",
                action: verifyOTP,
                isLoading: isLoading,
                isDisabled: otpCode.count != 6
            )
            .padding(.top, Spacing.sm)
        }
    }

    // MARK: - Helpers

    private var formattedPhone: String {
        guard phone.count == 8 else { return phone }
        return "\(phone.prefix(4)) \(phone.suffix(4))"
    }

    // MARK: - Actions

    private func sendOTP() {
        guard phone.count == 8 else {
            errorMessage = "Утасны дугаараа зөв оруулна уу"
            return
        }

        isLoading = true
        errorMessage = nil

        Task {
            do {
                try await authService.sendOTP(phone: phone)

                await MainActor.run {
                    isLoading = false
                    withAnimation(.reflexQuick) {
                        step = .otp
                    }
                    startResendTimer()
                }
            } catch {
                await MainActor.run {
                    isLoading = false
                    errorMessage = "Код илгээхэд алдаа гарлаа. Дахин оролдоно уу"
                }
            }
        }
    }

    private func verifyOTP() {
        guard otpCode.count == 6 else {
            errorMessage = "6 оронтой код оруулна уу"
            return
        }

        isLoading = true
        errorMessage = nil

        Task {
            do {
                try await authService.verifyOTP(phone: phone, code: otpCode)

                if let user = authService.currentUser {
                    await MainActor.run {
                        isLoading = false
                        onSuccess(user)
                    }
                } else {
                    // Create user from phone if not available
                    let user = User(
                        id: FirebaseConfig.currentUserId ?? UUID().uuidString,
                        phone: "+976\(phone)",
                        email: nil,
                        fullName: nil,
                        role: .customer,
                        createdAt: Date()
                    )
                    await MainActor.run {
                        isLoading = false
                        onSuccess(user)
                    }
                }
            } catch {
                await MainActor.run {
                    isLoading = false
                    otpCode = ""
                    errorMessage = "Баталгаажуулах код буруу байна"
                }
            }
        }
    }

    private func startResendTimer() {
        resendTimerHandle?.invalidate()
        resendTimerHandle = nil
        resendTimer = 60
        resendTimerHandle = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { timer in
            if resendTimer > 0 {
                resendTimer -= 1
            } else {
                timer.invalidate()
                resendTimerHandle = nil
            }
        }
    }
}

#Preview {
    PhoneOTPView(
        mode: .login,
        onSuccess: { user in
            print("Success: \(user)")
        },
        onCancel: {
            print("Cancelled")
        }
    )
}

// MARK: - Auth CTA
/// Mock .cta for the auth flow: sharp white bar, 17pt regular black ink
/// (the admin app keeps the rounded PrimaryButton; this is customer-only).
private struct AuthCTA: View {
    let title: String
    let action: () -> Void
    var isLoading = false
    var isDisabled = false

    var body: some View {
        Button(action: action) {
            ZStack {
                if isLoading {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .onAccent))
                } else {
                    Text(title)
                        .font(.reflexBody(17))
                }
            }
            .foregroundColor(isDisabled ? .textSecondary : .onAccent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 19)
            .background(Rectangle().fill(isDisabled ? Color.surface : Color.accent))
        }
        .disabled(isDisabled || isLoading)
    }
}
#endif
