import SwiftUI
import UIKit
import REFLEXCore

struct AdminSearchField: View {
    let title: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: Spacing.sm) {
            Image(systemName: "magnifyingglass")
                .font(.reflexBody(16, weight: .medium))
                .foregroundColor(.adminTextSecondary)

            TextField(title, text: $text)
                .font(.reflexBody(16))
                .foregroundColor(.adminTextPrimary)
        }
        .padding(.horizontal, Spacing.md)
        .frame(minHeight: 48)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.adminSurface)
        )
    }
}

/// Mongolian stand-in for SwiftUI's `EditButton`, which always says
/// "Edit"/"Done" because iOS has no Mongolian system strings. Toggles the
/// same `editMode` environment value, so drag-to-reorder lists work as before.
struct AdminEditButton: View {
    @Environment(\.editMode) private var editMode

    var body: some View {
        let isEditing = editMode?.wrappedValue.isEditing == true
        Button(isEditing ? "Дуусгах" : "Засах") {
            withAnimation {
                editMode?.wrappedValue = isEditing ? .inactive : .active
            }
        }
    }
}

struct AdminCenteredLoadingView: View {
    var title: String? = nil

    var body: some View {
        VStack(spacing: Spacing.sm) {
            ProgressView()
            if let title {
                Text(title)
                    .font(.reflexBody(16))
                    .foregroundColor(.adminTextSecondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct AdminEmptyStateView: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: Spacing.md) {
            Image(systemName: icon)
                .font(.reflexDisplay(44, weight: .light))
                .foregroundColor(.adminTextSecondary)

            Text(title)
                .font(.reflexBody(16, weight: .medium))
                .foregroundColor(.adminTextPrimary)

            Text(message)
                .font(.reflexBody(16))
                .foregroundColor(.adminTextSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, Spacing.screenPadding)
    }
}

struct AdminErrorStateView: View {
    let title: String
    let message: String
    var retryTitle = "Дахин оролдох"
    let action: () -> Void

    var body: some View {
        VStack(spacing: Spacing.md) {
            Image(systemName: "exclamationmark.triangle")
                .font(.reflexDisplay(40, weight: .light))
                .foregroundColor(.adminAmber)

            Text(title)
                .font(.reflexBody(16, weight: .medium))
                .foregroundColor(.adminTextPrimary)

            Text(message)
                .font(.reflexBody(16))
                .foregroundColor(.adminTextSecondary)
                .multilineTextAlignment(.center)

            AdminPrimaryButton(title: retryTitle, action: action)
            .frame(maxWidth: 220)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, Spacing.screenPadding)
    }
}

struct AdminPrimaryButton: View {
    let title: String
    let action: () -> Void
    var isLoading = false
    var isDisabled = false

    // Primary CTA: white fill/black label in dark mode, inverted (black
    // fill/white label) in light mode.
    var body: some View {
        Button(action: action) {
            HStack {
                if isLoading {
                    ProgressView()
                        .tint(.adminOnAccent)
                }

                Text(title)
                    .font(.reflexBody(17, weight: .bold))
            }
            .foregroundColor(isDisabled ? .adminBackground : .adminOnAccent)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 54)
            .background(
                RoundedRectangle(cornerRadius: CornerRadius.medium)
                    .fill(isDisabled ? Color.adminTextSecondary : Color.adminAccent)
            )
        }
        .buttonStyle(.plain)
        .disabled(isDisabled || isLoading)
    }
}

struct AdminSectionLabel: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.reflexBody(16, weight: .semibold))
            .foregroundColor(.adminTextSecondary)
            .tracking(2)
    }
}

// Underline-style form field (v2.1): small tracked-caps label above the
// value, hairline underline instead of a boxy fill. The icon parameter is
// kept for call-site compatibility but no longer rendered.
struct AdminFormTextField: View {
    let placeholder: String
    @Binding var text: String
    var icon: String = ""
    var keyboardType: UIKeyboardType = .default
    var isMultiline = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(placeholder.uppercased())
                .font(.reflexBody(10, weight: .semibold))
                .tracking(1.6)
                .foregroundColor(.adminTextSecondary)

            Group {
                if isMultiline {
                    TextField("", text: $text, axis: .vertical)
                        .accessibilityLabel(placeholder)
                        .lineLimit(3...6)
                } else {
                    TextField("", text: $text)
                        .accessibilityLabel(placeholder)
                        .keyboardType(keyboardType)
                }
            }
            .font(.reflexBody(17, weight: .medium))
            .foregroundColor(.adminTextPrimary)
            .padding(.vertical, Spacing.xs)

            Rectangle()
                .fill(Color.adminHairline)
                .frame(height: 1)
        }
    }
}

struct AdminTagBadge: View {
    let text: String
    let color: Color

    var body: some View {
        // One unbreakable piece: long labels move to the next row instead of
        // splitting mid-word ("Онцло / х").
        Text(text)
            .font(.reflexBody(16, weight: .bold))
            .foregroundColor(color)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
    }
}

struct AdminRoleBadge: View {
    let role: UserRole

    private var color: Color {
        switch role {
        case .admin: return .purple
        case .staff: return .blue
        case .customer: return .adminRed
        }
    }

    var body: some View {
        Text(role.displayName)
            .font(.reflexBody(10, weight: .semibold))
            .foregroundColor(color)
            .padding(.horizontal, Spacing.xs)
            .padding(.vertical, 4)
            .background(Capsule().fill(color.opacity(0.12)))
    }
}

struct AdminInfoRow: View {
    let icon: String
    let title: String
    let value: String
    var action: (() -> Void)? = nil

    var body: some View {
        Button(action: { action?() }) {
            HStack(spacing: Spacing.md) {
                Image(systemName: icon)
                    .font(.reflexBody(16, weight: .medium))
                    .foregroundColor(.adminTextSecondary)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.reflexBody(11, weight: .medium))
                        .foregroundColor(.adminTextSecondary)
                    Text(value)
                        .font(.reflexBody(16))
                        .foregroundColor(.adminTextPrimary)
                        .multilineTextAlignment(.leading)
                }

                Spacer()

                if action != nil {
                    Image(systemName: "chevron.right")
                        .font(.reflexBody(12, weight: .medium))
                        .foregroundColor(.adminTextSecondary)
                }
            }
            .padding(.horizontal, Spacing.md)
            .padding(.vertical, Spacing.sm)
        }
        .buttonStyle(.plain)
        .disabled(action == nil)
    }
}

struct AdminMiniStatCard: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text(title)
                .font(.reflexBody(11, weight: .medium))
                .foregroundColor(.adminTextSecondary)

            Text(value)
                .font(.reflexBody(16, weight: .semibold))
                .foregroundColor(.adminTextPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.adminSurface)
        )
    }
}
