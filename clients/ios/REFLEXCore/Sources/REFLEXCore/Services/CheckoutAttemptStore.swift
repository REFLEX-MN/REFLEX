import CryptoKit
import Foundation

@MainActor
final class CheckoutAttemptStore {
    private struct Attempt: Codable {
        let fingerprint: String
        let key: String
        var orderId: String?
        var userId: String?
        var clearCartOnSuccess: Bool?
        var cartLines: [CheckoutCartUpdate.Line]?
    }

    struct PaidAttempt: Codable {
        let orderId: String
        let key: String
        let clearCartOnSuccess: Bool
        let cartLines: [CheckoutCartUpdate.Line]?
    }

    private let defaults: UserDefaults
    private let storageKey = "qpay_checkout_attempt_v1"

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    /// Returns the saved key for this exact user and cart, or saves a new one.
    /// `reused` is true when an earlier attempt may already have sent the key.
    func key(userId: String, request: some Encodable, clearCartOnSuccess: Bool, cartItems: [CartItem]? = nil) throws -> (value: String, reused: Bool) {
        let fingerprint = try Self.fingerprint(userId: userId, request: request)
        if var attempt = current, attempt.fingerprint == fingerprint {
            // Older records did not save the owner or checkout source.
            // Keep the original source and cart lines when another mode resumes this request.
            attempt.userId = userId
            if attempt.clearCartOnSuccess == nil {
                attempt.clearCartOnSuccess = clearCartOnSuccess
            }
            try save(attempt)
            return (attempt.key, true)
        }
        let attempt = Attempt(
            fingerprint: fingerprint,
            key: UUID().uuidString,
            userId: userId,
            clearCartOnSuccess: clearCartOnSuccess,
            cartLines: clearCartOnSuccess ? cartItems?.map(CheckoutCartUpdate.Line.init) : nil
        )
        try save(attempt)
        return (attempt.key, false)
    }

    /// The saved order this customer's different draft would replace. Its
    /// invoice may have been paid while the app was closed, so it must be
    /// cancelled or recovered before `key` gives the new draft a new key.
    func orderReplaced(userId: String, request: some Encodable) throws -> String? {
        guard let attempt = current, let orderId = attempt.orderId,
              attempt.userId == nil || attempt.userId == userId else { return nil }
        return attempt.fingerprint == (try Self.fingerprint(userId: userId, request: request)) ? nil : orderId
    }

    func pendingOrderId(userId: String) -> String? {
        guard let attempt = current, attempt.userId == userId else { return nil }
        return attempt.orderId
    }

    func recordOrder(_ orderId: String, key: String) throws {
        guard var attempt = current, attempt.key == key else { return }
        attempt.orderId = orderId
        try save(attempt)
    }

    /// Paid orders survive changes to the draft and checkouts by other accounts.
    func recordPaid(orderId: String, userId: String) throws {
        guard let attempt = current, attempt.orderId == orderId,
              attempt.userId == nil || attempt.userId == userId else { return }
        let paid = PaidAttempt(
            orderId: orderId,
            key: attempt.key,
            clearCartOnSuccess: attempt.clearCartOnSuccess ?? true,
            cartLines: attempt.cartLines
        )
        defaults.set(try JSONEncoder().encode(paid), forKey: paidStorageKey(userId: userId))
    }

    func paidAttempt(userId: String) -> PaidAttempt? {
        guard let data = defaults.data(forKey: paidStorageKey(userId: userId)) else { return nil }
        return try? JSONDecoder().decode(PaidAttempt.self, from: data)
    }

    func completePaid(orderId: String, userId: String) -> Bool {
        guard let paid = paidAttempt(userId: userId), paid.orderId == orderId else { return false }
        if current?.key == paid.key {
            defaults.removeObject(forKey: storageKey)
        }
        defaults.removeObject(forKey: paidStorageKey(userId: userId))
        return true
    }

    func complete(orderId: String, userId: String) {
        guard let attempt = current, attempt.orderId == orderId,
              attempt.userId == nil || attempt.userId == userId,
              paidAttempt(userId: userId)?.orderId != orderId else { return }
        defaults.removeObject(forKey: storageKey)
    }

    func completeRefunded(orderId: String, userId: String) {
        _ = completePaid(orderId: orderId, userId: userId)
        complete(orderId: orderId, userId: userId)
    }

    func discard(key: String) {
        guard let attempt = current, attempt.key == key else { return }
        if let userId = attempt.userId, paidAttempt(userId: userId)?.key == key { return }
        defaults.removeObject(forKey: storageKey)
    }

    private func paidStorageKey(userId: String) -> String {
        "qpay_paid_checkout_attempt_v1_\(userId)"
    }

    private static func fingerprint(userId: String, request: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var data = Data(userId.utf8)
        data.append(0)
        data.append(try encoder.encode(request))
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private var current: Attempt? {
        guard let data = defaults.data(forKey: storageKey) else { return nil }
        return try? JSONDecoder().decode(Attempt.self, from: data)
    }

    private func save(_ attempt: Attempt) throws {
        defaults.set(try JSONEncoder().encode(attempt), forKey: storageKey)
    }
}
