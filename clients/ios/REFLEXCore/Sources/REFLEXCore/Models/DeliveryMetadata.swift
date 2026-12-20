import Foundation

public struct BoxfoxDistrict: Codable, Hashable, Identifiable, Sendable {
    public let id: Int
    public let code: String
    public let name: String

    public init(id: Int, code: String, name: String) {
        self.id = id
        self.code = code
        self.name = name
    }
}

public struct BoxfoxHoroo: Codable, Hashable, Identifiable, Sendable {
    public let id: Int
    public let code: String
    public let name: String
    public let duuregId: Int

    public init(id: Int, code: String, name: String, duuregId: Int) {
        self.id = id
        self.code = code
        self.name = name
        self.duuregId = duuregId
    }
}

public struct BoxfoxGeoMetadata: Codable, Hashable, Sendable {
    public let districts: [BoxfoxDistrict]
    public let horoos: [BoxfoxHoroo]

    public init(districts: [BoxfoxDistrict] = [], horoos: [BoxfoxHoroo] = []) {
        self.districts = districts
        self.horoos = horoos
    }

    public func horoos(for districtId: Int?) -> [BoxfoxHoroo] {
        guard let districtId else { return [] }
        return horoos.filter { $0.duuregId == districtId }
    }

    public func district(named name: String) -> BoxfoxDistrict? {
        let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return nil }
        return districts.first { $0.name.caseInsensitiveCompare(normalized) == .orderedSame }
    }

    public func horoo(districtId: Int?, horooId: Int?, horooName: String) -> BoxfoxHoroo? {
        let candidates = horoos(for: districtId)
        if let horooId, let matchedById = candidates.first(where: { $0.id == horooId }) {
            return matchedById
        }

        let normalized = normalizeHorooName(horooName)
        guard !normalized.isEmpty else { return nil }
        return candidates.first { normalizeHorooName($0.name) == normalized }
    }
}

public struct StructuredDeliveryAddress: Codable, Hashable, Sendable {
    public let district: String
    public let districtId: Int
    public let khoroo: String
    public let horooId: Int
    public let building: String
    public let apartment: String

    public init(
        district: String,
        districtId: Int,
        khoroo: String,
        horooId: Int,
        building: String,
        apartment: String
    ) {
        self.district = district
        self.districtId = districtId
        self.khoroo = khoroo
        self.horooId = horooId
        self.building = building
        self.apartment = apartment
    }

    public var deliveryAddress: String {
        ["Улаанбаатар", district, khoroo, building, apartment]
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    public var boxfoxAddress: String {
        [building, apartment]
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }
}

public func normalizeHorooName(_ value: String) -> String {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return "" }
    let digits = trimmed.filter(\.isNumber)
    if let number = Int(digits), !digits.isEmpty {
        return "\(number)-р хороо"
    }
    return trimmed.lowercased()
}
