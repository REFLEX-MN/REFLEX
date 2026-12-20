import SwiftUI

/// Safe-area wrapper for sticky bottom actions with an opaque footer background.
public struct BottomActionInset<Content: View>: View {
    private let horizontalPadding: CGFloat
    private let topPadding: CGFloat
    private let bottomPadding: CGFloat
    private let backgroundColor: Color
    private let showsTopShadow: Bool
    private let content: Content

    public init(
        horizontalPadding: CGFloat = Spacing.screenPadding,
        topPadding: CGFloat = Spacing.sm,
        bottomPadding: CGFloat = Spacing.sm,
        backgroundColor: Color = .clear,
        showsTopShadow: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        self.horizontalPadding = horizontalPadding
        self.topPadding = topPadding
        self.bottomPadding = bottomPadding
        self.backgroundColor = backgroundColor
        self.showsTopShadow = showsTopShadow
        self.content = content()
    }

    public var body: some View {
        content
            .frame(maxWidth: .infinity)
            .padding(.horizontal, horizontalPadding)
            .padding(.top, topPadding)
            .padding(.bottom, bottomPadding)
            .background {
                backgroundColor
                    .ignoresSafeArea(edges: .bottom)
                    .shadow(
                        color: showsTopShadow ? .black.opacity(0.05) : .clear,
                        radius: showsTopShadow ? 10 : 0,
                        y: showsTopShadow ? -5 : 0
                    )
            }
    }
}
