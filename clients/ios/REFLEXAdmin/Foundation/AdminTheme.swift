import SwiftUI
import REFLEXCore

// MARK: - Appearance setting

/// Гадаад төрх: the admin app is themeable (the customer app stays forced
/// dark). Persisted in UserDefaults; default follows the system.
enum AdminAppearance: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "Систем"
        case .light: return "Цайвар"
        case .dark: return "Бараан"
        }
    }

    /// nil = follow the system.
    var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    static let storageKey = "admin.appearance"

    static func loadStored() -> AdminAppearance {
        UserDefaults.standard.string(forKey: storageKey)
            .flatMap(AdminAppearance.init(rawValue:)) ?? .system
    }

    func store() {
        UserDefaults.standard.set(rawValue, forKey: Self.storageKey)
    }
}

// MARK: - Adaptive semantic tokens

// Admin v2.1 theme. The customer app owns the static dark tokens in
// REFLEXCore; the admin app has its own semantic layer that adapts to
// light/dark. Dark keeps the v2.1 values (true black, white text, #1F1F1F
// hairlines); light inverts the ink and CTA (black buttons, white labels).
// Views must consume these tokens instead of core's static ones or raw
// .white/.black.
extension Color {
    /// Adaptive helper: dark value first (the admin default), light second.
    fileprivate init(dark: UIColor, light: UIColor) {
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .light ? light : dark
        })
    }

    /// #E10600 — the v2 signal red, identical in both schemes. Used for
    /// sale/status words and the new-order spine, never as chrome.
    static let adminRed = Color(red: 225/255, green: 6/255, blue: 0/255)

    /// Screen background: #000 dark / #FFF light.
    static let adminBackground = Color(dark: .black, light: .white)
    /// Elevated surface (sheets, input fills that stay boxy): #0A0A0A / #F5F5F5.
    static let adminSurface = Color(
        dark: UIColor(red: 10/255, green: 10/255, blue: 10/255, alpha: 1),
        light: UIColor(red: 245/255, green: 245/255, blue: 245/255, alpha: 1)
    )
    /// Primary ink: white / black.
    static let adminTextPrimary = Color(dark: .white, light: .black)
    /// Secondary ink: #9A9A9A / #6B6B6B.
    static let adminTextSecondary = Color(
        dark: UIColor(red: 154/255, green: 154/255, blue: 154/255, alpha: 1),
        light: UIColor(red: 107/255, green: 107/255, blue: 107/255, alpha: 1)
    )
    /// Hairline separators: #1F1F1F / #ECECEC.
    static let adminHairline = Color(
        dark: UIColor(red: 31/255, green: 31/255, blue: 31/255, alpha: 1),
        light: UIColor(red: 236/255, green: 236/255, blue: 236/255, alpha: 1)
    )
    /// Primary CTA fill: white / black (inverted CTA in light mode).
    static let adminAccent = Color(dark: .white, light: .black)
    /// Ink on the primary CTA fill: black / white.
    static let adminOnAccent = Color(dark: .black, light: .white)
    /// Shipping/warning amber, darkened in light mode so it stays legible
    /// on white.
    static let adminAmber = Color(
        dark: UIColor(red: 1, green: 149/255, blue: 0, alpha: 1),
        light: UIColor(red: 178/255, green: 98/255, blue: 0, alpha: 1)
    )
    /// Success green, darkened in light mode.
    static let adminSuccess = Color(
        dark: UIColor(red: 52/255, green: 199/255, blue: 89/255, alpha: 1),
        light: UIColor(red: 30/255, green: 142/255, blue: 62/255, alpha: 1)
    )
}

// MARK: - Order status presentation

/// Order status presentation used across the admin app: short Mongolian
/// words plus a high-contrast color. Status is always conveyed by the word;
/// the color only reinforces it. The same colors feed the row spine.
enum AdminOrderStatusStyle {
    static func label(for status: OrderStatus) -> String {
        switch status {
        case .pending: return "Шинэ"
        case .confirmed: return "Баталгаажсан"
        case .processing: return "Бэлтгэж байна"
        case .shipped: return "Хүргэлтэнд"
        case .delivered: return "Дууссан"
        case .cancelled: return "Цуцалсан"
        }
    }

    static func color(for status: OrderStatus) -> Color {
        switch status {
        case .pending: return .adminRed
        case .confirmed: return .adminTextPrimary
        case .processing: return .adminAmber
        case .shipped: return .adminAmber
        case .delivered: return .adminSuccess
        case .cancelled: return .adminTextSecondary
        }
    }

    /// Left-edge spine color for list rows: red = new, ink = confirmed,
    /// amber = shipping, hairline = terminal.
    static func spineColor(for status: OrderStatus) -> Color {
        switch status {
        case .pending: return .adminRed
        case .confirmed, .processing: return .adminTextPrimary
        case .shipped: return .adminAmber
        case .delivered, .cancelled: return .adminHairline
        }
    }
}

// MARK: - Shared order flow logic

/// The one action that moves an order to its next state. Shared by the
/// detail screen's primary button and the inline list-row action so the two
/// can never disagree.
enum AdminOrderFlow {
    /// A confirmed order with preorder items waits for the goods first:
    /// "Бараа ирсэн" moves it to processing, which the backend treats as
    /// goods-arrived and queues the courier. Other orders ship directly.
    static func nextStep(
        for status: OrderStatus,
        hasPreorderItems: Bool = false
    ) -> (title: String, status: OrderStatus)? {
        switch status {
        case .pending: return ("БАТАЛГААЖУУЛАХ", .confirmed)
        case .confirmed where hasPreorderItems: return ("БАРАА ИРСЭН", .processing)
        case .confirmed, .processing: return ("ХҮРГЭЛТЭНД ГАРГАХ", .shipped)
        case .shipped: return ("ХҮРГЭГДСЭН ГЭЖ ДУУСГАХ", .delivered)
        case .delivered, .cancelled: return nil
        }
    }

    /// QPay orders must be paid before fulfillment (the server rejects
    /// otherwise), so actions are disabled with a reason instead.
    static func isBlockedByUnpaidQPay(paymentMethod: String, paymentStatus: PaymentStatus) -> Bool {
        paymentMethod.lowercased() == "qpay" && paymentStatus != .paid
    }

    static let unpaidQPayReason = "Төлбөр төлөгдөөгүй байна. Төлбөр төлөгдсөний дараа захиалгыг урагшлуулна."

    /// Short mark for orders that hold preorder items (goods arrive later).
    static let preorderLabel = "Урьдчилсан захиалга"
}

extension AdminOrder {
    /// True when any line was bought as a preorder.
    var hasPreorderItems: Bool {
        items.contains(where: \.preorder)
    }
}

// MARK: - Masthead

/// "REFLEX ADMIN" masthead for top-level screens: 900-italic wordmark,
/// tracked ADMIN caption, signed-in name on the right.
struct AdminMasthead: View {
    @Environment(AdminAppState.self) private var appState

    private var signedInLabel: String? {
        guard let user = appState.currentUser else { return nil }
        let name = (user.fullName?.isEmpty == false ? user.fullName : user.phone) ?? ""
        let role = user.role.displayName.lowercased()
        return name.isEmpty ? role : "\(name) · \(role)"
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text("REFLEX")
                .font(.reflexWordmark(17))
                .foregroundColor(.adminTextPrimary)

            Text("ADMIN")
                .font(.reflexBody(9, weight: .semibold))
                .tracking(3)
                .foregroundColor(.adminTextSecondary)

            Spacer()

            if let signedInLabel {
                Text(signedInLabel)
                    .font(.reflexBody(11))
                    .foregroundColor(.adminTextSecondary)
                    .lineLimit(1)
            }
        }
    }
}

/// Big screen title under the masthead (26pt heavy), with an optional quiet
/// note next to it ("өнөөдөр 12").
struct AdminScreenTitle: View {
    let title: String
    var note: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
            Text(title)
                .font(.reflexBody(26, weight: .heavy))
                .foregroundColor(.adminTextPrimary)

            if let note {
                Text(note)
                    .font(.reflexBody(12))
                    .foregroundColor(.adminTextSecondary)
            }

            Spacer(minLength: 0)
        }
    }
}

// MARK: - Small shared pieces

/// Full-width secondary action: hairline outline, primary-ink label.
/// (The filled primary CTA is `AdminPrimaryButton` in AdminUIComponents.)
struct AdminBigOutlineButton: View {
    let title: String
    var titleColor: Color = .adminTextPrimary
    var isLoading = false
    var isDisabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.sm) {
                if isLoading {
                    ProgressView()
                        .tint(titleColor)
                }
                Text(title)
                    .font(.reflexBody(16, weight: .semibold))
            }
            .foregroundColor(isDisabled ? .adminTextSecondary : titleColor)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 52)
            .background(
                RoundedRectangle(cornerRadius: CornerRadius.medium)
                    .stroke(Color.adminTextSecondary.opacity(isDisabled ? 0.4 : 0.8), lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
        .disabled(isDisabled || isLoading)
    }
}

/// 1px hairline separator used instead of card chrome.
struct AdminHairline: View {
    var body: some View {
        Rectangle()
            .fill(Color.adminHairline)
            .frame(height: 1)
    }
}

/// Section title: 20pt primary ink, replaces the old small gray tracking
/// labels for primary screen sections.
struct AdminScreenSectionTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.reflexBody(20, weight: .bold))
            .foregroundColor(.adminTextPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Small tracked-caps status word ("ШИНЭ · ТӨЛӨГДСӨН" style).
struct AdminStatusCaps: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text.uppercased())
            .font(.reflexBody(11, weight: .bold))
            .tracking(1.4)
            .foregroundColor(color)
    }
}

/// Red left-spine note used for the active-sale indicator instead of boxy
/// borders: tracked red caps line plus a detail line.
struct AdminSaleSpineNote: View {
    let caption: String
    let detail: Text

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(caption)
                .font(.reflexBody(11, weight: .bold))
                .tracking(1.2)
                .foregroundColor(.adminRed)

            detail
                .font(.reflexBody(14, weight: .semibold))
                .foregroundColor(.adminTextPrimary)
        }
        .padding(.leading, Spacing.sm)
        .padding(.vertical, Spacing.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(Color.adminRed)
                .frame(width: 3)
        }
    }
}
