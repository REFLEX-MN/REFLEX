import Foundation
import REFLEXCore

// MARK: - Product Review

/// A review for a product from a customer
nonisolated struct ProductReview: Identifiable, Codable {
    let id: String
    let productId: String
    let userId: String
    let userName: String
    let rating: Int  // 1-5 stars
    let title: String?
    let comment: String?
    let createdAt: Date
    let isVerifiedPurchase: Bool
    var status: ReviewStatus

    enum ReviewStatus: String, Codable {
        case pending
        case approved
        case rejected
    }

    init(
        id: String = UUID().uuidString,
        productId: String,
        userId: String,
        userName: String,
        rating: Int,
        title: String? = nil,
        comment: String? = nil,
        createdAt: Date = Date(),
        isVerifiedPurchase: Bool = false,
        status: ReviewStatus = .pending
    ) {
        self.id = id
        self.productId = productId
        self.userId = userId
        self.userName = userName
        self.rating = max(1, min(5, rating))
        self.title = title
        self.comment = comment
        self.createdAt = createdAt
        self.isVerifiedPurchase = isVerifiedPurchase
        self.status = status
    }

    // For Firestore
    var dictionary: [String: Any] {
        var dict: [String: Any] = [
            "id": id,
            "productId": productId,
            "userId": userId,
            "userName": userName,
            "rating": rating,
            "createdAt": createdAt,
            "isVerifiedPurchase": isVerifiedPurchase,
            "status": status.rawValue
        ]
        if let title = title { dict["title"] = title }
        if let comment = comment { dict["comment"] = comment }
        return dict
    }
}

// MARK: - App Feedback

/// Feedback about the app from users
nonisolated struct AppFeedback: Identifiable, Codable {
    let id: String
    let userId: String
    let type: FeedbackType
    let message: String
    let npsRating: Int?  // 0-10 Net Promoter Score
    let createdAt: Date
    let appVersion: String?
    let deviceInfo: String?

    enum FeedbackType: String, Codable, CaseIterable {
        case bug = "bug"
        case feature = "feature"
        case general = "general"

        var displayName: String {
            switch self {
            case .bug: return "Алдаа мэдэгдэх"
            case .feature: return "Санал хүсэлт"
            case .general: return "Ерөнхий"
            }
        }

        var icon: String {
            switch self {
            case .bug: return "ladybug"
            case .feature: return "lightbulb"
            case .general: return "bubble.left.and.bubble.right"
            }
        }
    }

    init(
        id: String = UUID().uuidString,
        userId: String,
        type: FeedbackType,
        message: String,
        npsRating: Int? = nil,
        createdAt: Date = Date(),
        appVersion: String? = nil,
        deviceInfo: String? = nil
    ) {
        self.id = id
        self.userId = userId
        self.type = type
        self.message = message
        self.npsRating = npsRating
        self.createdAt = createdAt
        self.appVersion = appVersion
        self.deviceInfo = deviceInfo
    }

    // For Firestore
    var dictionary: [String: Any] {
        var dict: [String: Any] = [
            "id": id,
            "userId": userId,
            "type": type.rawValue,
            "message": message,
            "createdAt": createdAt
        ]
        if let nps = npsRating { dict["npsRating"] = nps }
        if let version = appVersion { dict["appVersion"] = version }
        if let device = deviceInfo { dict["deviceInfo"] = device }
        return dict
    }
}

// MARK: - Review Statistics

/// Aggregated review statistics for a product
nonisolated struct ReviewStats {
    let totalReviews: Int
    let averageRating: Double
    let ratingDistribution: [Int: Int]  // rating -> count

    var formattedAverageRating: String {
        String(format: "%.1f", averageRating)
    }

    static let empty = ReviewStats(
        totalReviews: 0,
        averageRating: 0,
        ratingDistribution: [1: 0, 2: 0, 3: 0, 4: 0, 5: 0]
    )
}
