import SwiftUI

public struct OfflineBanner: View {
    public var body: some View {
        HStack(spacing: Spacing.sm) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 14, weight: .medium))

            Text("Интернэт холболт байхгүй")
                .font(.reflexBody(13, weight: .medium))
        }
        .foregroundColor(.textPrimary)
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.sm)
        .background(Color.reflexLightGray) // status banner, not a red surface (v2.1)
    }
}

public struct OfflineBannerModifier: ViewModifier {
    public let isOffline: Bool

    public func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .top, spacing: 0) {
                if isOffline {
                    OfflineBanner()
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isOffline)
    }
}

public extension View {
    func offlineBanner(isOffline: Bool) -> some View {
        modifier(OfflineBannerModifier(isOffline: isOffline))
    }
}

#Preview {
    VStack {
        OfflineBanner()
        Spacer()
    }
}
