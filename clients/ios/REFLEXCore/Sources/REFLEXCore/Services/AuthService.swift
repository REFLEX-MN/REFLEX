import Foundation
import FirebaseAuth
import FirebaseFirestore

@Observable
public class AuthService {
    public static let shared = AuthService()

    // MARK: - Development Mode
    /// Set to true to bypass OTP verification during development
    /// WARNING: Must be false for production!
    public static let bypassOTP = false

    public var currentUser: User?
    public var isAuthenticated = false
    public var isLoading = false
    public var error: Error?

    private var verificationID: String?
    private var authStateListener: AuthStateDidChangeListenerHandle?

    private init() {
        if !Self.bypassOTP && !QARuntime.isUnitTesting {
            setupAuthStateListener()
        }
    }

    deinit {
        if let listener = authStateListener {
            FirebaseConfig.auth.removeStateDidChangeListener(listener)
        }
    }

    // MARK: - Auth State Listener

    private func setupAuthStateListener() {
        authStateListener = FirebaseConfig.auth.addStateDidChangeListener { [weak self] _, firebaseUser in
            Task { @MainActor in
                if let firebaseUser = firebaseUser {
                    self?.isAuthenticated = true
                    await self?.fetchUserProfile(userId: firebaseUser.uid)
                } else {
                    self?.isAuthenticated = false
                    self?.currentUser = nil
                }
            }
        }
    }

    // MARK: - Check Session

    public func checkSession() async {
        guard FirebaseConfig.isConfigured else { return }

        if let firebaseUser = FirebaseConfig.auth.currentUser {
            await MainActor.run {
                isAuthenticated = true
            }
            await fetchUserProfile(userId: firebaseUser.uid)
        } else {
            await MainActor.run {
                isAuthenticated = false
                currentUser = nil
            }
        }
    }

    // MARK: - Phone Auth

    public func sendOTP(phone: String) async throws {
        // Development bypass - skip actual OTP
        if Self.bypassOTP {
            await MainActor.run {
                isLoading = true
            }
            try? await Task.sleep(nanoseconds: 500_000_000) // Simulate delay
            await MainActor.run {
                isLoading = false
            }
            verificationID = "bypass-verification"
            return
        }

        guard FirebaseConfig.isConfigured else {
            throw AuthError.notConfigured
        }

        await MainActor.run {
            isLoading = true
            error = nil
        }

        defer {
            Task { @MainActor in isLoading = false }
        }

        let fullPhone = "+976\(phone)"

#if os(iOS)
        do {
            verificationID = try await PhoneAuthProvider.provider(auth: FirebaseConfig.auth).verifyPhoneNumber(
                fullPhone,
                uiDelegate: nil
            )
        } catch {
            await MainActor.run { self.error = error }
            throw mapFirebaseError(error)
        }
#else
        throw AuthError.unsupportedPlatform
#endif
    }

    @discardableResult
    public func verifyOTP(phone: String, code: String) async throws -> String {
        // Development bypass - accept any code
        if Self.bypassOTP {
            await MainActor.run {
                isLoading = true
            }
            try? await Task.sleep(nanoseconds: 500_000_000) // Simulate delay

            // Create a mock user for development
            let mockUser = User(
                id: "dev-user-\(phone)",
                phone: "+976\(phone)",
                email: nil,
                fullName: nil,
                role: .customer,
                createdAt: Date()
            )

            await MainActor.run {
                self.currentUser = mockUser
                self.isAuthenticated = true
                self.isLoading = false
            }
            return mockUser.id
        }

        guard FirebaseConfig.isConfigured else {
            throw AuthError.notConfigured
        }

        guard let verificationID = verificationID else {
            throw AuthError.invalidOTP
        }

        await MainActor.run {
            isLoading = true
            error = nil
        }

        defer {
            Task { @MainActor in isLoading = false }
        }

#if os(iOS)
        do {
            let credential = PhoneAuthProvider.provider(auth: FirebaseConfig.auth).credential(
                withVerificationID: verificationID,
                verificationCode: code
            )

            let result = try await FirebaseConfig.auth.signIn(with: credential)
            let firebaseUser = result.user

            // Create or update user document in Firestore
            await createOrUpdateUserDocument(firebaseUser: firebaseUser, phone: "+976\(phone)")

            await MainActor.run {
                isAuthenticated = true
            }
            guard FirebaseConfig.auth.currentUser?.uid == firebaseUser.uid else { throw AuthError.invalidOTP }
            return firebaseUser.uid

        } catch {
            await MainActor.run { self.error = error }
            throw mapFirebaseError(error)
        }
#else
        throw AuthError.unsupportedPlatform
#endif
    }

    public func verifyCheckoutOTP(phone: String, code: String) async throws -> String {
        guard FirebaseConfig.isConfigured else { throw AuthError.notConfigured }
        if let expectedUserID = FirebaseConfig.auth.currentUser?.uid {
            try await reauthenticateOTP(phone: phone, code: code)
            guard FirebaseConfig.auth.currentUser?.uid == expectedUserID else { throw AuthError.invalidOTP }
            return expectedUserID
        }
        return try await verifyOTP(phone: phone, code: code)
    }

    public func reauthenticateOTP(phone: String, code: String) async throws {
        if Self.bypassOTP {
            guard currentUser != nil else { throw AuthError.invalidOTP }
            return
        }

        guard FirebaseConfig.isConfigured else { throw AuthError.notConfigured }
        guard let verificationID else { throw AuthError.invalidOTP }
        guard let firebaseUser = FirebaseConfig.auth.currentUser else { throw AuthError.invalidOTP }
        let expectedUserID = firebaseUser.uid

#if os(iOS)
        do {
            let credential = PhoneAuthProvider.provider(auth: FirebaseConfig.auth).credential(
                withVerificationID: verificationID,
                verificationCode: code
            )
            let result = try await firebaseUser.reauthenticate(with: credential)
            guard result.user.uid == expectedUserID else { throw AuthError.invalidOTP }
        } catch {
            await MainActor.run { self.error = error }
            throw mapFirebaseError(error)
        }
#else
        throw AuthError.unsupportedPlatform
#endif
    }

    // MARK: - User Profile

    private func createOrUpdateUserDocument(firebaseUser: FirebaseAuth.User, phone: String) async {
        let userRef = FirebaseConfig.usersCollection.document(firebaseUser.uid)

        do {
            let snapshot = try await userRef.getDocument()

            if snapshot.exists {
                // User exists, just update last login
                try await userRef.updateData([
                    "updatedAt": FieldValue.serverTimestamp()
                ])
            } else {
                // New user - create profile
                let userData: [String: Any] = [
                    "phone": phone,
                    "role": "customer",
                    "favorites": [],
                    "addresses": [],
                    "createdAt": FieldValue.serverTimestamp(),
                    "updatedAt": FieldValue.serverTimestamp()
                ]
                try await userRef.setData(userData)
            }

            // Fetch the user profile
            await fetchUserProfile(userId: firebaseUser.uid)

        } catch {
            // Profile creation/update failed, but user is still authenticated
        }
    }

    private func fetchUserProfile(userId: String) async {
        do {
            let snapshot = try await FirebaseConfig.usersCollection.document(userId).getDocument()

            guard let data = snapshot.data() else {
                // Create basic user if no profile exists
                await MainActor.run {
                    currentUser = User(
                        id: userId,
                        phone: FirebaseConfig.auth.currentUser?.phoneNumber,
                        email: nil,
                        fullName: nil,
                        role: .customer,
                        createdAt: Date()
                    )
                }
                return
            }

            let user = User(
                id: userId,
                phone: data["phone"] as? String,
                email: data["email"] as? String,
                fullName: data["fullName"] as? String,
                role: UserRole(rawValue: data["role"] as? String ?? "customer") ?? .customer,
                createdAt: (data["createdAt"] as? Timestamp)?.dateValue() ?? Date()
            )

            await MainActor.run {
                currentUser = user
            }

        } catch {
            // Failed to fetch profile
        }
    }

    // MARK: - Sign Out

    @discardableResult
    public func signOut() async -> Bool {
        do {
            guard await NotificationService.shared.deactivateDeviceToken() else {
                return false
            }

            try FirebaseConfig.auth.signOut()

            await MainActor.run {
                isAuthenticated = false
                currentUser = nil
                verificationID = nil
            }
            return true
        } catch {
            await MainActor.run { self.error = error }
            return false
        }
    }

    // MARK: - Delete Account

    public func deleteAccount() async throws {
        guard FirebaseConfig.isConfigured else {
            throw AuthError.notConfigured
        }

        await MainActor.run {
            isLoading = true
            error = nil
        }

        defer {
            Task { @MainActor in isLoading = false }
        }

        do {
            _ = await NotificationService.shared.deactivateDeviceToken()

            let _: EmptyResponse = try await APIClient.shared.request(
                "/v1/me",
                method: .delete,
                body: nil,
                requiresAuth: true,
                requiresAppCheck: true,
                idempotencyKey: nil,
                queryItems: nil
            )

            try? FirebaseConfig.auth.signOut()

            await MainActor.run {
                isAuthenticated = false
                currentUser = nil
                verificationID = nil
            }
        } catch {
            await MainActor.run { self.error = error }
            throw error
        }
    }

    // MARK: - Error Mapping

    private func mapFirebaseError(_ error: Error) -> AuthError {
        let nsError = error as NSError

        switch nsError.code {
        case AuthErrorCode.invalidPhoneNumber.rawValue:
            return .invalidPhone
        case AuthErrorCode.invalidVerificationCode.rawValue:
            return .invalidOTP
        case AuthErrorCode.sessionExpired.rawValue:
            return .otpExpired
        case AuthErrorCode.networkError.rawValue:
            return .networkError
        default:
            return .networkError
        }
    }
}

// MARK: - Auth Errors

public enum AuthError: LocalizedError {
    case notConfigured
    case invalidPhone
    case invalidOTP
    case otpExpired
    case networkError
    case unsupportedPlatform

    public var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Тохиргоо хийгдээгүй байна"
        case .invalidPhone:
            return "Утасны дугаар буруу байна"
        case .invalidOTP:
            return "Баталгаажуулах код буруу байна"
        case .otpExpired:
            return "Кодын хугацаа дууссан. Дахин илгээнэ үү"
        case .networkError:
            return "Интернэт холболтоо шалгана уу"
        case .unsupportedPlatform:
            return "This authentication flow is only supported on iOS"
        }
    }
}
