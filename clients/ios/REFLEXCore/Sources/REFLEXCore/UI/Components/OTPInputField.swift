import SwiftUI

#if os(iOS)

public struct OTPInputField: View {
    @Binding var code: String
    public let digitCount: Int
    /// Digit-box corner radius: the admin app keeps the rounded default;
    /// the customer app passes 0 (sharp, locked design).
    public let cornerRadius: CGFloat
    public var onComplete: (() -> Void)?

    @FocusState private var isFocused: Bool

    public init(
        code: Binding<String>,
        digitCount: Int = 6,
        cornerRadius: CGFloat = CornerRadius.medium,
        onComplete: (() -> Void)? = nil
    ) {
        self._code = code
        self.digitCount = digitCount
        self.cornerRadius = cornerRadius
        self.onComplete = onComplete
    }

    public var body: some View {
        HStack(spacing: Spacing.sm) {
            ForEach(0..<digitCount, id: \.self) { index in
                digitBox(at: index)
            }
        }
        // Keep 48pt cells when space allows, and share narrower row widths.
        .frame(maxWidth: CGFloat(digitCount) * 48 + CGFloat(max(0, digitCount - 1)) * Spacing.sm)
        .background(
            TextField("", text: $code)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .focused($isFocused)
                .opacity(0)
                .onChange(of: code) { _, newValue in
                    // Limit to digit count and numbers only
                    let filtered = String(newValue.filter { $0.isNumber }.prefix(digitCount))
                    if filtered != newValue {
                        code = filtered
                    }

                    // Trigger completion when full
                    if filtered.count == digitCount {
                        onComplete?()
                    }
                }
        )
        .onTapGesture {
            isFocused = true
        }
        .onAppear {
            isFocused = true
        }
    }

    @ViewBuilder
    private func digitBox(at index: Int) -> some View {
        let digit = getDigit(at: index)
        let isCurrentIndex = code.count == index
        let isFilled = digit != nil

        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius)
                .stroke(
                    isCurrentIndex && isFocused ? Color.accent :
                    isFilled ? Color.textPrimary : Color.reflexLightGray,
                    lineWidth: isCurrentIndex && isFocused ? 2 : 1.5
                )
                .background(
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .fill(Color.backgroundPrimary)
                )

            if let digit = digit {
                Text(digit)
                    .font(.reflexBody(24, weight: .semibold))
                    .foregroundColor(.textPrimary)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity)
        .frame(height: 56)
        .animation(.reflexQuick, value: isFilled)
    }

    private func getDigit(at index: Int) -> String? {
        guard index < code.count else { return nil }
        let stringIndex = code.index(code.startIndex, offsetBy: index)
        return String(code[stringIndex])
    }
}

#Preview {
    struct PreviewWrapper: View {
        @State private var code = ""

        var body: some View {
            VStack(spacing: Spacing.lg) {
                Text("Enter Code")
                    .font(.sectionTitle)

                OTPInputField(code: $code) {
                    print("Code complete: \(code)")
                }

                Text("Entered: \(code)")
                    .font(.caption)
                    .foregroundColor(.textSecondary)
            }
            .padding()
        }
    }

    return PreviewWrapper()
}
#endif
