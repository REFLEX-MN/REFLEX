import Foundation
import REFLEXCore

// The v2 home config: a hero campaign banner plus an optional full-screen
// takeover shown to customers. This is separate from the legacy
// HomeSettings (featured sections), which stays under the menu tab.

// PUT /v1/admin/home-config validates with Zod `.nullable()` fields: every
// key must be present, with JSON null for "unset". Synthesized Codable would
// OMIT nil optionals and 400 the save (making it impossible to clear a
// kicker, end date, or the whole campaign/takeover), so each type encodes
// explicitly with `encodeNil` for nil values.

nonisolated struct AdminHomeCampaignConfig: Codable, Equatable, Sendable {
    var title: String
    var kicker: String?
    var imageUrl: String
    /// Muted looping cover video; imageUrl stays the poster/fallback.
    var videoUrl: String?
    var deepLink: String?

    private enum CodingKeys: String, CodingKey {
        case title, kicker, imageUrl, videoUrl, deepLink
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(title, forKey: .title)
        try container.encodeNullable(kicker, forKey: .kicker)
        try container.encode(imageUrl, forKey: .imageUrl)
        try container.encodeNullable(videoUrl, forKey: .videoUrl)
        try container.encodeNullable(deepLink, forKey: .deepLink)
    }
}

nonisolated struct AdminHomeTakeoverConfig: Codable, Equatable, Sendable {
    var active: Bool
    var title: String
    var subtitle: String?
    var imageUrl: String
    /// Muted looping cover video; imageUrl stays the poster/fallback.
    var videoUrl: String?
    var deepLink: String?
    /// ISO 8601 datetime; nil means the takeover has no scheduled end.
    var endsAt: String?

    private enum CodingKeys: String, CodingKey {
        case active, title, subtitle, imageUrl, videoUrl, deepLink, endsAt
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(active, forKey: .active)
        try container.encode(title, forKey: .title)
        try container.encodeNullable(subtitle, forKey: .subtitle)
        try container.encode(imageUrl, forKey: .imageUrl)
        try container.encodeNullable(videoUrl, forKey: .videoUrl)
        try container.encodeNullable(deepLink, forKey: .deepLink)
        try container.encodeNullable(endsAt, forKey: .endsAt)
    }
}

/// v2.3 live announcement: a switch pointing customers at the Facebook Live
/// stream. `url` must be an https link while `active` is on (backend rule).
nonisolated struct AdminHomeLiveConfig: Codable, Equatable, Sendable {
    var active: Bool
    var url: String
    var title: String?

    private enum CodingKeys: String, CodingKey {
        case active, url, title
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(active, forKey: .active)
        try container.encode(url, forKey: .url)
        try container.encodeNullable(title, forKey: .title)
    }
}

nonisolated struct AdminHomeConfig: Codable, Equatable, Sendable {
    var campaign: AdminHomeCampaignConfig?
    var takeover: AdminHomeTakeoverConfig?
    var live: AdminHomeLiveConfig?

    private enum CodingKeys: String, CodingKey {
        case campaign, takeover, live
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeNullable(campaign, forKey: .campaign)
        try container.encodeNullable(takeover, forKey: .takeover)
        try container.encodeNullable(live, forKey: .live)
    }
}

private extension KeyedEncodingContainer {
    /// Encodes the value, or explicit JSON null when nil (never omits the key).
    nonisolated mutating func encodeNullable<Value: Encodable>(_ value: Value?, forKey key: Key) throws {
        if let value {
            try encode(value, forKey: key)
        } else {
            try encodeNil(forKey: key)
        }
    }
}

protocol AdminHomeConfigServicing: Sendable {
    func fetchHomeConfig() async throws -> AdminHomeConfig
    func saveHomeConfig(_ config: AdminHomeConfig) async throws -> AdminHomeConfig
}

struct LiveAdminHomeConfigService: AdminHomeConfigServicing {
    // Chosen to mirror the existing GET/PUT /v1/admin/home-settings pair;
    // the payload matches the documented v2 contract
    // (campaign { title, kicker?, imageUrl, deepLink? },
    //  takeover { active, title, subtitle?, imageUrl, deepLink?, endsAt? },
    //  live { active, url, title? } since v2.3).
    private static let path = "/v1/admin/home-config"

    private let apiClient: APIClientProtocol

    init(apiClient: APIClientProtocol = APIClient.shared) {
        self.apiClient = apiClient
    }

    func fetchHomeConfig() async throws -> AdminHomeConfig {
        try await apiClient.request(
            Self.path,
            method: .get,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: nil,
            queryItems: nil
        )
    }

    func saveHomeConfig(_ config: AdminHomeConfig) async throws -> AdminHomeConfig {
        try await apiClient.request(
            Self.path,
            method: .put,
            body: config,
            requiresAuth: true,
            requiresAppCheck: true,
            idempotencyKey: UUID().uuidString,
            queryItems: nil
        )
    }
}
