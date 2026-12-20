import Foundation

/// Cart edits and checkout receipts share one atomic file. Callers must finish
/// reconciliation before acknowledging the paid checkout's recovery record.
@MainActor
public final class CartPersistence {
    private struct AppliedOrder: Codable, Hashable {
        let orderId: String
        let customerId: String
    }

    private struct Snapshot: Codable {
        var items: [CartItem] = []
        var appliedOrders: Set<AppliedOrder> = []
    }

    private let fileURL: URL
    private let writeData: (Data, URL) throws -> Void
    private var legacyData: Data?

    /// No app paths or shared defaults are used unless supplied by the caller.
    public convenience init(fileURL: URL, legacyData: Data? = nil) {
        self.init(fileURL: fileURL, legacyData: legacyData, writeData: { data, url in
            try data.write(to: url, options: .atomic)
        })
    }

    init(fileURL: URL, legacyData: Data? = nil, writeData: @escaping (Data, URL) throws -> Void) {
        self.fileURL = fileURL
        self.legacyData = legacyData
        self.writeData = writeData
    }

    public func loadItems() throws -> [CartItem] {
        try loadSnapshot().items
    }

    /// Synchronous edits keep all receipts, including those from earlier runs.
    public func saveItems(_ items: [CartItem]) throws {
        var snapshot = try loadSnapshot()
        snapshot.items = items
        try persist(snapshot)
    }

    public func reconcile(
        orderId: String,
        customerId: String,
        items: [CartItem],
        after checkout: CheckoutCartUpdate
    ) throws -> [CartItem] {
        var snapshot = try loadSnapshot()
        let receipt = AppliedOrder(orderId: orderId, customerId: customerId)
        snapshot.items = snapshot.appliedOrders.contains(receipt) ? items : checkout.applying(to: items)
        snapshot.appliedOrders.insert(receipt)
        // A failed write changes neither the saved cart nor its receipts.
        try persist(snapshot)
        return snapshot.items
    }

    /// An empty snapshot also prevents stale legacy defaults from coming back.
    public func clear() throws {
        do {
            try persist(Snapshot())
        } catch {
            // A full disk can reject an atomic replacement. Truncating the
            // existing file needs no new space and leaves a durable tombstone.
            let file = try FileHandle(forWritingTo: fileURL)
            defer { try? file.close() }
            try file.truncate(atOffset: 0)
            try file.synchronize()
            legacyData = nil
        }
    }

    private func loadSnapshot() throws -> Snapshot {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch CocoaError.fileReadNoSuchFile {
            guard let legacyData else { return Snapshot() }
            return Snapshot(items: try JSONDecoder().decode([CartItem].self, from: legacyData))
        }
        if data.isEmpty { return Snapshot() } // Logout tombstone after a failed atomic replacement.
        // Never fall back to the legacy cart after a file read/decode failure:
        // it may predate a checkout whose receipt is in this file.
        return try JSONDecoder().decode(Snapshot.self, from: data)
    }

    private func persist(_ snapshot: Snapshot) throws {
        let data = try JSONEncoder().encode(snapshot)
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try writeData(data, fileURL)
        legacyData = nil
    }
}
