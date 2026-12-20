import SwiftUI

// MARK: - Spacing System (8pt Grid)
public enum Spacing {
    public static let xxs: CGFloat = 4
    public static let xs: CGFloat = 8
    public static let sm: CGFloat = 12
    public static let md: CGFloat = 16
    public static let lg: CGFloat = 24
    public static let xl: CGFloat = 32
    public static let xxl: CGFloat = 48
    public static let xxxl: CGFloat = 64

    // Specific use cases
    public static let cardPadding: CGFloat = 16
    // Mock gutter: 14px × 1.228 ≈ 17pt (the locked 320px-mock scale rule).
    public static let screenPadding: CGFloat = 17
    public static let sectionSpacing: CGFloat = 32
    public static let gridSpacing: CGFloat = 12  // 2026: Compact modern grid
    public static let tabBarHeight: CGFloat = 75
}

// MARK: - Corner Radius
public enum CornerRadius {
    public static let small: CGFloat = 4
    public static let medium: CGFloat = 8
    public static let large: CGFloat = 12
    public static let xl: CGFloat = 16
    public static let pill: CGFloat = 100
}

// MARK: - Shadows
public extension View {
    func cardShadow() -> some View {
        self.shadow(
            color: .black.opacity(0.08),
            radius: 12,
            x: 0,
            y: 4
        )
    }

    func softShadow() -> some View {
        self.shadow(
            color: .black.opacity(0.05),
            radius: 8,
            x: 0,
            y: 2
        )
    }

    func elevatedShadow() -> some View {
        self.shadow(
            color: .black.opacity(0.15),
            radius: 20,
            x: 0,
            y: 10
        )
    }
}

// MARK: - Animation Presets
public extension Animation {
    static let reflexSpring = Animation.spring(response: 0.4, dampingFraction: 0.75)
    static let reflexQuick = Animation.spring(response: 0.3, dampingFraction: 0.8)
    static let reflexSmooth = Animation.easeInOut(duration: 0.35)
    static let reflexSlow = Animation.easeInOut(duration: 0.6)

    static func staggered(index: Int, baseDelay: Double = 0.05) -> Animation {
        .reflexSpring.delay(Double(index) * baseDelay)
    }
}
