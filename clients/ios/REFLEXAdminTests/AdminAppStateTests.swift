import XCTest
@testable import REFLEXAdmin

final class AdminAppStateTests: XCTestCase {
    func testVerifyAdminAccessAllowsStaffWhenClaimsAndProfileMatch() async {
        let authProvider = MockAuthProvider(user: MockAuthenticatedUser(uid: "staff-user", role: "staff"))
        let profileProvider = MockProfileProvider(profile: makeProfile(id: "staff-user", role: "staff"))
        let pinStore = MockPINStore()
        let state = await MainActor.run {
            AdminAppState(authProvider: authProvider, profileProvider: profileProvider, pinStore: pinStore)
        }

        await state.verifyAdminAccess(userId: "staff-user")

        await MainActor.run {
            XCTAssertTrue(state.isAuthenticated)
            XCTAssertEqual(state.currentUser?.role, .staff)
            XCTAssertEqual(state.currentUser?.id, "staff-user")
            XCTAssertFalse(authProvider.signOutCalled)
        }
    }

    func testVerifyAdminAccessRejectsMismatchedProfileRole() async {
        let authProvider = MockAuthProvider(user: MockAuthenticatedUser(uid: "admin-user", role: "admin"))
        let profileProvider = MockProfileProvider(profile: makeProfile(id: "admin-user", role: "staff"))
        let state = await MainActor.run {
            AdminAppState(authProvider: authProvider, profileProvider: profileProvider, pinStore: MockPINStore())
        }

        await state.verifyAdminAccess(userId: "admin-user")

        await MainActor.run {
            XCTAssertFalse(state.isAuthenticated)
            XCTAssertNil(state.currentUser)
            XCTAssertTrue(authProvider.signOutCalled)
            XCTAssertEqual(state.error, "Админ эрхийн мэдээлэл зөрүүтэй байна. Дахин нэвтэрнэ үү.")
        }
    }

    func testVerifyAdminAccessAllowsSessionWhenProfileIsMissing() async {
        let authProvider = MockAuthProvider(user: MockAuthenticatedUser(uid: "admin-user", role: "admin"))
        let profileProvider = MockProfileProvider(error: BackendAPIError.server(
            statusCode: 404,
            response: BackendErrorResponse(error: "Profile not found", code: "not_found", details: nil)
        ))
        let state = await MainActor.run {
            AdminAppState(authProvider: authProvider, profileProvider: profileProvider, pinStore: MockPINStore())
        }

        await state.verifyAdminAccess(userId: "admin-user")

        await MainActor.run {
            XCTAssertTrue(state.isAuthenticated)
            XCTAssertEqual(state.currentUser?.id, "admin-user")
            XCTAssertEqual(state.currentUser?.role, .admin)
            XCTAssertEqual(state.currentUser?.phone, "+97699112233")
            XCTAssertFalse(authProvider.signOutCalled)
            XCTAssertNil(state.error)
            XCTAssertEqual(state.toast?.message, "Админ профайл автоматаар сэргээгдэх хүртэл түр нэвтрүүллээ.")
        }
    }

    func testVerifyAdminAccessStillFailsWhenProfileFetchHasNonRecoverableError() async {
        let authProvider = MockAuthProvider(user: MockAuthenticatedUser(uid: "admin-user", role: "admin"))
        let profileProvider = MockProfileProvider(error: NSError(
            domain: "AdminAppStateTests",
            code: 500,
            userInfo: [NSLocalizedDescriptionKey: "Internal Server Error"]
        ))
        let state = await MainActor.run {
            AdminAppState(authProvider: authProvider, profileProvider: profileProvider, pinStore: MockPINStore())
        }

        await state.verifyAdminAccess(userId: "admin-user")

        await MainActor.run {
            XCTAssertFalse(state.isAuthenticated)
            XCTAssertNil(state.currentUser)
            XCTAssertTrue(authProvider.signOutCalled)
            XCTAssertEqual(state.error, "Internal Server Error")
        }
    }

    func testVerifyAdminAccessRejectsNonAllowlistedUserWhenRoleClaimIsMissing() async {
        let authProvider = MockAuthProvider(user: MockAuthenticatedUser(
            uid: "first-admin-user",
            role: nil,
            phoneNumber: "+97699110000",
            email: "bootstrap@reflex.example",
            displayName: "Bootstrap User"
        ))
        let state = await MainActor.run {
            AdminAppState(
                authProvider: authProvider,
                profileProvider: MockProfileProvider(error: NSError(
                    domain: "AdminAppStateTests",
                    code: 403,
                    userInfo: [NSLocalizedDescriptionKey: "Forbidden"]
                )),
                pinStore: MockPINStore()
            )
        }

        await state.verifyAdminAccess(userId: "first-admin-user")

        await MainActor.run {
            XCTAssertFalse(state.isAuthenticated)
            XCTAssertTrue(authProvider.signOutCalled)
            XCTAssertNil(state.currentUser)
            XCTAssertEqual(state.error, "Энэ дугаарт админ эрх өгөөгүй байна.")
        }
    }

    func testVerifyAdminAccessBootstrapsAllowlistedAdmin() async {
        let authenticatedUser = MockAuthenticatedUser(
            uid: "allowlisted-admin",
            role: nil,
            phoneNumber: "+97699117190",
            email: "allowlisted@reflex.example",
            displayName: "Allowlisted Admin"
        )
        let authProvider = MockAuthProvider(user: authenticatedUser)
        let profileProvider = MockProfileProvider(
            profile: makeProfile(id: "allowlisted-admin", role: "admin"),
            bootstrapHandler: {
                authenticatedUser.role = "admin"
                return true
            }
        )
        let state = await MainActor.run {
            AdminAppState(
                authProvider: authProvider,
                profileProvider: profileProvider,
                pinStore: MockPINStore()
            )
        }

        await state.verifyAdminAccess(userId: "allowlisted-admin")

        await MainActor.run {
            XCTAssertTrue(state.isAuthenticated)
            XCTAssertEqual(state.currentUser?.id, "allowlisted-admin")
            XCTAssertEqual(state.currentUser?.role, .admin)
            XCTAssertFalse(authProvider.signOutCalled)
            XCTAssertEqual(profileProvider.bootstrapCalls, 1)
        }
    }

    func testAppReviewSandboxPhoneUsesIsolatedSessionWithoutBackend() async {
        let authenticatedUser = MockAuthenticatedUser(
            uid: "apple-review-user",
            role: nil,
            phoneNumber: AdminAppState.appReviewSandboxPhone,
            email: nil,
            displayName: nil
        )
        let authProvider = MockAuthProvider(user: authenticatedUser)
        let profileProvider = MockProfileProvider(
            error: NSError(
                domain: "AdminAppStateTests",
                code: 500,
                userInfo: [NSLocalizedDescriptionKey: "Production backend should not be called"]
            ),
            bootstrapHandler: {
                XCTFail("Review sandbox phone should not bootstrap against the production backend")
                return false
            }
        )
        let state = await MainActor.run {
            AdminAppState(
                authProvider: authProvider,
                profileProvider: profileProvider,
                pinStore: MockPINStore()
            )
        }

        await state.verifyAdminAccess(userId: "apple-review-user")

        await MainActor.run {
            XCTAssertTrue(state.isAppReviewDemoEnabled)
            XCTAssertTrue(state.isAuthenticated)
            XCTAssertTrue(state.isPINSetup)
            XCTAssertTrue(state.isPINVerified)
            XCTAssertEqual(state.currentUser?.id, "apple-review-user")
            XCTAssertEqual(state.currentUser?.phone, AdminAppState.appReviewSandboxPhone)
            XCTAssertEqual(state.currentUser?.fullName, "Apple Review Sandbox")
            XCTAssertEqual(state.currentUser?.role, .admin)
            XCTAssertFalse(authProvider.signOutCalled)
            XCTAssertEqual(profileProvider.bootstrapCalls, 0)
            XCTAssertNil(state.error)
        }
    }

    func testPinSetupAndLookupAreUserScoped() async {
        let pinStore = MockPINStore()
        let state = await MainActor.run {
            AdminAppState(
                authProvider: MockAuthProvider(user: MockAuthenticatedUser(uid: "user-one", role: "admin")),
                profileProvider: MockProfileProvider(profile: makeProfile(id: "user-one", role: "admin")),
                pinStore: pinStore
            )
        }

        await MainActor.run {
            state.currentUser = User(id: "user-one", role: .admin, createdAt: Date())
            XCTAssertTrue(state.setupPIN("1234"))
            XCTAssertTrue(pinStore.pinHashes["user-one"]?.hasPrefix("v2$") == true)
            XCTAssertTrue("1234".matchesPINHash(pinStore.pinHashes["user-one"] ?? ""))

            state.currentUser = User(id: "user-two", role: .admin, createdAt: Date())
            state.checkPINSetup()
            XCTAssertFalse(state.isPINSetup)

            state.currentUser = User(id: "user-one", role: .admin, createdAt: Date())
            state.checkPINSetup()
            XCTAssertTrue(state.isPINSetup)
        }
    }

    func testLegacyPinIsInvalidatedOnFirstScopedLookup() async {
        let pinStore = MockPINStore(legacyHash: "legacy-value")
        let state = await MainActor.run {
            AdminAppState(
                authProvider: MockAuthProvider(user: MockAuthenticatedUser(uid: "user-one", role: "admin")),
                profileProvider: MockProfileProvider(profile: makeProfile(id: "user-one", role: "admin")),
                pinStore: pinStore
            )
        }

        await MainActor.run {
            state.currentUser = User(id: "user-one", role: .admin, createdAt: Date())
            state.checkPINSetup()

            XCTAssertNil(pinStore.legacyHash)
            XCTAssertFalse(state.isPINSetup)
        }
    }

    func testFiveFailedPinAttemptsSignsOutAndClearsSession() async {
        let pinStore = MockPINStore()
        let authProvider = MockAuthProvider(user: MockAuthenticatedUser(uid: "user-one", role: "admin"))
        let state = await MainActor.run {
            AdminAppState(
                authProvider: authProvider,
                profileProvider: MockProfileProvider(profile: makeProfile(id: "user-one", role: "admin")),
                pinStore: pinStore
            )
        }

        await MainActor.run {
            state.currentUser = User(id: "user-one", role: .admin, createdAt: Date())
            state.isAuthenticated = true
            XCTAssertTrue(state.setupPIN("1234"))

            for _ in 0..<4 {
                XCTAssertFalse(state.verifyPIN("9999"))
            }
            XCTAssertEqual(state.failedPINAttempts, 4)
            XCTAssertTrue(state.isAuthenticated)

            XCTAssertFalse(state.verifyPIN("9999"))
            XCTAssertTrue(authProvider.signOutCalled)
            XCTAssertFalse(state.isAuthenticated)
            XCTAssertNil(state.currentUser)
            XCTAssertEqual(state.failedPINAttempts, 0)
            XCTAssertFalse(state.isPINVerified)
            XCTAssertFalse(state.isLocked)
        }
    }

    func testResetPINAfterReauthenticationClearsCurrentUsersPin() async {
        let pinStore = MockPINStore()
        let state = await MainActor.run {
            AdminAppState(
                authProvider: MockAuthProvider(user: MockAuthenticatedUser(uid: "user-one", role: "admin")),
                profileProvider: MockProfileProvider(profile: makeProfile(id: "user-one", role: "admin")),
                pinStore: pinStore
            )
        }

        await MainActor.run {
            state.currentUser = User(id: "user-one", role: .admin, createdAt: Date())
            state.isAuthenticated = true
            XCTAssertTrue(state.setupPIN("1234"))
            state.failedPINAttempts = 2

            XCTAssertTrue(state.resetPINAfterReauthentication(userId: "user-one"))

            XCTAssertNil(pinStore.pinHashes["user-one"])
            XCTAssertFalse(state.isPINSetup)
            XCTAssertFalse(state.isPINVerified)
            XCTAssertEqual(state.failedPINAttempts, 0)
            XCTAssertEqual(state.toast?.message, "PIN кодоо шинээр тохируулна уу.")
        }
    }

    func testResetPINAfterReauthenticationRejectsDifferentUser() async {
        let pinStore = MockPINStore()
        let state = await MainActor.run {
            AdminAppState(
                authProvider: MockAuthProvider(user: MockAuthenticatedUser(uid: "user-one", role: "admin")),
                profileProvider: MockProfileProvider(profile: makeProfile(id: "user-one", role: "admin")),
                pinStore: pinStore
            )
        }

        await MainActor.run {
            state.currentUser = User(id: "user-one", role: .admin, createdAt: Date())
            XCTAssertTrue(state.setupPIN("1234"))

            XCTAssertFalse(state.resetPINAfterReauthentication(userId: "user-two"))

            XCTAssertTrue("1234".matchesPINHash(pinStore.pinHashes["user-one"] ?? ""))
            XCTAssertTrue(state.isPINSetup)
            XCTAssertEqual(state.toast?.message, "Дахин баталгаажуулсан хэрэглэгч таарахгүй байна.")
        }
    }

    func testLegacyPinHashUpgradesAfterSuccessfulVerification() async {
        let pinStore = MockPINStore()
        pinStore.pinHashes["user-one"] = "1234".sha256()
        let state = await MainActor.run {
            AdminAppState(
                authProvider: MockAuthProvider(user: MockAuthenticatedUser(uid: "user-one", role: "admin")),
                profileProvider: MockProfileProvider(profile: makeProfile(id: "user-one", role: "admin")),
                pinStore: pinStore
            )
        }

        await MainActor.run {
            state.currentUser = User(id: "user-one", role: .admin, createdAt: Date())
            XCTAssertTrue(state.verifyPIN("1234"))
            XCTAssertTrue(pinStore.pinHashes["user-one"]?.hasPrefix("v2$") == true)
            XCTAssertTrue("1234".matchesPINHash(pinStore.pinHashes["user-one"] ?? ""))
        }
    }

    func testBootstrapFailureSignsOutAndAllowsRetry() async {
        let authProvider = MockAuthProvider(
            user: MockAuthenticatedUser(
                uid: "user-one",
                role: "admin",
                roleError: TestServiceError(message: "Token refresh failed")
            )
        )
        let profileProvider = MockProfileProvider(profile: makeProfile(id: "user-one", role: "admin"))
        let state = await MainActor.run {
            AdminAppState(authProvider: authProvider, profileProvider: profileProvider, pinStore: MockPINStore())
        }

        await state.bootstrap()

        await MainActor.run {
            XCTAssertTrue(authProvider.signOutCalled)
            XCTAssertFalse(state.isAuthenticated)
            XCTAssertEqual(state.error, "Token refresh failed")
        }

        authProvider.currentUser = MockAuthenticatedUser(uid: "user-one", role: "admin")
        await state.bootstrap()

        await MainActor.run {
            XCTAssertTrue(state.isAuthenticated)
            XCTAssertEqual(state.currentUser?.id, "user-one")
            XCTAssertNil(state.error)
        }
    }

    func testEnableAppReviewDemoSeedsRepresentativeSessionState() async {
        let state = await MainActor.run {
            AdminAppState(
                authProvider: MockAuthProvider(user: nil),
                profileProvider: MockProfileProvider(profile: makeProfile(id: "unused", role: "admin")),
                pinStore: MockPINStore()
            )
        }

        await MainActor.run {
            state.error = "Previous error"
            state.selectedTab = .orders

            state.enableAppReviewDemo()

            XCTAssertTrue(state.isAppReviewDemoEnabled)
            XCTAssertTrue(state.isAuthenticated)
            XCTAssertTrue(state.isPINSetup)
            XCTAssertTrue(state.isPINVerified)
            XCTAssertEqual(state.selectedTab, .dashboard)
            XCTAssertEqual(state.currentUser?.id, "app-review-sandbox")
            XCTAssertEqual(state.currentUser?.role, .admin)
            XCTAssertNil(state.error)
        }
    }

    func testSignOutDisablesAppReviewDemoWithoutCallingAuthProvider() async {
        let authProvider = MockAuthProvider(user: MockAuthenticatedUser(uid: "user-one", role: "admin"))
        let state = await MainActor.run {
            AdminAppState(
                authProvider: authProvider,
                profileProvider: MockProfileProvider(profile: makeProfile(id: "user-one", role: "admin")),
                pinStore: MockPINStore()
            )
        }

        await MainActor.run {
            state.enableAppReviewDemo()
            state.signOut()

            XCTAssertFalse(state.isAppReviewDemoEnabled)
            XCTAssertFalse(state.isAuthenticated)
            XCTAssertNil(state.currentUser)
            XCTAssertFalse(authProvider.signOutCalled)
        }
    }
}

private final class MockAuthenticatedUser: AdminAuthenticatedUser, @unchecked Sendable {
    let uid: String
    var role: String?
    var roleError: (any Error & Sendable)?
    var phoneNumber: String? = "+97699112233"
    var email: String? = "admin@reflex.example"
    var displayName: String? = "Admin User"

    init(
        uid: String,
        role: String?,
        roleError: (any Error & Sendable)? = nil,
        phoneNumber: String? = "+97699112233",
        email: String? = "admin@reflex.example",
        displayName: String? = "Admin User"
    ) {
        self.uid = uid
        self.role = role
        self.roleError = roleError
        self.phoneNumber = phoneNumber
        self.email = email
        self.displayName = displayName
    }

    func roleClaim(forceRefresh: Bool) async throws -> String? {
        if let roleError {
            throw roleError
        }
        return role
    }
}

private final class MockAuthProvider: AdminAuthProviding, @unchecked Sendable {
    var currentUser: AdminAuthenticatedUser?
    private(set) var signOutCalled = false

    init(user: AdminAuthenticatedUser?) {
        self.currentUser = user
    }

    func signOut() throws {
        signOutCalled = true
        currentUser = nil
    }
}

private final class MockProfileProvider: AdminProfileProviding, @unchecked Sendable {
    private let result: Result<BackendAdminSessionResponse.Profile, Error>
    private let bootstrapHandler: @Sendable () throws -> Bool
    private(set) var bootstrapCalls = 0

    init(
        profile: BackendAdminSessionResponse.Profile,
        bootstrapHandler: @escaping @Sendable () throws -> Bool = { false }
    ) {
        self.result = .success(profile)
        self.bootstrapHandler = bootstrapHandler
    }

    init(
        error: Error,
        bootstrapHandler: @escaping @Sendable () throws -> Bool = { false }
    ) {
        self.result = .failure(error)
        self.bootstrapHandler = bootstrapHandler
    }

    func bootstrapAllowlistedAdmin() async throws -> Bool {
        bootstrapCalls += 1
        return try bootstrapHandler()
    }

    func fetchAdminProfile() async throws -> BackendAdminSessionResponse.Profile {
        try result.get()
    }

    func registerAdminDeviceInstallation(token: String) async throws -> AdminDeviceInstallationResponse {
        AdminDeviceInstallationResponse(
            id: "mock_installation",
            tokenHash: token,
            isActive: true,
            adminAppId: "org.example.REFLEXAdmin"
        )
    }

    func fetchPushRegistrationStatus() async throws -> AdminPushRegistrationStatus {
        AdminPushRegistrationStatus(
            adminAppId: "org.example.REFLEXAdmin",
            customerAppId: "org.example.REFLEX",
            adminInstallationCount: 1,
            customerInstallationCount: 0,
            pushReadyInstallationCount: 1,
            activeInstallationCount: 1,
            registeredAppIds: ["org.example.REFLEXAdmin"]
        )
    }

    func sendTestOrderPush() async throws -> AdminPushTestResult {
        AdminPushTestResult(
            orderId: "test_order",
            adminAppId: "org.example.REFLEXAdmin",
            adminInstallationCount: 1,
            successCount: 1,
            failureCount: 0,
            usedFallbackPush: false,
            delivered: true,
            reason: "ok"
        )
    }
}

private final class MockPINStore: AdminPINStoreProviding, @unchecked Sendable {
    var pinHashes: [String: String] = [:]
    var legacyHash: String?

    init(legacyHash: String? = nil) {
        self.legacyHash = legacyHash
    }

    func savePINHash(_ hash: String, forUserId userId: String) {
        pinHashes[userId] = hash
    }

    func getPINHash(forUserId userId: String) -> String? {
        pinHashes[userId]
    }

    func deletePINHash(forUserId userId: String) {
        pinHashes[userId] = nil
    }

    func legacyPINHash() -> String? {
        legacyHash
    }

    func deleteLegacyPINHash() {
        legacyHash = nil
    }
}

private func makeProfile(id: String, role: String) -> BackendAdminSessionResponse.Profile {
    let data = try! JSONSerialization.data(withJSONObject: [
        "id": id,
        "phone": "+97699112233",
        "email": "admin@reflex.example",
        "fullName": "Admin User",
        "role": role,
        "createdAt": "2025-01-01T00:00:00.000Z",
    ])
    return try! JSONDecoder.backendDecoder.decode(BackendAdminSessionResponse.Profile.self, from: data)
}
