import Foundation

public extension String {
    /// Normalizes phone number to Mongolian format (+976...)
    var normalizedMongolianPhone: String {
        hasPrefix("+976") ? self : "+976\(self)"
    }
}
