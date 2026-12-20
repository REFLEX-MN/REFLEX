import Foundation

public enum StorefrontInfo {
    public static let phone = "00000000"
    public static let facebookPage = "https://social.example.invalid/shop"
    public static let address = "Demo store, Ulaanbaatar"
    public static let googleMapsShareURLString = "https://maps.example.invalid/store"
    public static let businessHours = "Мягмар - Ням: 11:00 - 19:40"
    public static let deliveryEstimate = "Хүргэлтийн хугацаа: 1-3 ажлын өдөр"
    public static let pickupLabel = "REFLEX дэлгүүрээс авах"
    public static let pickupAddress = "\(pickupLabel), \(address)"

    public static let latitude = 47.9184
    public static let longitude = 106.9177

    public static var phoneURL: URL? {
        URL(string: "tel://\(phone)")
    }

    public static var googleMapsAppURL: URL? {
        URL(string: googleMapsShareURLString)
    }

    public static var googleMapsWebURL: URL? {
        URL(string: googleMapsShareURLString)
    }
}
