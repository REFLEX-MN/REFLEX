import Foundation

// MARK: - QPay Invoice

public struct QPayInvoice: Codable {
    public let invoiceId: String
    public let qrText: String
    public let qrImage: String
    public let urls: [QPayDeepLink]
    public let expiresAt: Date

    public init(
        invoiceId: String,
        qrText: String,
        qrImage: String,
        urls: [QPayDeepLink],
        expiresAt: Date = Date().addingTimeInterval(900)
    ) {
        self.invoiceId = invoiceId
        self.qrText = qrText
        self.qrImage = qrImage
        self.urls = urls
        self.expiresAt = expiresAt
    }

    enum CodingKeys: String, CodingKey {
        case invoiceId = "invoice_id"
        case qrText = "qr_text"
        case qrImage = "qr_image"
        case urls
        case expiresAt = "expires_at"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        invoiceId = try container.decodeIfPresent(String.self, forKey: .invoiceId) ?? ""
        qrText = try container.decodeIfPresent(String.self, forKey: .qrText) ?? ""
        qrImage = try container.decodeIfPresent(String.self, forKey: .qrImage) ?? ""
        urls = try container.decodeIfPresent([QPayDeepLink].self, forKey: .urls) ?? []
        expiresAt = try container.decodeIfPresent(Date.self, forKey: .expiresAt) ?? Date().addingTimeInterval(900)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(invoiceId, forKey: .invoiceId)
        try container.encode(qrText, forKey: .qrText)
        try container.encode(qrImage, forKey: .qrImage)
        try container.encode(urls, forKey: .urls)
        try container.encode(expiresAt, forKey: .expiresAt)
    }
}

// MARK: - QPay Deep Link

public struct QPayDeepLink: Codable, Identifiable {
    public var id: String { name }
    public let name: String
    public let description: String
    public let link: String
    public let logo: String?

    public init(name: String, description: String, link: String, logo: String? = nil) {
        self.name = name
        self.description = description
        self.link = link
        self.logo = logo
    }
}

// MARK: - QPay Payment Check Response

public struct QPayPaymentCheckResponse: Codable {
    public let count: Int
    public let paidAmount: String?
    public let rows: [QPayPaymentRow]?

    public init(count: Int, paidAmount: String? = nil, rows: [QPayPaymentRow]? = nil) {
        self.count = count
        self.paidAmount = paidAmount
        self.rows = rows
    }

    enum CodingKeys: String, CodingKey {
        case count
        case paidAmount = "paid_amount"
        case rows
    }

    public var isPaid: Bool {
        count > 0 && rows?.contains(where: { $0.paymentStatus == "PAID" }) == true
    }
}

public struct QPayCheckoutItemRequest: Codable, Sendable {
    public let productId: String
    public let size: String
    public let quantity: Int
    public let color: String?

    public init(productId: String, size: String, quantity: Int, color: String? = nil) {
        self.productId = productId
        self.size = size
        self.quantity = quantity
        self.color = color
    }
}

public struct QPayCheckoutSession {
    public let orderId: String
    public let subtotal: Decimal
    public let deliveryFee: Decimal
    public let total: Decimal
    public let invoice: QPayInvoice

    public init(orderId: String, subtotal: Decimal, deliveryFee: Decimal, total: Decimal, invoice: QPayInvoice) {
        self.orderId = orderId
        self.subtotal = subtotal
        self.deliveryFee = deliveryFee
        self.total = total
        self.invoice = invoice
    }
}

public struct QPayCheckoutStatus {
    public let orderId: String
    public let status: String
    public let paymentStatus: String
    public let isPaid: Bool
    public let invoiceId: String
    public let paidAmount: Decimal?
    public let sessionState: String

    public init(
        orderId: String,
        status: String,
        paymentStatus: String,
        isPaid: Bool,
        invoiceId: String,
        paidAmount: Decimal?,
        sessionState: String
    ) {
        self.orderId = orderId
        self.status = status
        self.paymentStatus = paymentStatus
        self.isPaid = isPaid
        self.invoiceId = invoiceId
        self.paidAmount = paidAmount
        self.sessionState = sessionState
    }
}

public struct QPayPaymentRow: Codable {
    public let paymentId: String
    public let paymentStatus: String
    public let paymentCurrency: String
    public let paymentAmount: String
    public let paymentDate: String?

    public init(paymentId: String, paymentStatus: String, paymentCurrency: String, paymentAmount: String, paymentDate: String? = nil) {
        self.paymentId = paymentId
        self.paymentStatus = paymentStatus
        self.paymentCurrency = paymentCurrency
        self.paymentAmount = paymentAmount
        self.paymentDate = paymentDate
    }

    enum CodingKeys: String, CodingKey {
        case paymentId = "payment_id"
        case paymentStatus = "payment_status"
        case paymentCurrency = "payment_currency"
        case paymentAmount = "payment_amount"
        case paymentDate = "payment_date"
    }
}

// Note: QPayError is defined in QPayService.swift
