import Foundation
import REFLEXCore
import FirebaseAuth
import FirebaseCore
import CryptoKit
import Security

protocol AdminAuthenticatedUser: Sendable {
    var uid: String { get }
    var phoneNumber: String? { get }
    var email: String? { get }
    var displayName: String? { get }
    func roleClaim(forceRefresh: Bool) async throws -> String?
}

protocol AdminAuthProviding: Sendable {
    var currentUser: AdminAuthenticatedUser? { get }
    func signOut() throws
}

protocol AdminProfileProviding: Sendable {
    func bootstrapAllowlistedAdmin() async throws -> Bool
    func fetchAdminProfile() async throws -> BackendAdminSessionResponse.Profile
    func registerAdminDeviceInstallation(token: String) async throws -> AdminDeviceInstallationResponse
    func fetchPushRegistrationStatus() async throws -> AdminPushRegistrationStatus
    func sendTestOrderPush() async throws -> AdminPushTestResult
}

protocol AdminPINStoreProviding: Sendable {
    func savePINHash(_ hash: String, forUserId userId: String)
    func getPINHash(forUserId userId: String) -> String?
    func deletePINHash(forUserId userId: String)
    func legacyPINHash() -> String?
    func deleteLegacyPINHash()
}

struct FirebaseAuthenticatedUser: AdminAuthenticatedUser, @unchecked Sendable {
    private let user: FirebaseAuth.User

    init(user: FirebaseAuth.User) {
        self.user = user
    }

    var uid: String { user.uid }
    var phoneNumber: String? { user.phoneNumber }
    var email: String? { user.email }
    var displayName: String? { user.displayName }

    func roleClaim(forceRefresh: Bool) async throws -> String? {
        let tokenResult = try await user.getIDTokenResult(forcingRefresh: forceRefresh)
        return tokenResult.claims["role"] as? String
    }
}

final class FirebaseAdminAuthProvider: AdminAuthProviding, @unchecked Sendable {
    var currentUser: AdminAuthenticatedUser? {
        guard FirebaseConfig.isConfigured else { return nil }
        guard let user = FirebaseConfig.auth.currentUser else { return nil }
        return FirebaseAuthenticatedUser(user: user)
    }

    func signOut() throws {
        guard FirebaseConfig.isConfigured else { return }
        try FirebaseConfig.auth.signOut()
    }
}

final class BackendAdminProfileProvider: AdminProfileProviding, @unchecked Sendable {
    func bootstrapAllowlistedAdmin() async throws -> Bool {
        let response: [String: Bool] = try await APIClient.shared.request(
            "/v1/admin/bootstrap-allowlisted",
            method: .post,
            body: ["bootstrap": true],
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
        return response["ok"] == true
    }

    func fetchAdminProfile() async throws -> BackendAdminSessionResponse.Profile {
        var headers: [String: String] = [:]
        if let token = NotificationService.shared.persistedFCMTokenForRegistration() {
            headers["X-FCM-Device-Token"] = token
        }
        let response: BackendAdminSessionResponse = try await APIClient.shared.request(
            "/v1/admin/session",
            method: .get,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: nil,
            queryItems: nil,
            headers: headers
        )
        return response.profile
    }

    func registerAdminDeviceInstallation(token: String) async throws -> AdminDeviceInstallationResponse {
        try await APIClient.shared.request(
            "/v1/admin/device-installation",
            method: .post,
            body: ["token": token, "platform": "ios"],
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
    }

    func fetchPushRegistrationStatus() async throws -> AdminPushRegistrationStatus {
        try await APIClient.shared.request(
            "/v1/admin/push-registration",
            method: .get,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: nil,
            queryItems: nil
        )
    }

    func sendTestOrderPush() async throws -> AdminPushTestResult {
        try await APIClient.shared.request(
            "/v1/admin/push-registration/test",
            method: .post,
            body: ["send": true],
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
    }
}

final class KeychainHelper: AdminPINStoreProviding, @unchecked Sendable {
    static let shared = KeychainHelper()

    private let pinService = "com.reflex.admin.pin"
    private let legacyPinAccount = "com.reflex.admin.pin"

    func savePINHash(_ hash: String, forUserId userId: String) {
        let data = Data(hash.utf8)
        let query = pinQuery(account: pinAccount(forUserId: userId))
        let attributes = query.merging([kSecValueData as String: data]) { _, new in new }
        SecItemDelete(query as CFDictionary)
        SecItemAdd(attributes as CFDictionary, nil)
    }

    func getPINHash(forUserId userId: String) -> String? {
        readPINHash(query: pinQuery(account: pinAccount(forUserId: userId), includeReturnData: true))
    }

    func deletePINHash(forUserId userId: String) {
        SecItemDelete(pinQuery(account: pinAccount(forUserId: userId)) as CFDictionary)
    }

    func legacyPINHash() -> String? {
        readPINHash(query: legacyPinQuery(includeReturnData: true))
    }

    func deleteLegacyPINHash() {
        SecItemDelete(legacyPinQuery() as CFDictionary)
    }

    private func pinAccount(forUserId userId: String) -> String {
        "user:\(userId)"
    }

    private func pinQuery(account: String, includeReturnData: Bool = false) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: pinService,
            kSecAttrAccount as String: account,
        ]
        if includeReturnData {
            query[kSecReturnData as String] = true
        }
        return query
    }

    private func legacyPinQuery(includeReturnData: Bool = false) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: legacyPinAccount,
        ]
        if includeReturnData {
            query[kSecReturnData as String] = true
        }
        return query
    }

    private func readPINHash(query: [String: Any]) -> String? {
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

extension String {
    private static let pinHashVersion = "v2"
    private static let pinHashIterations = 100_000

    func securePINHash() -> String? {
        var saltBytes = [UInt8](repeating: 0, count: 16)
        guard SecRandomCopyBytes(kSecRandomDefault, saltBytes.count, &saltBytes) == errSecSuccess else {
            return nil
        }

        let salt = Data(saltBytes)
        let digest = Self.derivePINHash(pin: self, salt: salt, iterations: Self.pinHashIterations)
        return [
            Self.pinHashVersion,
            String(Self.pinHashIterations),
            salt.base64EncodedString(),
            digest.map { String(format: "%02x", $0) }.joined(),
        ].joined(separator: "$")
    }

    func matchesPINHash(_ storedHash: String) -> Bool {
        let components = storedHash.split(separator: "$", omittingEmptySubsequences: false)
        if components.count == 4,
           components[0] == Substring(Self.pinHashVersion),
           let iterations = Int(components[1]),
           (1...1_000_000).contains(iterations),
           let salt = Data(base64Encoded: String(components[2])),
           let expected = Data(hexString: String(components[3])) {
            let actual = Self.derivePINHash(pin: self, salt: salt, iterations: iterations)
            return actual.timingSafeEquals(expected)
        }

        return sha256() == storedHash
    }

    func sha256() -> String {
        let data = Data(self.utf8)
        let hash = SHA256.hash(data: data)
        return hash.compactMap { String(format: "%02x", $0) }.joined()
    }

    private static func derivePINHash(pin: String, salt: Data, iterations: Int) -> Data {
        let pinData = Data(pin.utf8)
        var input = Data()
        input.append(salt)
        input.append(pinData)
        var digest = Data(SHA256.hash(data: input))

        guard iterations > 1 else { return digest }
        for _ in 1..<iterations {
            input.removeAll(keepingCapacity: true)
            input.append(digest)
            input.append(salt)
            input.append(pinData)
            digest = Data(SHA256.hash(data: input))
        }
        return digest
    }
}

private extension Data {
    init?(hexString: String) {
        guard hexString.count.isMultiple(of: 2) else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(hexString.count / 2)
        var index = hexString.startIndex
        while index < hexString.endIndex {
            let next = hexString.index(index, offsetBy: 2)
            guard let byte = UInt8(hexString[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        self = Data(bytes)
    }

    func timingSafeEquals(_ other: Data) -> Bool {
        guard count == other.count else { return false }
        return zip(self, other).reduce(UInt8(0)) { result, pair in
            result | (pair.0 ^ pair.1)
        } == 0
    }
}
