import SwiftUI

// MARK: - Typography System
// v2.1 locked type: SF everywhere (900-oblique wordmark, bold display, system
// body). No serif — the pre-v2 serif headlines are retired.
// Supports Dynamic Type for accessibility

// MARK: - Dynamic Type Scaled Sizes
/// Provides scaled font sizes that respond to user's accessibility settings
public struct DynamicTypeSizes {
    @ScaledMetric(relativeTo: .largeTitle) var heroTitle: CGFloat = 42
    @ScaledMetric(relativeTo: .title) var sectionTitle: CGFloat = 28
    @ScaledMetric(relativeTo: .title2) var cardTitle: CGFloat = 20
    @ScaledMetric(relativeTo: .body) var productName: CGFloat = 16
    @ScaledMetric(relativeTo: .body) var productPrice: CGFloat = 15
    @ScaledMetric(relativeTo: .caption) var caption: CGFloat = 12
    @ScaledMetric(relativeTo: .body) var buttonText: CGFloat = 15
    @ScaledMetric(relativeTo: .caption2) var tabLabel: CGFloat = 10
    @ScaledMetric(relativeTo: .body) var body: CGFloat = 16
    @ScaledMetric(relativeTo: .footnote) var footnote: CGFloat = 13
}

public extension Font {
    // The approved mock preview renders its 900-weight text as Helvetica
    // Bold (browser fallback), and Irmuun locked THAT look — so the heavy
    // display faces match the render, not the CSS weight.
    static func reflexWordmark(_ size: CGFloat) -> Font {
        .custom("Helvetica-BoldOblique", size: size)
    }

    /// Heavy display face for menu rows, cover titles, screen headers.
    static func reflexHeavy(_ size: CGFloat) -> Font {
        .custom("Helvetica-Bold", size: size)
    }

    // Display fonts - for headlines, hero text. Same SF stack as body; display
    // reads as display through weight, not through a serif face.
    static func reflexDisplay(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .default)
    }

    // Body fonts - for content, descriptions
    static func reflexBody(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .default)
    }

    // Specific presets (base sizes - use DynamicTypeSizes for scaled versions)
    static let heroTitle = reflexDisplay(42, weight: .heavy)
    static let sectionTitle = reflexDisplay(28, weight: .bold)
    static let cardTitle = reflexDisplay(20, weight: .bold)
    // Card meta per the locked mosaic grid. Mock CSS px are set on a 320px
    // phone; iPhone points are 393 wide, so mock sizes scale by 393/320
    // (mock 11.5/12px -> 14/15pt) to look identical to the preview.
    static let productName = reflexBody(14, weight: .semibold)
    static let productPrice = reflexBody(15, weight: .bold)
    static let caption = reflexBody(12, weight: .regular)
    static let buttonText = reflexBody(15, weight: .semibold)
    static let tabLabel = reflexBody(10, weight: .medium)
}

// MARK: - Wordmark
/// The REFLEX wordmark: system Black Italic with tight tracking on white.
/// Header size is ~27pt; the launch screen uses a larger cut.
public struct ReflexWordmark: View {
    private let size: CGFloat

    public init(size: CGFloat = 33) {
        // Mock header wordmark is 27px on a 320px-wide phone; 33pt matches
        // that proportion on a 393pt iPhone.
        self.size = size
    }

    public var body: some View {
        Text("REFLEX")
            .font(.reflexWordmark(size))
            .kerning(size * -0.02)
            .foregroundColor(.textPrimary)
            .accessibilityLabel("REFLEX")
    }
}

// MARK: - Text Styles
public extension View {
    func heroTextStyle() -> some View {
        self
            .font(.heroTitle)
            .foregroundColor(.reflexWhite)
            .tracking(2)
    }

    func sectionTitleStyle() -> some View {
        self
            .font(.sectionTitle)
            .foregroundColor(.textPrimary)
            .tracking(1)
    }

    func productNameStyle() -> some View {
        self
            .font(.productName)
            .foregroundColor(.textPrimary)
            .lineLimit(2)
    }

    func priceStyle() -> some View {
        self
            .font(.productPrice)
            .foregroundColor(.textPrimary)
    }

    func salePriceStyle() -> some View {
        self
            .font(.productPrice)
            .foregroundColor(.sale)
    }
}

// MARK: - Dynamic Type View Modifiers
public extension View {
    /// Limits Dynamic Type scaling to prevent extreme sizes while still supporting accessibility
    /// Use on containers where layout could break with very large fonts
    func limitDynamicType(_ range: ClosedRange<DynamicTypeSize> = .xSmall ... .xxxLarge) -> some View {
        self.dynamicTypeSize(range)
    }

    /// Standard limit for most UI - allows generous scaling but prevents layout breaks
    func standardDynamicTypeLimit() -> some View {
        self.dynamicTypeSize(.xSmall ... .accessibility2)
    }

    /// Compact limit for space-constrained areas (tab bar, badges, etc.)
    func compactDynamicTypeLimit() -> some View {
        self.dynamicTypeSize(.xSmall ... .large)
    }
}

// MARK: - Usage Note
// To use Dynamic Type in views, add a @StateObject or local property:
//   @State private var sizes = DynamicTypeSizes()
// Then use: .font(.reflexDisplay(sizes.heroTitle))
//
// For simpler cases, use the built-in .font(.title) etc. which auto-scale
