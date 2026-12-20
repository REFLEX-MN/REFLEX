import SwiftUI

// MARK: - Primary Button
public struct PrimaryButton: View {
    public let title: String
    public let action: () -> Void
    public var isLoading: Bool = false
    public var isDisabled: Bool = false
    public var accessibilityHintText: String? = nil

    @State private var isPressed = false

    public var body: some View {
        Button(action: action) {
            ZStack {
                if isLoading {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .onAccent))
                } else {
                    Text(title)
                        .font(.buttonText)
                        .tracking(2)
                }
            }
            .foregroundColor(isDisabled ? .textSecondary : .onAccent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Spacing.md)
            .background(
                RoundedRectangle(cornerRadius: CornerRadius.medium)
                    .fill(isDisabled ? Color.surface : Color.accent)
            )
            .scaleEffect(isPressed ? 0.98 : 1.0)
        }
        .disabled(isDisabled || isLoading)
        .buttonStyle(PressableButtonStyle(isPressed: $isPressed))
        .accessibilityLabel(isLoading ? "Уншиж байна" : title)
        .accessibilityHint(accessibilityHintText ?? "")
        .accessibilityAddTraits(isDisabled ? .isButton : [.isButton])
        .accessibilityRemoveTraits(isDisabled ? [] : .isSelected)
    }
}

// MARK: - Secondary Button
public struct SecondaryButton: View {
    public let title: String
    public let action: () -> Void
    public var isDisabled: Bool = false
    public var accessibilityHintText: String? = nil

    @State private var isPressed = false

    public var body: some View {
        Button(action: action) {
            Text(title)
                .font(.buttonText)
                .tracking(2)
                .foregroundColor(isDisabled ? .textSecondary : .textPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, Spacing.md)
                .background(
                    RoundedRectangle(cornerRadius: CornerRadius.medium)
                        .stroke(isDisabled ? Color.hairline : Color.textPrimary, lineWidth: 1)
                )
                .scaleEffect(isPressed ? 0.98 : 1.0)
        }
        .disabled(isDisabled)
        .buttonStyle(PressableButtonStyle(isPressed: $isPressed))
        .accessibilityLabel(title)
        .accessibilityHint(accessibilityHintText ?? "")
    }
}

// MARK: - Icon Button
public struct IconButton: View {
    public let icon: String
    public let action: () -> Void
    public var size: CGFloat = 44
    public var iconSize: CGFloat = 20
    public var accessibilityLabelText: String? = nil
    public var accessibilityHintText: String? = nil

    @State private var isPressed = false

    public var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: iconSize, weight: .regular))
                .foregroundColor(.textPrimary)
                .frame(width: size, height: size)
                .background(
                    Circle()
                        .fill(Color.backgroundSecondary)
                )
                .scaleEffect(isPressed ? 0.9 : 1.0)
        }
        .buttonStyle(PressableButtonStyle(isPressed: $isPressed))
        .accessibilityLabel(accessibilityLabelText ?? iconAccessibilityLabel(for: icon))
        .accessibilityHint(accessibilityHintText ?? "")
    }

    /// Default accessibility labels for common SF Symbols
    private func iconAccessibilityLabel(for icon: String) -> String {
        switch icon {
        case "heart": return "Дуртай"
        case "heart.fill": return "Дуртай (сонгосон)"
        case "bag": return "Сагс"
        case "bag.fill": return "Сагс"
        case "magnifyingglass": return "Хайх"
        case "xmark": return "Хаах"
        case "chevron.left": return "Буцах"
        case "chevron.right": return "Үргэлжлүүлэх"
        case "plus": return "Нэмэх"
        case "minus": return "Хасах"
        case "trash": return "Устгах"
        case "pencil": return "Засах"
        case "person": return "Профайл"
        case "person.fill": return "Профайл"
        case "house": return "Нүүр"
        case "house.fill": return "Нүүр"
        default: return icon
        }
    }
}

// MARK: - Text Link Button
public struct TextLinkButton: View {
    public let title: String
    public let action: () -> Void

    public var body: some View {
        Button(action: action) {
            Text(title)
                .font(.reflexBody(14, weight: .medium))
                .foregroundColor(.textPrimary)
                .underline()
        }
    }
}

// MARK: - Pressable Button Style
public struct PressableButtonStyle: ButtonStyle {
    @Binding public var isPressed: Bool

    public init(isPressed: Binding<Bool>) {
        self._isPressed = isPressed
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, newValue in
                withAnimation(.reflexQuick) {
                    isPressed = newValue
                }
            }
    }
}

#Preview {
    VStack(spacing: 20) {
        PrimaryButton(title: "ҮРГЭЛЖЛҮҮЛЭХ") {}
        SecondaryButton(title: "БУЦАХ") {}
        PrimaryButton(title: "LOADING", action: {}, isLoading: true)

        HStack {
            IconButton(icon: "heart") {}
            IconButton(icon: "bag") {}
            IconButton(icon: "magnifyingglass") {}
        }

        TextLinkButton(title: "Нууц үг мартсан?") {}
    }
    .padding()
}
