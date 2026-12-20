import Foundation
import Observation
import FirebaseAuth
import FirebaseCore
import REFLEXCore

enum AdminLoginStep {
    case phone
    case otp
}

protocol AdminOTPAuthenticating: Sendable {
    func sendOTP(phone: String) async throws -> String
    func verifyOTP(verificationID: String, code: String) async throws -> String
}

struct FirebaseAdminOTPClient: AdminOTPAuthenticating, @unchecked Sendable {
    func sendOTP(phone: String) async throws -> String {
        guard FirebaseConfig.isConfigured else {
            throw AuthError.notConfigured
        }
        return try await PhoneAuthProvider.provider(auth: FirebaseConfig.auth).verifyPhoneNumber("+976\(phone)", uiDelegate: nil)
    }

    func verifyOTP(verificationID: String, code: String) async throws -> String {
        guard FirebaseConfig.isConfigured else {
            throw AuthError.notConfigured
        }
        let credential = PhoneAuthProvider.provider(auth: FirebaseConfig.auth).credential(
            withVerificationID: verificationID,
            verificationCode: code
        )
        let result = try await FirebaseConfig.auth.signIn(with: credential)
        return result.user.uid
    }
}

@MainActor
@Observable
final class AdminLoginStore {
    private enum AuthAction {
        case sendOTP
        case verifyOTP
    }

    private let authClient: AdminOTPAuthenticating

    var phone = ""
    var otp = ""
    var verificationID: String?
    var isLoading = false
    var errorMessage: String?
    var step: AdminLoginStep = .phone

    init(initialPhone: String = "", authClient: AdminOTPAuthenticating? = nil) {
        self.authClient = authClient ?? FirebaseAdminOTPClient()
        phone = normalizeLocalPhone(initialPhone)
    }

    var canSendOTP: Bool {
        phone.count == 8 && !isLoading
    }

    var canVerifyOTP: Bool {
        otp.count == 6 && !isLoading
    }

    var formattedPhone: String {
        "+976 \(phone)"
    }

    func updatePhone(_ value: String) {
        phone = normalizeLocalPhone(value)
        errorMessage = nil
    }

    func updateOTP(_ value: String) {
        otp = String(value.filter(\.isNumber).prefix(6))
        errorMessage = nil
    }

    func resetToPhoneStep() {
        step = .phone
        otp = ""
        errorMessage = nil
    }

    func sendOTP() async {
        guard canSendOTP else {
            errorMessage = "Утасны дугаараа зөв оруулна уу"
            return
        }

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            verificationID = try await authClient.sendOTP(phone: phone)
            step = .otp
        } catch {
            errorMessage = mapAuthErrorMessage(error, action: .sendOTP)
        }
    }

    func verifyOTP() async -> String? {
        guard canVerifyOTP else {
            errorMessage = "6 оронтой кодоо оруулна уу"
            return nil
        }

        guard let verificationID else {
            errorMessage = "Алдаа гарлаа. Дахин оролдоно уу."
            return nil
        }

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            return try await authClient.verifyOTP(verificationID: verificationID, code: otp)
        } catch {
            errorMessage = mapAuthErrorMessage(error, action: .verifyOTP)
            return nil
        }
    }

    private func mapAuthErrorMessage(_ error: Error, action: AuthAction) -> String {
        if let authError = error as? AuthError, let description = authError.errorDescription {
            return description
        }

        let nsError = error as NSError
        switch nsError.code {
        case AuthErrorCode.invalidPhoneNumber.rawValue:
            return "Утасны дугаар буруу байна"
        case AuthErrorCode.invalidVerificationCode.rawValue:
            return "Баталгаажуулах код буруу байна"
        case AuthErrorCode.sessionExpired.rawValue:
            return "Кодын хугацаа дууссан. Дахин код аваад оролдоно уу"
        case AuthErrorCode.networkError.rawValue:
            return "Интернэт холболтоо шалгаад дахин оролдоно уу"
        case AuthErrorCode.quotaExceeded.rawValue, AuthErrorCode.tooManyRequests.rawValue:
            return "Код илгээх дээд хязгаарт хүрсэн байна. Түр хүлээгээд дахин оролдоно уу"
        case AuthErrorCode.appNotAuthorized.rawValue, AuthErrorCode.invalidAppCredential.rawValue:
            return "Аппын баталгаажуулалт амжилтгүй боллоо. Дахин оролдоно уу"
        default:
            switch action {
            case .sendOTP:
                return "Код илгээхэд алдаа гарлаа. Дахин оролдоно уу"
            case .verifyOTP:
                return "Код баталгаажуулахад алдаа гарлаа. Дахин оролдоно уу"
            }
        }
    }

    private func normalizeLocalPhone(_ value: String) -> String {
        let digits = value.filter(\.isNumber)
        if digits.hasPrefix("976"), digits.count >= 11 {
            return String(digits.dropFirst(3).prefix(8))
        }
        if digits.count > 8 {
            return String(digits.suffix(8))
        }
        return String(digits.prefix(8))
    }
}
