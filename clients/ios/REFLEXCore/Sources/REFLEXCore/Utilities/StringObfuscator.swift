import Foundation

/// XOR-based string obfuscation for sensitive credentials
/// These are fallback values when Remote Config is unavailable
public enum ObfuscatedStrings {
    // XOR key: "REFLEX"
    private static let key: [UInt8] = [0x52, 0x45, 0x46, 0x4C, 0x45, 0x58]

    // Pre-computed XOR bytes for Algolia App ID
    public static var algoliaAppId: String {
        deobfuscate([0x1F, 0x15, 0x0B, 0x14, 0x7D, 0x17, 0x01, 0x13, 0x05, 0x0B])
    }

    // Pre-computed XOR bytes for Algolia Search API Key
    public static var algoliaSearchApiKey: String {
        deobfuscate([0x36, 0x76, 0x23, 0x28, 0x21, 0x60, 0x33, 0x20, 0x7F, 0x2E, 0x76, 0x6F, 0x33, 0x77, 0x7F, 0x79, 0x21, 0x3B, 0x64, 0x7C, 0x71, 0x7A, 0x21, 0x6B, 0x62, 0x24, 0x77, 0x79, 0x7D, 0x3A, 0x60, 0x72])
    }

    private static func deobfuscate(_ bytes: [UInt8]) -> String {
        var result = [UInt8]()
        for (i, byte) in bytes.enumerated() {
            result.append(byte ^ key[i % key.count])
        }
        return String(bytes: result, encoding: .utf8) ?? ""
    }
}
