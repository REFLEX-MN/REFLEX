import XCTest
import REFLEXCore
@testable import REFLEXAdmin

/// PUT /v1/admin/home-config is validated with Zod `.nullable()` fields:
/// every key must be PRESENT, with JSON null meaning "unset". These tests
/// pin the wire shape (via the same encoder APIClient uses) so a blank
/// kicker, a takeover without an end date, or clearing the whole config can
/// never regress back to omitted keys and a 400.
final class AdminHomeConfigEncodingTests: XCTestCase {
    func testEmptyConfigEncodesExplicitNulls() throws {
        let json = try encode(AdminHomeConfig())

        XCTAssertEqual(json.keys.sorted(), ["campaign", "live", "takeover"])
        XCTAssertTrue(json["campaign"] is NSNull)
        XCTAssertTrue(json["takeover"] is NSNull)
        XCTAssertTrue(json["live"] is NSNull)
    }

    func testLiveEncodesNullForBlankTitle() throws {
        let config = AdminHomeConfig(
            live: AdminHomeLiveConfig(
                active: true,
                url: "https://www.facebook.com/reflex.example/live",
                title: nil
            )
        )

        let json = try encode(config)
        let live = try XCTUnwrap(json["live"] as? [String: Any])

        XCTAssertEqual(live.keys.sorted(), ["active", "title", "url"])
        XCTAssertEqual(live["active"] as? Bool, true)
        XCTAssertEqual(live["url"] as? String, "https://www.facebook.com/reflex.example/live")
        XCTAssertTrue(live["title"] is NSNull)
    }

    func testDecodingConfigWithoutLiveReadsNil() throws {
        // Older backend responses have no `live` key at all.
        let data = Data(#"{"campaign":null,"takeover":null}"#.utf8)
        let config = try JSONDecoder().decode(AdminHomeConfig.self, from: data)

        XCTAssertNil(config.live)
    }

    func testCampaignEncodesNullForBlankOptionals() throws {
        let config = AdminHomeConfig(
            campaign: AdminHomeCampaignConfig(
                title: "RETRO RUNNERS",
                kicker: nil,
                imageUrl: "https://example.com/cover.jpg",
                deepLink: nil
            ),
            takeover: nil
        )

        let json = try encode(config)
        let campaign = try XCTUnwrap(json["campaign"] as? [String: Any])

        XCTAssertEqual(campaign.keys.sorted(), ["deepLink", "imageUrl", "kicker", "title", "videoUrl"])
        XCTAssertEqual(campaign["title"] as? String, "RETRO RUNNERS")
        XCTAssertTrue(campaign["kicker"] is NSNull)
        XCTAssertTrue(campaign["videoUrl"] is NSNull)
        XCTAssertTrue(campaign["deepLink"] is NSNull)
        XCTAssertTrue(json["takeover"] is NSNull)
    }

    func testTakeoverEncodesNullForMissingEndDateAndSubtitle() throws {
        let config = AdminHomeConfig(
            campaign: nil,
            takeover: AdminHomeTakeoverConfig(
                active: true,
                title: "MIDNIGHT DROP",
                subtitle: nil,
                imageUrl: "https://example.com/event.jpg",
                deepLink: nil,
                endsAt: nil
            )
        )

        let json = try encode(config)
        let takeover = try XCTUnwrap(json["takeover"] as? [String: Any])

        XCTAssertEqual(
            takeover.keys.sorted(),
            ["active", "deepLink", "endsAt", "imageUrl", "subtitle", "title", "videoUrl"]
        )
        XCTAssertEqual(takeover["active"] as? Bool, true)
        XCTAssertTrue(takeover["subtitle"] is NSNull)
        XCTAssertTrue(takeover["videoUrl"] is NSNull)
        XCTAssertTrue(takeover["deepLink"] is NSNull)
        XCTAssertTrue(takeover["endsAt"] is NSNull)
    }

    func testPopulatedOptionalsStillEncodeValues() throws {
        let config = AdminHomeConfig(
            campaign: AdminHomeCampaignConfig(
                title: "T",
                kicker: "K",
                imageUrl: "https://example.com/c.jpg",
                videoUrl: "https://example.com/c.mp4",
                deepLink: "reflex://category/shoes"
            ),
            takeover: AdminHomeTakeoverConfig(
                active: false,
                title: "E",
                subtitle: "S",
                imageUrl: "https://example.com/e.jpg",
                videoUrl: "https://example.com/e.mp4",
                deepLink: "https://reflex.example/event",
                endsAt: "2026-09-15T18:00:00Z"
            )
        )

        let json = try encode(config)
        let campaign = try XCTUnwrap(json["campaign"] as? [String: Any])
        let takeover = try XCTUnwrap(json["takeover"] as? [String: Any])

        XCTAssertEqual(campaign["kicker"] as? String, "K")
        XCTAssertEqual(campaign["videoUrl"] as? String, "https://example.com/c.mp4")
        XCTAssertEqual(campaign["deepLink"] as? String, "reflex://category/shoes")
        XCTAssertEqual(takeover["subtitle"] as? String, "S")
        XCTAssertEqual(takeover["videoUrl"] as? String, "https://example.com/e.mp4")
        XCTAssertEqual(takeover["endsAt"] as? String, "2026-09-15T18:00:00Z")
    }

    func testDraftEmptyVideoUrlSavesAsNull() throws {
        var draft = HomeConfigDraft()
        draft.campaignTitle = "T"
        draft.campaignImageUrl = "https://example.com/c.jpg"
        draft.campaignVideoUrl = "   "

        let json = try encode(draft.makeConfig())
        let campaign = try XCTUnwrap(json["campaign"] as? [String: Any])

        XCTAssertTrue(campaign["videoUrl"] is NSNull)

        draft.campaignVideoUrl = " https://example.com/c.mp4 "
        let updated = try encode(draft.makeConfig())
        let updatedCampaign = try XCTUnwrap(updated["campaign"] as? [String: Any])

        XCTAssertEqual(updatedCampaign["videoUrl"] as? String, "https://example.com/c.mp4")
    }

    func testDraftLiveMapping() throws {
        var draft = HomeConfigDraft()

        // Untouched draft clears the config with explicit null.
        var json = try encode(draft.makeConfig())
        XCTAssertTrue(json["live"] is NSNull)

        // Active without an https link can't be saved.
        draft.liveActive = true
        draft.liveUrl = "facebook.com/reflex"
        XCTAssertFalse(draft.isValid)

        draft.liveUrl = " https://www.facebook.com/reflex.example/live "
        draft.liveTitle = "  "
        XCTAssertTrue(draft.isValid)

        json = try encode(draft.makeConfig())
        let live = try XCTUnwrap(json["live"] as? [String: Any])
        XCTAssertEqual(live["active"] as? Bool, true)
        XCTAssertEqual(live["url"] as? String, "https://www.facebook.com/reflex.example/live")
        XCTAssertTrue(live["title"] is NSNull)

        // Switched off, the staged link is kept but customers see nothing.
        draft.liveActive = false
        json = try encode(draft.makeConfig())
        let staged = try XCTUnwrap(json["live"] as? [String: Any])
        XCTAssertEqual(staged["active"] as? Bool, false)
        XCTAssertEqual(staged["url"] as? String, "https://www.facebook.com/reflex.example/live")
    }

    /// Round-trips through the encoder APIClient uses for request bodies.
    private func encode(_ config: AdminHomeConfig) throws -> [String: Any] {
        let data = try JSONEncoder.backendEncoder.encode(config)
        let object = try JSONSerialization.jsonObject(with: data, options: [])
        return try XCTUnwrap(object as? [String: Any])
    }
}
