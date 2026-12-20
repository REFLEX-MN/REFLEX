import Foundation
import CryptoKit

extension String {
    /// Converts any string into a stable UUID using SHA-256.
    /// The same input string always produces the same UUID.
    public var deterministicUUID: UUID {
        let hash = SHA256.hash(data: Data(utf8))
        let bytes = Array(hash)
        // Use first 16 bytes of the SHA-256 hash to form a UUID
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }
}
