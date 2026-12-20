import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Haptic Feedback Manager
/// Centralized haptic feedback system with variety for different actions
public enum Haptics {

    // MARK: - Impact Feedback

    /// Light impact for subtle touches (tab selection, toggles)
    public static func light() {
#if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
#endif
    }

    /// Medium impact for confirmations (add to cart, favorite)
    public static func medium() {
#if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
#endif
    }

    /// Heavy impact for significant actions (place order)
    public static func heavy() {
#if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
#endif
    }

    /// Soft impact for gentle feedback
    public static func soft() {
#if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
#endif
    }

    /// Rigid impact for firmer feedback
    public static func rigid() {
#if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
#endif
    }

    // MARK: - Notification Feedback

    /// Success notification (order placed, payment complete)
    public static func success() {
#if canImport(UIKit)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
#endif
    }

    /// Warning notification (low stock, validation error)
    public static func warning() {
#if canImport(UIKit)
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
#endif
    }

    /// Error notification (failed action, critical error)
    public static func error() {
#if canImport(UIKit)
        UINotificationFeedbackGenerator().notificationOccurred(.error)
#endif
    }

    // MARK: - Selection Feedback

    /// Selection changed (size selector, filter options)
    public static func selection() {
#if canImport(UIKit)
        UISelectionFeedbackGenerator().selectionChanged()
#endif
    }

    // MARK: - Custom Patterns

    /// Double tap feeling
    public static func doubleTap() {
#if canImport(UIKit)
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.prepare()
        generator.impactOccurred()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            generator.impactOccurred()
        }
#endif
    }

    /// Celebration pattern (for order success)
    public static func celebration() {
#if canImport(UIKit)
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.success)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
#endif
    }

}

// MARK: - Haptic View Modifier
/// Adds haptic feedback to any view's tap gesture
public struct HapticModifier: ViewModifier {
    public let style: HapticStyle

    public enum HapticStyle {
        case light
        case medium
        case heavy
        case selection
        case success
        case warning
        case error
    }

    public func body(content: Content) -> some View {
        content
            .onTapGesture {
                triggerHaptic()
            }
    }

    private func triggerHaptic() {
        switch style {
        case .light:
            Haptics.light()
        case .medium:
            Haptics.medium()
        case .heavy:
            Haptics.heavy()
        case .selection:
            Haptics.selection()
        case .success:
            Haptics.success()
        case .warning:
            Haptics.warning()
        case .error:
            Haptics.error()
        }
    }
}

public extension View {
    /// Adds haptic feedback on tap
    func hapticFeedback(_ style: HapticModifier.HapticStyle) -> some View {
        modifier(HapticModifier(style: style))
    }
}
