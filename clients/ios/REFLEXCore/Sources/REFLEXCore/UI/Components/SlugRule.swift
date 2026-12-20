import SwiftUI

/// Slug rule — the 28×2 section mark of the REFLEX brand,
/// placed under section titles.
public struct SlugRule: View {
    public init() {}

    public var body: some View {
        Capsule()
            .fill(Color.textPrimary)
            .frame(width: 28, height: 2)
    }
}
