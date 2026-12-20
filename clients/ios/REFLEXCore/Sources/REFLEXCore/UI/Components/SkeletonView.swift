import SwiftUI

// MARK: - Skeleton View
/// A shimmer loading placeholder that indicates content is loading
public struct SkeletonView: View {
    public var cornerRadius: CGFloat = CornerRadius.medium

    @State private var isAnimating = false

    public init(cornerRadius: CGFloat = CornerRadius.medium) {
        self.cornerRadius = cornerRadius
    }

    public var body: some View {
        GeometryReader { geometry in
            RoundedRectangle(cornerRadius: cornerRadius)
                .fill(Color.reflexLightGray)
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .fill(
                            LinearGradient(
                                gradient: Gradient(colors: [
                                    .clear,
                                    Color.textPrimary.opacity(0.06),
                                    .clear
                                ]),
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .offset(x: isAnimating ? geometry.size.width : -geometry.size.width)
                )
                .clipped()
        }
        .onAppear {
            withAnimation(
                .linear(duration: 1.5)
                .repeatForever(autoreverses: false)
            ) {
                isAnimating = true
            }
        }
        .accessibilityLabel("Уншиж байна")
        .accessibilityAddTraits(.updatesFrequently)
    }
}

// MARK: - Skeleton Modifiers
public extension View {
    /// Applies a skeleton shimmer effect when loading
    func skeleton(isLoading: Bool, cornerRadius: CGFloat = CornerRadius.medium) -> some View {
        self.modifier(SkeletonModifier(isLoading: isLoading, cornerRadius: cornerRadius))
    }
}

public struct SkeletonModifier: ViewModifier {
    public let isLoading: Bool
    public let cornerRadius: CGFloat

    public func body(content: Content) -> some View {
        if isLoading {
            content
                .hidden()
                .overlay(
                    SkeletonView(cornerRadius: cornerRadius)
                )
        } else {
            content
        }
    }
}

// MARK: - Product Card Skeleton
/// Skeleton placeholder for product cards in the grid
public struct ProductCardSkeleton: View {
    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            // Image placeholder
            SkeletonView(cornerRadius: CornerRadius.medium)
                .aspectRatio(3/4, contentMode: .fit)

            // Product name placeholder
            SkeletonView(cornerRadius: CornerRadius.small)
                .frame(height: 16)

            // Price placeholder
            SkeletonView(cornerRadius: CornerRadius.small)
                .frame(width: 80, height: 14)
        }
    }
}

// MARK: - Product Grid Skeleton
/// A grid of skeleton cards for loading states
public struct ProductGridSkeleton: View {
    public let columns: Int
    public let rows: Int

    public init(columns: Int = 2, rows: Int = 3) {
        self.columns = columns
        self.rows = rows
    }

    private var gridColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: Spacing.gridSpacing), count: columns)
    }

    public var body: some View {
        LazyVGrid(columns: gridColumns, spacing: Spacing.gridSpacing) {
            ForEach(0..<(columns * rows), id: \.self) { index in
                ProductCardSkeleton()
                    .opacity(animationOpacity(for: index))
            }
        }
        .padding(.horizontal, Spacing.screenPadding)
    }

    private func animationOpacity(for index: Int) -> Double {
        // Staggered opacity for visual interest
        let baseOpacity = 0.7
        let variation = Double(index % 3) * 0.1
        return baseOpacity + variation
    }
}

// MARK: - Text Skeleton
/// A skeleton placeholder for text lines
public struct TextSkeleton: View {
    public var width: CGFloat? = nil
    public var height: CGFloat = 14

    public init(width: CGFloat? = nil, height: CGFloat = 14) {
        self.width = width
        self.height = height
    }

    public var body: some View {
        SkeletonView(cornerRadius: CornerRadius.small)
            .frame(width: width, height: height)
    }
}

// MARK: - Circle Skeleton
/// A circular skeleton placeholder (for avatars, icons)
public struct CircleSkeleton: View {
    public var size: CGFloat = 44

    @State private var isAnimating = false

    public init(size: CGFloat = 44) {
        self.size = size
    }

    public var body: some View {
        Circle()
            .fill(Color.reflexLightGray)
            .frame(width: size, height: size)
            .overlay(
                Circle()
                    .fill(
                        LinearGradient(
                            gradient: Gradient(colors: [
                                .clear,
                                Color.textPrimary.opacity(0.06),
                                .clear
                            ]),
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .offset(x: isAnimating ? size : -size)
            )
            .clipShape(Circle())
            .onAppear {
                withAnimation(
                    .linear(duration: 1.5)
                    .repeatForever(autoreverses: false)
                ) {
                    isAnimating = true
                }
            }
    }
}

// MARK: - Home Section Skeleton
/// Skeleton for home page product sections
public struct HomeSectionSkeleton: View {
    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            // Section header
            HStack {
                TextSkeleton(width: 120, height: 20)
                Spacer()
                TextSkeleton(width: 60, height: 14)
            }
            .padding(.horizontal, Spacing.screenPadding)

            // Horizontal product scroll
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Spacing.sm) {
                    ForEach(0..<4, id: \.self) { _ in
                        VStack(alignment: .leading, spacing: Spacing.xs) {
                            SkeletonView(cornerRadius: CornerRadius.medium)
                                .frame(width: 140, height: 180)

                            TextSkeleton(width: 100, height: 14)
                            TextSkeleton(width: 60, height: 12)
                        }
                    }
                }
                .padding(.horizontal, Spacing.screenPadding)
            }
        }
    }
}

// MARK: - Preview
#Preview("Skeletons") {
    ScrollView {
        VStack(spacing: 32) {
            // Product Card Skeleton
            Text("Product Card Skeleton")
                .font(.headline)
            ProductCardSkeleton()
                .frame(width: 160)

            Divider()

            // Product Grid Skeleton
            Text("Product Grid Skeleton")
                .font(.headline)
            ProductGridSkeleton(columns: 2, rows: 2)

            Divider()

            // Home Section Skeleton
            Text("Home Section Skeleton")
                .font(.headline)
            HomeSectionSkeleton()

            Divider()

            // Individual elements
            Text("Individual Elements")
                .font(.headline)
            HStack(spacing: 16) {
                CircleSkeleton(size: 50)
                VStack(alignment: .leading, spacing: 8) {
                    TextSkeleton(width: 120, height: 16)
                    TextSkeleton(width: 80, height: 12)
                }
            }
        }
        .padding()
    }
}
