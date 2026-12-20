import Foundation

public actor BoxfoxMetadataService {
    public static let shared = BoxfoxMetadataService()

    private let apiClient: APIClientProtocol

    public init(apiClient: APIClientProtocol = APIClient.shared) {
        self.apiClient = apiClient
    }

    public func fetchGeoMetadata() async throws -> BoxfoxGeoMetadata {
        let response: BackendBoxfoxGeoMetadataDTO = try await apiClient.request(
            "/v1/delivery/metadata/boxfox",
            method: .get,
            body: nil,
            requiresAuth: false,
            requiresAppCheck: true,
            idempotencyKey: nil,
            queryItems: nil
        )
        return response.toDomain()
    }
}

private struct BackendBoxfoxGeoMetadataDTO: Decodable, Sendable {
    let duuregList: [BoxfoxDistrict]
    let horooList: [BoxfoxHoroo]

    func toDomain() -> BoxfoxGeoMetadata {
        BoxfoxGeoMetadata(districts: duuregList, horoos: horooList)
    }
}
