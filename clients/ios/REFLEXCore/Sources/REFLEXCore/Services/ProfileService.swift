import Foundation
import FirebaseFirestore

@Observable
public class ProfileService {
    public static let shared = ProfileService()

    public var profile: FirestoreProfile?
    public var addresses: [Address] = []
    public var isLoading = false
    public var error: Error?

    private init() {}

    // MARK: - Fetch Profile

    public func fetchProfile(userId: String) async {
        guard FirebaseConfig.isConfigured else { return }

        isLoading = true
        defer { isLoading = false }

        do {
            let doc = try await FirebaseConfig.usersCollection.document(userId).getDocument()

            guard let data = doc.data() else { return }

            let profile = FirestoreProfile(
                id: userId,
                phone: data["phone"] as? String,
                fullName: data["fullName"] as? String,
                email: data["email"] as? String,
                favorites: data["favorites"] as? [String] ?? [],
                createdAt: (data["createdAt"] as? Timestamp)?.dateValue(),
                updatedAt: (data["updatedAt"] as? Timestamp)?.dateValue()
            )

            // Parse addresses
            let addressesData = data["addresses"] as? [[String: Any]] ?? []
            let parsedAddresses = addressesData.compactMap { addr -> Address? in
                guard let id = addr["id"] as? String else { return nil }
                return Address(
                    id: id,
                    userId: userId,
                    fullName: addr["fullName"] as? String ?? "",
                    phone: addr["phone"] as? String ?? "",
                    city: addr["city"] as? String ?? "",
                    district: addr["district"] as? String ?? "",
                    districtId: addr["districtId"] as? Int ?? (addr["districtId"] as? NSNumber)?.intValue,
                    khoroo: addr["khoroo"] as? String ?? "",
                    horooId: addr["horooId"] as? Int ?? (addr["horooId"] as? NSNumber)?.intValue,
                    building: addr["building"] as? String ?? addr["addressLine"] as? String ?? "",
                    apartment: addr["apartment"] as? String ?? "",
                    addressLine: addr["addressLine"] as? String ?? "",
                    isDefault: addr["isDefault"] as? Bool ?? false
                )
            }

            await MainActor.run {
                self.profile = profile
                self.addresses = parsedAddresses
            }
        } catch {
            self.error = error
        }
    }

    // MARK: - Update Profile

    public func updateProfile(userId: String, fullName: String?, email: String?) async throws {
        guard FirebaseConfig.isConfigured else {
            throw ProfileError.notConfigured
        }

        isLoading = true
        defer { isLoading = false }

        var updateData: [String: Any] = [
            "updatedAt": FieldValue.serverTimestamp()
        ]

        if let fullName = fullName {
            updateData["fullName"] = fullName
        }
        if let email = email {
            updateData["email"] = email
        }

        do {
            try await FirebaseConfig.usersCollection.document(userId).updateData(updateData)
            await fetchProfile(userId: userId)
        } catch {
            self.error = error
            throw error
        }
    }

    // MARK: - Address Operations

    public func saveAddress(_ address: Address, userId: String) async throws {
        guard FirebaseConfig.isConfigured else {
            throw ProfileError.notConfigured
        }

        isLoading = true
        defer { isLoading = false }

        var currentAddresses = addresses

        // If this is the first address or marked as default, unset other defaults
        if address.isDefault {
            currentAddresses = currentAddresses.map { addr in
                Address(
                    id: addr.id,
                    userId: addr.userId,
                    fullName: addr.fullName,
                    phone: addr.phone,
                    city: addr.city,
                    district: addr.district,
                    districtId: addr.districtId,
                    khoroo: addr.khoroo,
                    horooId: addr.horooId,
                    building: addr.building,
                    apartment: addr.apartment,
                    addressLine: addr.addressLine,
                    isDefault: false
                )
            }
        }

        // Check if updating existing or adding new
        if let index = currentAddresses.firstIndex(where: { $0.id == address.id }) {
            currentAddresses[index] = address
        } else {
            // If first address, make it default
            var newAddress = address
            if currentAddresses.isEmpty {
                newAddress = Address(
                    id: address.id,
                    userId: address.userId,
                    fullName: address.fullName,
                    phone: address.phone,
                    city: address.city,
                    district: address.district,
                    districtId: address.districtId,
                    khoroo: address.khoroo,
                    horooId: address.horooId,
                    building: address.building,
                    apartment: address.apartment,
                    addressLine: address.addressLine,
                    isDefault: true
                )
            }
            currentAddresses.append(newAddress)
        }

        try await saveAddressesToFirestore(currentAddresses, userId: userId)
        let updatedAddresses = currentAddresses

        await MainActor.run {
            self.addresses = updatedAddresses
        }
    }

    public func deleteAddress(id: String, userId: String) async throws {
        guard FirebaseConfig.isConfigured else {
            throw ProfileError.notConfigured
        }

        isLoading = true
        defer { isLoading = false }

        var currentAddresses = addresses.filter { $0.id != id }

        // If we deleted the default address, set the first one as default
        if !currentAddresses.isEmpty && !currentAddresses.contains(where: { $0.isDefault }) {
            let first = currentAddresses[0]
            currentAddresses[0] = Address(
                id: first.id,
                userId: first.userId,
                fullName: first.fullName,
                phone: first.phone,
                city: first.city,
                district: first.district,
                districtId: first.districtId,
                khoroo: first.khoroo,
                horooId: first.horooId,
                building: first.building,
                apartment: first.apartment,
                addressLine: first.addressLine,
                isDefault: true
            )
        }

        try await saveAddressesToFirestore(currentAddresses, userId: userId)
        let updatedAddresses = currentAddresses

        await MainActor.run {
            self.addresses = updatedAddresses
        }
    }

    public func setDefaultAddress(id: String, userId: String) async throws {
        guard FirebaseConfig.isConfigured else {
            throw ProfileError.notConfigured
        }

        isLoading = true
        defer { isLoading = false }

        let updatedAddresses = addresses.map { address in
            Address(
                id: address.id,
                userId: address.userId,
                fullName: address.fullName,
                phone: address.phone,
                city: address.city,
                district: address.district,
                districtId: address.districtId,
                khoroo: address.khoroo,
                horooId: address.horooId,
                building: address.building,
                apartment: address.apartment,
                addressLine: address.addressLine,
                isDefault: address.id == id
            )
        }

        try await saveAddressesToFirestore(updatedAddresses, userId: userId)

        await MainActor.run {
            self.addresses = updatedAddresses
        }
    }

    // MARK: - Private Helpers

    private func saveAddressesToFirestore(_ addresses: [Address], userId: String) async throws {
        let addressesData = addresses.map { address -> [String: Any] in
            [
                "id": address.id,
                "fullName": address.fullName,
                "phone": address.phone,
                "city": address.city,
                "district": address.district,
                "districtId": address.districtId as Any,
                "khoroo": address.khoroo,
                "horooId": address.horooId as Any,
                "building": address.building,
                "apartment": address.apartment,
                "addressLine": address.addressLine,
                "isDefault": address.isDefault
            ]
        }

        try await FirebaseConfig.usersCollection.document(userId).updateData([
            "addresses": addressesData,
            "updatedAt": FieldValue.serverTimestamp()
        ])
    }
}

// MARK: - Firestore DTOs

public struct FirestoreProfile {
    public let id: String
    public let phone: String?
    public let fullName: String?
    public let email: String?
    public let favorites: [String]
    public let createdAt: Date?
    public let updatedAt: Date?
}

// MARK: - Errors

public enum ProfileError: LocalizedError {
    case notConfigured
    case notAuthenticated
    case updateFailed

    public var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Firebase тохируулаагүй байна"
        case .notAuthenticated:
            return "Нэвтрээгүй байна"
        case .updateFailed:
            return "Мэдээлэл шинэчлэхэд алдаа гарлаа"
        }
    }
}
