import SwiftUI

// MARK: - Toast Type

public enum ToastType: Equatable {
    case success
    case error
    case warning
    case info

    public var icon: String {
        switch self {
        case .success: return "checkmark.circle.fill"
        case .error: return "xmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .info: return "info.circle.fill"
        }
    }

    public var color: Color {
        switch self {
        case .success: return .success
        case .error: return .destructive // gray, never red (v2.1)
        case .warning: return .orange
        case .info: return .blue
        }
    }

    public var backgroundColor: Color {
        switch self {
        case .success: return Color.success.opacity(0.1)
        case .error: return Color.destructive.opacity(0.1)
        case .warning: return Color.orange.opacity(0.1)
        case .info: return Color.blue.opacity(0.1)
        }
    }
}

// MARK: - Toast Model

public struct Toast: Identifiable, Equatable {
    public let id = UUID()
    public let message: String
    public let type: ToastType
    public var duration: TimeInterval = 3.0

    public init(message: String, type: ToastType, duration: TimeInterval = 3.0) {
        self.message = message
        self.type = type
        self.duration = duration
    }

    public static func == (lhs: Toast, rhs: Toast) -> Bool {
        lhs.id == rhs.id
    }
}

// MARK: - Toast View

public struct ToastView: View {
    public let toast: Toast
    public let onDismiss: () -> Void

    @State private var isVisible = false

    public var body: some View {
        HStack(spacing: Spacing.sm) {
            Image(systemName: toast.type.icon)
                .font(.system(size: 20, weight: .medium))
                .foregroundColor(toast.type.color)

            Text(toast.message)
                .font(.reflexBody(14, weight: .medium))
                .foregroundColor(.textPrimary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            Spacer()

            Button {
                dismissToast()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.textSecondary)
            }
        }
        .padding(.horizontal, Spacing.md)
        .padding(.vertical, Spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: CornerRadius.medium)
                        .fill(toast.type.backgroundColor)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: CornerRadius.medium)
                        .strokeBorder(toast.type.color.opacity(0.3), lineWidth: 1)
                )
        )
        .shadow(color: .black.opacity(0.1), radius: 8, x: 0, y: 4)
        .padding(.horizontal, Spacing.screenPadding)
        .offset(y: isVisible ? 0 : -100)
        .opacity(isVisible ? 1 : 0)
        .onAppear {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                isVisible = true
            }

            // Auto dismiss after duration
            DispatchQueue.main.asyncAfter(deadline: .now() + toast.duration) {
                dismissToast()
            }
        }
    }

    private func dismissToast() {
        withAnimation(.easeOut(duration: 0.2)) {
            isVisible = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            onDismiss()
        }
    }
}

// MARK: - Toast Container Modifier

public struct ToastModifier: ViewModifier {
    @Binding var toast: Toast?

    public func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if let currentToast = toast {
                    ToastView(toast: currentToast) {
                        toast = nil
                    }
                    .padding(.top, Spacing.lg)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.8), value: toast)
    }
}

public extension View {
    func toast(_ toast: Binding<Toast?>) -> some View {
        modifier(ToastModifier(toast: toast))
    }
}

// MARK: - Preview

#Preview {
    VStack(spacing: 20) {
        ToastView(toast: Toast(message: "Амжилттай хадгалагдлаа", type: .success)) {}
        ToastView(toast: Toast(message: "Алдаа гарлаа. Дахин оролдоно уу.", type: .error)) {}
        ToastView(toast: Toast(message: "Интернэт холболтоо шалгана уу", type: .warning)) {}
        ToastView(toast: Toast(message: "Шинэ бүтээгдэхүүн нэмэгдлээ", type: .info)) {}
    }
    .padding()
}
