import SwiftUI
import REFLEXCore

/// Mock dim ink #555: chevron glyphs and other tertiary marks. Fixed value —
/// the mock only locks the dark scheme, and #555 still reads fine on white.
private let dimInk = Color(white: 1.0 / 3.0)

// MARK: - Simple Profile Header
struct SimpleProfileHeader: View {
    var body: some View {
        Text("Тавтай морил")
            .font(.reflexDisplay(24, weight: .bold))
            .foregroundColor(.textPrimary)
            .padding(.vertical, Spacing.lg)
    }
}

// MARK: - Profile Menu Section
/// Mock .lrow list: flat full-width rows split by hairlines, no icons, no
/// grouped card chrome. The tiny caps label sits above the first hairline.
struct ProfileMenuSection: View {
    let title: String?
    let items: [ProfileMenuItem]
    /// Mock: only the first row run on a screen carries a top hairline
    /// (.lrow border-top); later runs sit under their own small gap.
    var showsTopHairline = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                SectionCapsLabel(text: title)
            }

            VStack(spacing: 0) {
                ForEach(items.indices, id: \.self) { index in
                    ProfileMenuRow(item: items[index])
                }
            }
            .overlay(alignment: .top) {
                if showsTopHairline {
                    Rectangle().fill(Color.hairline).frame(height: 1)
                }
            }
        }
    }
}

/// Mock .sec: tiny caps label, 10px→12pt regular #9A9A9A, 0.1em tracking,
/// sitting 20pt under the previous hairline with 10pt to the rows below.
struct SectionCapsLabel: View {
    let text: String

    var body: some View {
        // Paddings absorb the mock's line-height 1.5 leading so the strip
        // measures the mock's 48pt hairline-to-row.
        Text(text)
            .font(.reflexBody(12))
            .foregroundColor(.textSecondary)
            .tracking(1.2)
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.top, 22)
            .padding(.bottom, 12)
    }
}

// MARK: - Profile Menu Item
struct ProfileMenuItem: Identifiable {
    let id = UUID()
    let icon: String
    let title: String
    var subtitle: String? = nil
    var badge: Int? = nil
    var destination: AnyView? = nil
    var onTap: (() -> Void)? = nil
}

struct ProfileMenuRow: View {
    let item: ProfileMenuItem

    var body: some View {
        Group {
            if let destination = item.destination {
                NavigationLink {
                    destination
                } label: {
                    menuContent
                }
                .simultaneousGesture(
                    TapGesture().onEnded {
                        item.onTap?()
                    }
                )
            } else {
                Button {
                    item.onTap?()
                } label: {
                    menuContent
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var menuContent: some View {
        // Mock .lrow: "Захиалгууд · #24081 хүргэлтэнд ›" — title 13.5px→16.5pt
        // with the status/count inline in quiet gray 11px→13.5pt, full-bleed
        // hairline below, #555 chevron, no icon.
        HStack(spacing: Spacing.xxs) {
            Text(item.title)
                .font(.reflexBody(16.5))
                .foregroundColor(.textPrimary)
                .lineLimit(1)

            if let subtitle = item.subtitle {
                Text("· \(subtitle)")
                    .font(.reflexBody(13.5))
                    .foregroundColor(.textSecondary)
                    .lineLimit(1)
            } else if let badge = item.badge, badge > 0 {
                Text("· \(badge)")
                    .font(.reflexBody(13.5))
                    .foregroundColor(.textSecondary)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(dimInk)
        }
        .padding(.horizontal, Spacing.screenPadding)
        // 19pt, not the CSS 13px×1.228: the mock's line-height 1.5 leading
        // goes into the padding so the row measures the mock's 58pt.
        .padding(.vertical, 19)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.hairline).frame(height: 1)
        }
        .contentShape(Rectangle())
    }
}

// MARK: - Stock Alerts (Мэдэгдэл хүлээж буй)

/// One row of the mock's "Мэдэгдэл хүлээж буй" list. Armed alerts show
/// Идэвхтэй with the red dot; fired ones show "Ирсэн · MM.dd" and open
/// the product.
struct StockAlertLine: Identifiable {
    let id: String
    let product: Product
    let size: String
    let isArrived: Bool
    let arrivedAt: Date?
}

struct StockAlertsSection: View {
    let lines: [StockAlertLine]

    var body: some View {
        // Mock: no hairline between the caps label and the first alert row —
        // the label hangs under the previous row's hairline.
        VStack(alignment: .leading, spacing: 0) {
            SectionCapsLabel(text: "МЭДЭГДЭЛ ХҮЛЭЭЖ БУЙ")

            VStack(spacing: 0) {
                ForEach(lines) { line in
                    ProfileStockAlertRow(line: line)
                }
            }
        }
    }
}

private struct ProfileStockAlertRow: View {
    let line: StockAlertLine

    var body: some View {
        if line.isArrived {
            NavigationLink(destination: ProductDetailView(product: line.product)) {
                rowContent
            }
            .buttonStyle(.plain)
        } else {
            rowContent
        }
    }

    // Mock .alertline: "Name · size" 12.5px→15.5pt over a quiet status line
    // 10.5px→13pt, full-bleed hairline below; small red ● while armed,
    // #555 chevron once arrived.
    private var rowContent: some View {
        HStack(spacing: Spacing.sm) {
            VStack(alignment: .leading, spacing: 3) {
                Text("\(line.product.name) · \(line.size)")
                    .font(.reflexBody(15.5))
                    .foregroundColor(.textPrimary)
                    .lineLimit(1)

                Text(statusText)
                    .font(.reflexBody(13))
                    .foregroundColor(.textSecondary)
            }

            Spacer()

            if line.isArrived {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(dimInk)
            } else {
                Circle()
                    .fill(Color.brandRed)
                    .frame(width: 6, height: 6)
            }
        }
        .padding(.horizontal, Spacing.screenPadding)
        // 16pt (not 11px×1.228): mock line-height leading folded in so the
        // row measures the mock's 69pt.
        .padding(.vertical, 16)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.hairline).frame(height: 1)
        }
        .contentShape(Rectangle())
    }

    private var statusText: String {
        guard line.isArrived else { return "Идэвхтэй" }
        guard let arrivedAt = line.arrivedAt else { return "Ирсэн" }
        let formatter = DateFormatter()
        formatter.dateFormat = "MM.dd"
        return "Ирсэн · \(formatter.string(from: arrivedAt))"
    }
}

// MARK: - Sign Out Button
struct SignOutButton: View {
    let action: () -> Void

    var body: some View {
        // Mock's Гарах: a plain hairline row whose label is the small gray
        // .n style (11px→13.5pt), not a full-size row title.
        Button(action: action) {
            HStack {
                Text("Гарах")
                    .font(.reflexBody(13.5))
                    .foregroundColor(.textSecondary)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(dimInk)
            }
            .padding(.horizontal, Spacing.screenPadding)
            // 21pt: same 58pt row as the .lrow rows despite the smaller label.
            .padding(.vertical, 21)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color.hairline).frame(height: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Delete Account Button
struct DeleteAccountButton: View {
    let isLoading: Bool
    let action: () -> Void

    var body: some View {
        // Same flat gray row treatment as Гарах.
        Button(action: action) {
            HStack {
                Text(isLoading ? "Устгаж байна..." : "Бүртгэл устгах")
                    .font(.reflexBody(13.5))
                    .foregroundColor(.textSecondary)

                Spacer()

                if isLoading {
                    ProgressView()
                        .tint(.textSecondary)
                } else {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(dimInk)
                }
            }
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.vertical, 21)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color.hairline).frame(height: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isLoading)
    }
}

// MARK: - Auth View
struct AuthView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        PhoneOTPView(
            mode: .login,
            onSuccess: { user in
                AnalyticsService.trackLogin()
                AnalyticsService.setUserProperties(userId: user.id, isAdmin: user.role == .admin)
                appState.onUserLogin(user: user)
                dismiss()
            },
            onCancel: {
                dismiss()
            }
        )
    }
}

// MARK: - Login Prompt Header
struct LoginPromptHeader: View {
    let onLogin: () -> Void

    var body: some View {
        VStack(spacing: Spacing.md) {
            Text("Тавтай морил")
                .font(.reflexDisplay(24, weight: .bold))
                .foregroundColor(.textPrimary)

            Text("Захиалгаа хянах, хаягаа хадгалахын тулд нэвтэрнэ үү")
                .font(.reflexBody(14))
                .foregroundColor(.textSecondary)
                .multilineTextAlignment(.center)

            Button(action: onLogin) {
                // Sharp white CTA (mock .cta): no rounded chrome.
                // CTA render truth: 17pt regular in a ~58pt bar (the mock's
                // `.cta` font shorthand is invalid CSS; the render inherits
                // 14px/1.5 regular).
                Text("Нэвтрэх")
                    .font(.reflexBody(17))
                    .foregroundColor(.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 19)
                    .background(Rectangle().fill(Color.accent))
            }
        }
        .padding(.horizontal, Spacing.screenPadding)
        .padding(.vertical, Spacing.lg)
    }
}

// MARK: - Authenticated Profile Header
struct AuthenticatedProfileHeader: View {
    let user: User?

    var body: some View {
        VStack(spacing: Spacing.sm) {
            // Phone number
            Text(formatPhone(user?.phone) ?? "Хэрэглэгч")
                .font(.reflexBody(18, weight: .medium))
                .foregroundColor(.textPrimary)
        }
        .padding(.vertical, Spacing.lg)
    }

    private func formatPhone(_ phone: String?) -> String? {
        guard let phone = phone else { return nil }
        // Remove +976 prefix for display
        let cleaned = phone.replacingOccurrences(of: "+976", with: "")
        if cleaned.count == 8 {
            return "\(cleaned.prefix(4)) \(cleaned.suffix(4))"
        }
        return phone
    }
}

// MARK: - Auth TextField
struct AuthTextField: View {
    let placeholder: String
    @Binding var text: String
    let icon: String
    var keyboardType: UIKeyboardType = .default
    var isSecure: Bool = false

    var body: some View {
        HStack(spacing: Spacing.sm) {
            Image(systemName: icon)
                .font(.system(size: 16))
                .foregroundColor(.textSecondary)
                .frame(width: 24)

            if isSecure {
                SecureField(placeholder, text: $text)
                    .font(.reflexBody(15))
            } else {
                TextField(placeholder, text: $text)
                    .font(.reflexBody(15))
                    .keyboardType(keyboardType)
                    .textInputAutocapitalization(.never)
            }
        }
        .padding(Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.backgroundSecondary)
        )
    }
}
