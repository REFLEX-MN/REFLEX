import Foundation
import FirebaseFirestore

@Observable
public class OrderService {
    public static let shared = OrderService()

    public var orders: [Order] = []
    public var isLoading = false
    public var error: Error?

    private var ordersListener: ListenerRegistration?
    @MainActor private var fetchGeneration = UUID()
    @MainActor private var fetchedUserId: String?
    private let apiClient: APIClientProtocol

    public init(apiClient: APIClientProtocol = APIClient.shared) {
        self.apiClient = apiClient
    }

    deinit {
        ordersListener?.remove()
    }

    // MARK: - Fetch User Orders

    @MainActor
    public func fetchOrders() async throws -> [Order] {
        try Task.checkCancellation()
        let generation = UUID()
        fetchGeneration = generation
        defer {
            if fetchGeneration == generation { isLoading = false }
        }
        guard FirebaseConfig.isConfigured,
              let userId = await resolveCurrentUserId() else {
            if fetchGeneration == generation {
                orders = []
                fetchedUserId = nil
                error = nil
                isLoading = false
            }
            try Task.checkCancellation()
            return []
        }
        try Task.checkCancellation()
        guard FirebaseConfig.currentUserId == userId else { throw CancellationError() }

        if fetchGeneration == generation {
            if fetchedUserId != userId {
                orders = []
                fetchedUserId = userId
            }
            error = nil
            isLoading = true
        }

        do {
            let snapshot = try await FirebaseConfig.ordersCollection
                .whereField("userId", isEqualTo: userId)
                .order(by: "createdAt", descending: true)
                .getDocuments()

            try Task.checkCancellation()
            guard FirebaseConfig.currentUserId == userId else { throw CancellationError() }
            let fetchedOrders = snapshot.documents.compactMap { doc in
                parseOrderDocument(doc)
            }
            if fetchGeneration == generation { orders = fetchedOrders }
            return fetchedOrders
        } catch {
            try Task.checkCancellation()
            guard FirebaseConfig.currentUserId == userId else { throw CancellationError() }
            if fetchGeneration == generation { self.error = error }
            throw error
        }
    }

    private func resolveCurrentUserId(
        retries: Int = 20,
        retryDelayNanoseconds: UInt64 = 100_000_000
    ) async -> String? {
        for attempt in 0..<retries {
            if let userId = FirebaseConfig.currentUserId, !userId.isEmpty {
                return userId
            }

            if attempt < retries - 1 {
                try? await Task.sleep(nanoseconds: retryDelayNanoseconds)
            }
        }

        return FirebaseConfig.currentUserId
    }

    // MARK: - Fetch Orders by Phone (No Auth Required)

    public func fetchOrdersByPhone(phone: String) async throws -> [Order] {
        guard FirebaseConfig.isConfigured else {
            return []
        }

        let normalizedPhone = normalizeOrderPhone(phone)
        guard normalizedPhone.count == 8 else { return [] }

        let primarySnapshot = try await FirebaseConfig.ordersCollection
            .whereField("phone", isEqualTo: normalizedPhone)
            .order(by: "createdAt", descending: true)
            .getDocuments()

        let primaryOrders = primarySnapshot.documents.compactMap { doc in
            parseOrderDocument(doc)
        }
        if !primaryOrders.isEmpty {
            return primaryOrders
        }

        let prefixedSnapshot = try await FirebaseConfig.ordersCollection
            .whereField("phone", isEqualTo: "+976\(normalizedPhone)")
            .order(by: "createdAt", descending: true)
            .getDocuments()

        return prefixedSnapshot.documents.compactMap { doc in
            parseOrderDocument(doc)
        }
    }

    // MARK: - Listen to Orders (Real-time)

    public func listenToOrders() {
        guard FirebaseConfig.isConfigured,
              let userId = FirebaseConfig.currentUserId else {
            return
        }

        // Remove existing listener
        ordersListener?.remove()

        ordersListener = FirebaseConfig.ordersCollection
            .whereField("userId", isEqualTo: userId)
            .order(by: "createdAt", descending: true)
            .addSnapshotListener { [weak self] snapshot, error in
                guard let self, let documents = snapshot?.documents else {
                    return
                }

                let parsed = documents.compactMap { self.parseOrderDocument($0) }
                Task { @MainActor in
                    self.orders = parsed
                }
            }
    }

    public func stopListeningToOrders() {
        ordersListener?.remove()
        ordersListener = nil
    }

    public func archiveOrder(orderId: String) async throws {
        do {
            let _: OrderMutationResponse = try await apiClient.request(
                "/v1/orders/\(orderId)/archive",
                method: .post,
                body: nil,
                requiresAuth: true,
                requiresAppCheck: false,
                idempotencyKey: nil,
                queryItems: nil
            )
            updateLocalOrderArchiveStatus(orderId: orderId, customerArchivedAt: Date())
        } catch {
            self.error = error
            throw error
        }
    }

    public func unarchiveOrder(orderId: String) async throws {
        do {
            let _: OrderMutationResponse = try await apiClient.request(
                "/v1/orders/\(orderId)/unarchive",
                method: .post,
                body: nil,
                requiresAuth: true,
                requiresAppCheck: false,
                idempotencyKey: nil,
                queryItems: nil
            )
            updateLocalOrderArchiveStatus(orderId: orderId, customerArchivedAt: nil)
        } catch {
            self.error = error
            throw error
        }
    }

    // MARK: - Order Timeline

    /// GET /v1/orders/{orderId}/timeline (owner or admin). Steps are derived
    /// server-side from orderEvents; `at` is nil for steps not reached yet.
    public func fetchOrderTimeline(orderId: String) async throws -> OrderTimeline {
        try await apiClient.request(
            "/v1/orders/\(orderId)/timeline",
            method: .get,
            body: nil,
            requiresAuth: true,
            requiresAppCheck: false,
            idempotencyKey: nil,
            queryItems: nil
        )
    }

    // MARK: - Private Helpers

    private func parseOrderDocument(_ doc: DocumentSnapshot) -> Order? {
        guard let data = doc.data() else { return nil }
        return parseOrderData(id: doc.documentID, data: data)
    }

    func parseOrderData(id: String, data: [String: Any]) -> Order? {
        let itemsData = data["items"] as? [[String: Any]] ?? []
        let items = itemsData.compactMap { itemData -> OrderItem? in
            guard let productIdString = itemData["productId"] as? String,
                  let productName = itemData["productName"] as? String,
                  let size = itemData["size"] as? String,
                  let quantity = extractInt(itemData["quantity"]),
                  let price = extractDecimal(itemData["unitPrice"] ?? itemData["price"]) else {
                return nil
            }
            let productId = UUID(uuidString: productIdString) ?? productIdString.deterministicUUID
            return OrderItem(
                productId: productId,
                productName: productName,
                productImageURL: extractString(itemData["productImageUrl"] ?? itemData["imageUrl"] ?? itemData["imageURL"]),
                size: size,
                quantity: quantity,
                price: price,
                color: extractString(itemData["color"])
            )
        }

        let statusString = data["status"] as? String ?? "pending"
        let paymentStatusString = data["paymentStatus"] as? String ?? "pending"
        let createdAt = extractDate(data["createdAt"]) ?? Date()

        let address = extractAddressString(data)
        let deliveryOption = (data["deliveryOption"] as? String) ?? ""

        return Order(
            id: id,
            phone: normalizeOrderPhone(data["phone"] as? String ?? ""),
            address: address,
            deliveryOption: deliveryOption,
            items: items,
            total: extractDecimal(data["total"]) ?? 0,
            status: OrderStatus(rawValue: statusString) ?? .pending,
            paymentMethod: data["paymentMethod"] as? String ?? "",
            paymentStatus: PaymentStatus(rawValue: paymentStatusString) ?? .pending,
            createdAt: createdAt,
            customerArchivedAt: extractDate(data["customerArchivedAt"]),
            deliveryStatusExternal: data["deliveryStatusExternal"] as? String,
            deliveryStatusSource: data["deliveryStatusSource"] as? String
        )
    }

    private func updateLocalOrderArchiveStatus(orderId: String, customerArchivedAt: Date?) {
        if let index = orders.firstIndex(where: { $0.id == orderId }) {
            let oldOrder = orders[index]
            orders[index] = Order(
                id: oldOrder.id,
                phone: oldOrder.phone,
                address: oldOrder.address,
                deliveryOption: oldOrder.deliveryOption,
                items: oldOrder.items,
                total: oldOrder.total,
                status: oldOrder.status,
                paymentMethod: oldOrder.paymentMethod,
                paymentStatus: oldOrder.paymentStatus,
                createdAt: oldOrder.createdAt,
                customerArchivedAt: customerArchivedAt,
                deliveryStatusExternal: oldOrder.deliveryStatusExternal,
                deliveryStatusSource: oldOrder.deliveryStatusSource
            )
        }
    }

    private func normalizeOrderPhone(_ raw: String) -> String {
        let digits = raw.filter { $0.isNumber }
        if digits.count >= 11 && digits.hasPrefix("976") {
            return String(digits.suffix(8))
        }
        if digits.count >= 8 {
            return String(digits.suffix(8))
        }
        return digits
    }

    private func extractAddressString(_ data: [String: Any]) -> String {
        if let direct = data["address"] as? String,
           !direct.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return direct
        }

        if let legacy = data["deliveryAddress"] as? String,
           !legacy.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return legacy
        }

        guard let structured = data["deliveryAddress"] as? [String: Any] else {
            return ""
        }

        if let formatted = structured["formatted"] as? String,
           !formatted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return formatted
        }

        if let formattedAddress = structured["formattedAddress"] as? String,
           !formattedAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return formattedAddress
        }

        return [
            structured["city"] as? String,
            structured["district"] as? String,
            structured["khoroo"] as? String,
            structured["building"] as? String,
            structured["apartment"] as? String,
        ]
        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
        .joined(separator: ", ")
    }

    private func extractString(_ value: Any?) -> String? {
        guard let string = value as? String,
              !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return string
    }

    private func extractInt(_ value: Any?) -> Int? {
        if let int = value as? Int {
            return int
        }
        if let number = value as? NSNumber {
            return number.intValue
        }
        return nil
    }

    private func extractDecimal(_ value: Any?) -> Decimal? {
        if let decimal = value as? Decimal {
            return decimal
        }
        if let double = value as? Double {
            return Decimal(double)
        }
        if let int = value as? Int {
            return Decimal(int)
        }
        if let number = value as? NSNumber {
            return number.decimalValue
        }
        return nil
    }

    private func extractDate(_ value: Any?) -> Date? {
        if let timestamp = value as? Timestamp {
            return timestamp.dateValue()
        }
        if let date = value as? Date {
            return date
        }
        if let string = value as? String {
            return OrderServiceDateParser.fractionalSecondsDate(from: string)
                ?? OrderServiceDateParser.internetDate(from: string)
        }
        return nil
    }
}

// MARK: - Order Models

private struct OrderMutationResponse: Decodable {
    let ok: Bool
}

private enum OrderServiceDateParser {
    private static let fractionalSecondsFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let internetFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    static func fractionalSecondsDate(from value: String) -> Date? {
        fractionalSecondsFormatter.date(from: value)
    }

    static func internetDate(from value: String) -> Date? {
        internetFormatter.date(from: value)
    }
}

// MARK: - Order Timeline Models

public struct OrderTimeline: Codable, Sendable {
    public let orderId: String
    public let status: String
    public let steps: [OrderTimelineStep]

    public init(orderId: String, status: String, steps: [OrderTimelineStep]) {
        self.orderId = orderId
        self.status = status
        self.steps = steps
    }
}

public struct OrderTimelineStep: Codable, Sendable {
    public let type: OrderTimelineStepType
    public let at: Date?
    public let done: Bool

    public init(type: OrderTimelineStepType, at: Date?, done: Bool) {
        self.type = type
        self.at = at
        self.done = done
    }
}

public enum OrderTimelineStepType: String, Codable, Sendable, CaseIterable {
    case created
    case paid
    case confirmed
    /// Preorder wait between confirmed and shipped: payment is done, the
    /// goods have not arrived at the store yet. Only sent for orders that
    /// contain preorder items.
    case awaitingStock = "awaiting_stock"
    case shipped
    case delivered
    case cancelled
    case refundRequested = "refund_requested"
    case refunded

    /// Mongolian step labels shared with Android (docs/v2-design.md).
    public var displayName: String {
        switch self {
        case .created: return "Захиалга үүссэн"
        case .paid: return "Төлбөр төлөгдсөн"
        case .confirmed: return "Баталгаажсан"
        case .awaitingStock: return "Бараа ирэхийг хүлээж байна"
        case .shipped: return "Хүргэлтэнд гарсан"
        case .delivered: return "Хүргэгдсэн"
        case .cancelled: return "Цуцлагдсан"
        case .refundRequested: return "Буцаалт хүссэн"
        case .refunded: return "Буцаагдсан"
        }
    }

    public func displayName(isPickup: Bool) -> String {
        switch (self, isPickup) {
        case (.shipped, true): return "Авахад бэлэн"
        case (.delivered, true): return "Авч дууссан"
        default: return displayName
        }
    }

    /// Terminal branches read as failures/exits rather than progress.
    public var isTerminalBranch: Bool {
        switch self {
        case .cancelled, .refundRequested, .refunded: return true
        default: return false
        }
    }
}

public struct Order: Identifiable {
    public let id: String
    public let phone: String
    public let address: String
    public let deliveryOption: String
    public let items: [OrderItem]
    public let total: Decimal
    public let status: OrderStatus
    public let paymentMethod: String
    public let paymentStatus: PaymentStatus
    public let createdAt: Date
    public let customerArchivedAt: Date?
    public let deliveryStatusExternal: String?
    public let deliveryStatusSource: String?

    public init(
        id: String = UUID().uuidString,
        phone: String,
        address: String,
        deliveryOption: String = "delivery",
        items: [OrderItem],
        total: Decimal,
        status: OrderStatus,
        paymentMethod: String,
        paymentStatus: PaymentStatus,
        createdAt: Date = Date(),
        customerArchivedAt: Date? = nil,
        deliveryStatusExternal: String? = nil,
        deliveryStatusSource: String? = nil
    ) {
        self.id = id
        self.phone = phone
        self.address = address
        self.deliveryOption = Self.normalizeDeliveryOption(deliveryOption, address: address)
        self.items = items
        self.total = total
        self.status = status
        self.paymentMethod = paymentMethod
        self.paymentStatus = paymentStatus
        self.createdAt = createdAt
        self.customerArchivedAt = customerArchivedAt
        self.deliveryStatusExternal = deliveryStatusExternal
        self.deliveryStatusSource = deliveryStatusSource
    }

    public var shortDisplayId: String {
        String(id.prefix(8)).uppercased()
    }

    public var isPickup: Bool {
        deliveryOption == "pickup"
    }

    public var fulfillmentDisplayName: String {
        isPickup ? "Дэлгүүрээс авах" : "Хүргэлт"
    }

    public var destinationAddress: String {
        isPickup ? StorefrontInfo.address : address
    }

    public var isArchived: Bool {
        customerArchivedAt != nil
    }

    private static func normalizeDeliveryOption(_ rawValue: String, address: String) -> String {
        let normalized = rawValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if normalized == "pickup" {
            return "pickup"
        }
        if normalized == "delivery" {
            return "delivery"
        }
        return address.contains(StorefrontInfo.pickupLabel) ? "pickup" : "delivery"
    }
}

public struct OrderItem: Codable {
    public let productId: UUID
    public let productName: String
    public let productImageURL: String?
    public let size: String
    public let quantity: Int
    public let price: Decimal
    public let color: String?

    public init(productId: UUID, productName: String, productImageURL: String? = nil, size: String, quantity: Int, price: Decimal, color: String? = nil) {
        self.productId = productId
        self.productName = productName
        self.productImageURL = productImageURL
        self.size = size
        self.quantity = quantity
        self.price = price
        self.color = color
    }
}

public enum OrderStatus: String, Codable, CaseIterable, Sendable {
    case pending = "pending"
    case confirmed = "confirmed"
    case processing = "processing"
    case shipped = "shipped"
    case delivered = "delivered"
    case cancelled = "cancelled"

    public var displayName: String {
        switch self {
        case .pending: return "Хүлээгдэж байна"
        case .confirmed: return "Баталгаажсан"
        case .processing: return "Бэлтгэж байна"
        // Mock wording: ocard, order header and the Захиалгууд profile row
        // all say "Хүргэлтэнд гарсан" for shipped.
        case .shipped: return "Хүргэлтэнд гарсан"
        case .delivered: return "Хүргэгдсэн"
        case .cancelled: return "Цуцлагдсан"
        }
    }

    public func displayName(isPickup: Bool) -> String {
        switch (self, isPickup) {
        case (.shipped, true): return "Авахад бэлэн"
        case (.delivered, true): return "Авч дууссан"
        default: return displayName
        }
    }

    public var shouldNotify: Bool {
        switch self {
        case .confirmed, .processing, .shipped, .delivered, .cancelled:
            return true
        case .pending:
            return false
        }
    }

    public var notificationTitle: String {
        switch self {
        case .pending: return "Захиалга хүлээгдэж байна"
        case .confirmed: return "Захиалга баталгаажлаа"
        case .processing: return "Захиалга бэлтгэгдэж байна"
        case .shipped: return "Захиалга хүргэлтэнд гарлаа"
        case .delivered: return "Захиалга хүргэгдлээ"
        case .cancelled: return "Захиалга цуцлагдлаа"
        }
    }

    public func notificationBody(orderId: String) -> String {
        switch self {
        case .pending:
            return "Таны #\(orderId) захиалга хүлээгдэж байна"
        case .confirmed:
            return "Таны #\(orderId) захиалга баталгаажлаа!"
        case .processing:
            return "Таны #\(orderId) захиалгыг бэлтгэж байна."
        case .shipped:
            return "Таны #\(orderId) захиалга хүргэлтэнд гарлаа!"
        case .delivered:
            return "Таны #\(orderId) захиалга амжилттай хүргэгдлээ!"
        case .cancelled:
            return "Таны #\(orderId) захиалга цуцлагдлаа"
        }
    }
}

public enum PaymentStatus: String, Codable, Sendable {
    case pending = "pending"
    case awaitingPayment = "awaiting_payment"
    case paid = "paid"
    case expired = "expired"
    case failed = "failed"
    case refunded = "refunded"

    public var displayName: String {
        switch self {
        case .pending: return "Төлөгдөөгүй"
        case .awaitingPayment: return "Төлбөр хүлээгдэж байна"
        case .paid: return "Төлөгдсөн"
        case .expired: return "Хугацаа дууссан"
        case .failed: return "Амжилтгүй"
        case .refunded: return "Буцаасан"
        }
    }
}
