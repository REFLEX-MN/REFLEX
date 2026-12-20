import SwiftUI
import REFLEXCore

struct PINEntryView: View {
    @Environment(AdminAppState.self) private var appState
    @State private var pin = ""
    @State private var error: String?
    @State private var shake = false
    @State private var isShowingPINReset = false

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: Spacing.xxl) {
                    Spacer(minLength: Spacing.xxl)

                    Image(systemName: appState.isLocked ? "lock.slash.fill" : "lock.fill")
                        .font(.reflexDisplay(50, weight: .light))
                        .foregroundColor(appState.isLocked ? .adminRed : .adminRed)

                    VStack(spacing: Spacing.xs) {
                        if appState.isLocked {
                            Text("Түгжигдсэн")
                                .font(.reflexDisplay(24, weight: .medium))
                                .foregroundColor(.adminRed)

                            Text("5 удаа буруу оруулсан тул дахин нэвтэрнэ үү")
                                .font(.reflexBody(14))
                                .foregroundColor(.adminTextSecondary)
                                .multilineTextAlignment(.center)
                        } else {
                            Text("PIN код оруулах")
                                .font(.reflexDisplay(24, weight: .medium))
                                .foregroundColor(.adminTextPrimary)

                            Text("Админ хэсэгт нэвтрэхийн тулд PIN кодоо оруулна уу")
                                .font(.reflexBody(14))
                                .foregroundColor(.adminTextSecondary)
                                .multilineTextAlignment(.center)
                        }
                    }

                    if !appState.isLocked {
                        PINInputField(pin: $pin, length: 6)
                            .modifier(ShakeEffect(animatableData: shake ? 1 : 0))

                        AdminPrimaryButton(title: "НЭЭХ", action: verifyPIN, isDisabled: !isUnlockEnabled)

                        if appState.failedPINAttempts > 0 {
                            Text("\(5 - appState.failedPINAttempts) оролдлого үлдсэн")
                                .font(.reflexBody(12))
                                .foregroundColor(.adminAmber)
                        }
                    }

                    if let error {
                        Text(error)
                            .font(.reflexBody(12))
                            .foregroundColor(.adminRed)
                    }

                    Spacer(minLength: Spacing.xl)

                    Button("Гарах") {
                        appState.signOut()
                    }
                    .font(.reflexBody(12, weight: .medium))
                    .foregroundColor(.adminTextSecondary)

                    Button("Нууц үг мартсан уу?") {
                        isShowingPINReset = true
                    }
                    .font(.reflexBody(12, weight: .medium))
                    .foregroundColor(.adminRed)
                }
                .frame(minHeight: proxy.size.height)
                .padding(.horizontal, Spacing.screenPadding)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.adminBackground)
        }
        .sheet(isPresented: $isShowingPINReset) {
            PINResetView(
                isPresented: $isShowingPINReset,
                prefilledPhone: appState.currentUser?.phone
            )
            .environment(appState)
        }
    }

    private var isUnlockEnabled: Bool {
        (4...6).contains(pin.count)
    }

    private func verifyPIN() {
        guard isUnlockEnabled else {
            error = "4-6 оронтой PIN оруулна уу"
            return
        }

        if appState.verifyPIN(pin) {
            error = nil
            return
        }

        error = "Буруу PIN код"
        pin = ""

        withAnimation(.default) {
            shake = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            shake = false
        }
    }
}

// MARK: - Shake Effect

struct ShakeEffect: GeometryEffect {
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        let translation = sin(animatableData * .pi * 4) * 10
        return ProjectionTransform(CGAffineTransform(translationX: translation, y: 0))
    }
}

// `PINResetView` lives in `PINResetView.swift` and is shared between the
// PIN entry screen (when an admin forgot their PIN) and the login screen
// (when an admin gets stuck before they reach PIN entry).
