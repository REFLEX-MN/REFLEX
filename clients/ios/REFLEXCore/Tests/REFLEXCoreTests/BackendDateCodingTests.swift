import XCTest
@testable import REFLEXCore

final class BackendDateCodingTests: XCTestCase {
    private struct Payload: Codable, Sendable {
        let createdAt: Date
    }

    func testDecodesFractionalSecondsAndTimeZoneOffsets() throws {
        let values = [
            "2026-09-05T12:34:56.123Z",
            "2026-09-05T20:34:56.123+08:00",
            "2026-09-05T05:34:56.123-07:00"
        ]
        let expected = try JSONDecoder.backendDecoder.decode(Payload.self, from: data(values[0])).createdAt
        for value in values {
            let decoded = try JSONDecoder.backendDecoder.decode(Payload.self, from: data(value))
            XCTAssertEqual(decoded.createdAt.timeIntervalSince1970, expected.timeIntervalSince1970, accuracy: 0.000001)
        }
        let whole = try JSONDecoder.backendDecoder.decode(Payload.self, from: data("2026-09-05T12:34:56Z"))
        XCTAssertEqual(expected.timeIntervalSince(whole.createdAt), 0.123, accuracy: 0.000001)
    }

    func testRoundTripsDiskCacheDatesWithoutFractionalSeconds() throws {
        let expected = Payload(createdAt: Date(timeIntervalSince1970: 1700000000))
        let encoded = try JSONEncoder.backendEncoder.encode(expected)
        let decoded = try JSONDecoder.backendDecoder.decode(Payload.self, from: encoded)
        XCTAssertEqual(decoded.createdAt, expected.createdAt)
    }

    func testInvalidDatesStillFailDecoding() {
        for value in ["", "not-a-date", "2026-09-05"] {
            XCTAssertThrowsError(try JSONDecoder.backendDecoder.decode(Payload.self, from: data(value)))
        }
    }

    func testDecodesConcurrentCatalogResponses() async throws {
        let payload = data("2026-09-05T12:34:56.123Z")
        let expected = try JSONDecoder.backendDecoder.decode(Payload.self, from: payload).createdAt
        let dates = try await withThrowingTaskGroup(of: Date.self) { group in
            for _ in 0..<100 {
                group.addTask {
                    try JSONDecoder.backendDecoder.decode(Payload.self, from: payload).createdAt
                }
            }
            var results: [Date] = []
            for try await date in group { results.append(date) }
            return results
        }
        XCTAssertEqual(dates.count, 100)
        XCTAssertTrue(dates.allSatisfy { $0 == expected })
    }

    func testCatalogDateDecodingPerformance() throws {
        let payload = Data(("[" + Array(repeating: "{\"createdAt\":\"2026-09-05T12:34:56.123Z\"}", count: 1000).joined(separator: ",") + "]").utf8)
        measure {
            XCTAssertEqual(try? JSONDecoder.backendDecoder.decode([Payload].self, from: payload).count, 1000)
        }
    }

    private func data(_ timestamp: String) -> Data {
        Data("{\"createdAt\":\"\(timestamp)\"}".utf8)
    }
}
