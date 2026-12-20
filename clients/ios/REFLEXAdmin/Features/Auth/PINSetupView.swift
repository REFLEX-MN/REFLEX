import SwiftUI
import REFLEXCore

struct PINSetupView: View {
    @Environment(AdminAppState.self) private var appState
    @State private var pin = ""
    @State private var confirmPin = ""
    @State private var step = 1
    @State private var error: String?

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: Spacing.xxl) {
                    Spacer(minLength: Spacing.xxl)

                    Image(systemName: "lock.fill")
                        .font(.reflexDisplay(50, weight: .light))
                        .foregroundColor(.adminRed)

                    VStack(spacing: Spacing.xs) {
                        Text(step == 1 ? "PIN код тохируулах" : "PIN код баталгаажуулах")
                            .font(.reflexDisplay(24, weight: .medium))
                            .foregroundColor(.adminTextPrimary)

                        Text(step == 1 ? "4-6 оронтой PIN код оруулна уу" : "Дахин оруулна уу")
                            .font(.reflexBody(14))
                            .foregroundColor(.adminTextSecondary)
                    }

                    PINInputField(pin: step == 1 ? $pin : $confirmPin, length: 6)

                    if let error {
                        Text(error)
                            .font(.reflexBody(12))
                            .foregroundColor(.adminRed)
                    }

                    VStack(spacing: Spacing.sm) {
                        AdminPrimaryButton(
                            title: step == 1 ? "ҮРГЭЛЖЛҮҮЛЭХ" : "БАТАЛГААЖУУЛАХ",
                            action: handlePINEntry,
                            isDisabled: !isActionEnabled
                        )

                        if step == 2 {
                            Button("Буцах") {
                                step = 1
                                confirmPin = ""
                                error = nil
                            }
                            .font(.reflexBody(12, weight: .medium))
                            .foregroundColor(.adminTextSecondary)
                        }
                    }

                    Spacer(minLength: Spacing.xxxl)
                }
                .frame(minHeight: proxy.size.height)
                .padding(.horizontal, Spacing.screenPadding)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.adminBackground)
        }
    }

    private var isActionEnabled: Bool {
        let currentPIN = step == 1 ? pin : confirmPin
        return (4...6).contains(currentPIN.count)
    }

    private func handlePINEntry() {
        if step == 1 {
            guard (4...6).contains(pin.count) else {
                error = "4-6 оронтой PIN оруулна уу"
                return
            }
            error = nil
            step = 2
        } else {
            guard (4...6).contains(confirmPin.count) else {
                error = "4-6 оронтой PIN оруулна уу"
                return
            }

            if pin == confirmPin {
                if appState.setupPIN(pin) {
                    error = nil
                } else {
                    error = "PIN хадгалахад алдаа гарлаа"
                    resetPIN()
                }
            } else {
                error = "PIN таарахгүй байна"
                resetPIN()
            }
        }
    }

    private func resetPIN() {
        pin = ""
        confirmPin = ""
        step = 1
    }
}

struct PINInputField: View {
    @Binding var pin: String
    let length: Int
    @FocusState private var isFocused: Bool

    var body: some View {
        ZStack {
            TextField("", text: $pin)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .focused($isFocused)
                .opacity(0)
                .onChange(of: pin) { _, newValue in
                    let digitsOnly = newValue.filter(\.isNumber)
                    pin = String(digitsOnly.prefix(length))
                }

            HStack(spacing: 16) {
                ForEach(0..<length, id: \.self) { index in
                    Circle()
                        .fill(index < pin.count ? Color.adminRed : Color.adminHairline)
                        .frame(width: 16, height: 16)
                }
            }
        }
        .onAppear {
            isFocused = true
        }
        .onTapGesture {
            isFocused = true
        }
    }
}
