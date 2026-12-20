import Foundation

public extension Decimal {
    private static let priceFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = ","
        return f
    }()

    /// Formats decimal as Mongolian Tugrik price (e.g. "125,000₮")
    var formattedAsMoney: String {
        Self.priceFormatter.string(from: NSDecimalNumber(decimal: self)).map { "\($0)₮" } ?? "\(self)₮"
    }

    /// Formats decimal with currency prefix (e.g. "₮125,000")
    var formattedAsMoneyPrefix: String {
        Self.priceFormatter.string(from: NSDecimalNumber(decimal: self)).map { "₮\($0)" } ?? "₮\(self)"
    }
}

public extension Double {
    /// Compact Tugrik for dense dashboard cards (e.g. "1.5M₮", "82K₮",
    /// "950₮"). Use `formattedAsMoney` where the exact amount matters.
    var compactTugrik: String {
        if self >= 1_000_000 {
            return String(format: "%.1fM₮", self / 1_000_000)
        } else if self >= 1_000 {
            return String(format: "%.0fK₮", self / 1_000)
        }
        return "\(Int(self))₮"
    }
}
