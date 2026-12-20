import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// Service for recording client-side alerts without shipping a backend secret.
public final class AlertService {
    public static let shared = AlertService()

    private init() {}

    // MARK: - Alert Types

    public enum AlertType: String {
        case appError = "app_error"
        case searchFailed = "search_failed"
        case versionOutdated = "version_outdated"
        case firebaseError = "firebase_error"
        case networkError = "network_error"
        case paymentAbandoned = "payment_abandoned"
        case authError = "auth_error"
        case critical = "critical"
    }

    // MARK: - Send Alert

    public func send(
        type: AlertType,
        details: [String: Any]
    ) {
        Task {
            await sendAsync(type: type, details: details)
        }
    }

    private func sendAsync(
        type: AlertType,
        details: [String: Any]
    ) async {
        var enrichedDetails = details
#if canImport(UIKit)
        enrichedDetails["device"] = UIDevice.current.model
        enrichedDetails["os_version"] = UIDevice.current.systemVersion
#else
        enrichedDetails["device"] = ProcessInfo.processInfo.hostName
        enrichedDetails["os_version"] = ProcessInfo.processInfo.operatingSystemVersionString
#endif
        enrichedDetails["app_version"] = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
        enrichedDetails["build"] = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "unknown"
        enrichedDetails["timestamp"] = ISO8601DateFormatter().string(from: Date())
        NSLog("REFLEX client alert [%@]: %@", type.rawValue, String(describing: enrichedDetails))
    }

    // MARK: - Convenience Methods

    public func sendError(_ error: Error, context: String) {
        send(type: .appError, details: [
            "error": error.localizedDescription,
            "context": context
        ])
    }

    public func sendFirebaseError(_ error: Error, operation: String) {
        send(type: .firebaseError, details: [
            "error": error.localizedDescription,
            "operation": operation
        ])
    }

    public func sendSearchError(_ error: Error, query: String) {
        send(type: .searchFailed, details: [
            "error": error.localizedDescription,
            "query": query
        ])
    }

    public func sendVersionAlert(currentVersion: String, minimumVersion: String) {
        send(type: .versionOutdated, details: [
            "current_version": currentVersion,
            "minimum_version": minimumVersion
        ])
    }

    public func sendPaymentAbandoned(orderId: String, amount: Decimal, stage: String) {
        send(type: .paymentAbandoned, details: [
            "order_id": orderId,
            "amount": "\(amount)",
            "stage": stage
        ])
    }

    public func sendCritical(_ message: String, details: [String: Any] = [:]) {
        var allDetails = details
        allDetails["message"] = message
        send(type: .critical, details: allDetails)
    }
}
