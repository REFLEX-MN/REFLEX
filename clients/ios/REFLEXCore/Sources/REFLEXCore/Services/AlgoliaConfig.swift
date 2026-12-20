import Foundation

public enum AlgoliaConfig {
    public static var appId: String { RemoteConfigService.shared.algoliaAppId }
    public static var searchApiKey: String { RemoteConfigService.shared.algoliaSearchApiKey }
    public static let productsIndex = "products"
}
