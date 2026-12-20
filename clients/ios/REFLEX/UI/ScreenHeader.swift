import SwiftUI
import REFLEXCore

/// Plain leading nav button (chevron/xmark) with the iOS 26 glass circle
/// stripped — the mock has no floating chrome discs.
struct PlainNavButton: ToolbarContent {
    var systemName: String = "chevron.left"
    var accessibilityLabel: String = "Буцах"
    let action: () -> Void

    var body: some ToolbarContent {
        if #available(iOS 26.0, *) {
            ToolbarItem(placement: .navigationBarLeading) { button }
                .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .navigationBarLeading) { button }
        }
    }

    private var button: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(.textPrimary)
        }
        .accessibilityLabel(accessibilityLabel)
    }
}

/// Mock .hdr: left-aligned heavy screen title with an optional quiet gray
/// note at the trailing edge ("Сагс · 2 бараа"). Replaces centered
/// navigation-bar titles on tab roots.
struct ScreenHeader: View {
    let title: String
    var note: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.reflexHeavy(20))
                .foregroundColor(.textPrimary)

            Spacer()

            if let note {
                Text(note)
                    .font(.reflexBody(13.5))
                    .foregroundColor(.textSecondary)
            }
        }
        .padding(.horizontal, Spacing.screenPadding)
        // Mock .hdr strip is 50px → 61pt; the line-height leading is folded
        // into the paddings.
        .padding(.top, 23)
        .padding(.bottom, 14)
        .accessibilityAddTraits(.isHeader)
    }
}
