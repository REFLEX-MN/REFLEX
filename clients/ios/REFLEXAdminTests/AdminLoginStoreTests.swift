import XCTest
import FirebaseAuth
@testable import REFLEXAdmin

final class AdminLoginStoreTests: XCTestCase {
    func testSendOTPMovesToOTPStateAndStoresVerificationID() async {
        let client = MockOTPClient()
        let store = await MainActor.run { AdminLoginStore(authClient: client) }

        await MainActor.run {
            store.updatePhone("99 11-2233")
        }

        await store.sendOTP()

        await MainActor.run {
            XCTAssertEqual(store.phone, "99112233")
            XCTAssertEqual(store.verificationID, "verification-id")
            if case .otp = store.step {
                XCTAssertNil(store.errorMessage)
            } else {
                XCTFail("Expected OTP step")
            }
        }

        XCTAssertEqual(client.sentPhones, ["99112233"])
    }

    func testVerifyOTPUsesStoredVerificationID() async {
        let client = MockOTPClient()
        let store = await MainActor.run {
            let store = AdminLoginStore(authClient: client)
            store.verificationID = "verification-id"
            store.step = .otp
            store.updateOTP("123-456")
            return store
        }

        let userId = await store.verifyOTP()

        XCTAssertEqual(userId, "user-1")
        XCTAssertEqual(client.verificationIDs, ["verification-id"])
        XCTAssertEqual(client.codes, ["123456"])
    }

    func testSendOTPRejectsInvalidPhone() async {
        let store = await MainActor.run { AdminLoginStore(authClient: MockOTPClient()) }

        await MainActor.run {
            store.updatePhone("123")
        }
        await store.sendOTP()

        await MainActor.run {
            XCTAssertEqual(store.errorMessage, "Утасны дугаараа зөв оруулна уу")
            if case .phone = store.step {
                XCTAssertNil(store.verificationID)
            } else {
                XCTFail("Store should remain on phone step")
            }
        }
    }

    func testUpdatePhoneNormalizesCountryCodePaste() async {
        let store = await MainActor.run { AdminLoginStore(authClient: MockOTPClient()) }

        await MainActor.run {
            store.updatePhone("+976 9911 2233")
            XCTAssertEqual(store.phone, "99112233")
        }
    }

    func testSendOTPMapsQuotaErrorToFriendlyMessage() async {
        let client = MockOTPClient()
        client.sendResult = .failure(NSError(domain: "FIRAuthErrorDomain", code: AuthErrorCode.quotaExceeded.rawValue))
        let store = await MainActor.run { AdminLoginStore(authClient: client) }

        await MainActor.run {
            store.updatePhone("99112233")
        }
        await store.sendOTP()

        await MainActor.run {
            XCTAssertEqual(
                store.errorMessage,
                "Код илгээх дээд хязгаарт хүрсэн байна. Түр хүлээгээд дахин оролдоно уу"
            )
        }
    }

    func testVerifyOTPMapsInvalidCodeToFriendlyMessage() async {
        let client = MockOTPClient()
        client.verifyResult = .failure(NSError(domain: "FIRAuthErrorDomain", code: AuthErrorCode.invalidVerificationCode.rawValue))
        let store = await MainActor.run {
            let store = AdminLoginStore(authClient: client)
            store.verificationID = "verification-id"
            store.step = .otp
            store.updateOTP("123456")
            return store
        }

        let result = await store.verifyOTP()

        XCTAssertNil(result)
        await MainActor.run {
            XCTAssertEqual(store.errorMessage, "Баталгаажуулах код буруу байна")
        }
    }
}
