import SwiftUI
import REFLEXCore

struct EditAddressView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    let address: Address?

    @State private var fullName = ""
    @State private var phone = ""
    @State private var city = "Улаанбаатар"
    @State private var district = ""
    @State private var districtId: Int?
    @State private var khoroo = ""
    @State private var horooId: Int?
    @State private var building = ""
    @State private var entrance = ""
    @State private var floor = ""
    @State private var unit = ""
    @State private var geoMetadata = BoxfoxGeoMetadata()
    @State private var isLoadingGeo = false
    @State private var isDefault = false
    @State private var isLoading = false
    @State private var errorMessage: String?

    private var isValid: Bool {
        !fullName.trimmingCharacters(in: .whitespaces).isEmpty &&
        !phone.isEmpty &&
        phone.allSatisfy(\.isNumber) &&
        districtId != nil &&
        horooId != nil &&
        !building.trimmingCharacters(in: .whitespaces).isEmpty &&
        !entrance.trimmingCharacters(in: .whitespaces).isEmpty &&
        !floor.trimmingCharacters(in: .whitespaces).isEmpty &&
        !unit.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var isEditing: Bool {
        address != nil
    }

    private var availableHoroos: [BoxfoxHoroo] {
        geoMetadata.horoos(for: districtId)
    }

    private var apartmentDetails: String {
        [
            entrance.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : "\(entrance.trimmingCharacters(in: .whitespacesAndNewlines))-р орц",
            floor.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : "\(floor.trimmingCharacters(in: .whitespacesAndNewlines)) давхар",
            unit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : "\(unit.trimmingCharacters(in: .whitespacesAndNewlines)) тоот"
        ]
        .compactMap { $0 }
        .joined(separator: ", ")
    }

    private var addressLine: String {
        [building, apartmentDetails]
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: ", ")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Хүлээн авагч") {
                    TextField("Нэр", text: $fullName)
                    TextField("Утас", text: $phone)
                        .keyboardType(.phonePad)
                        .onChange(of: phone) { _, newValue in
                            phone = String(newValue.filter(\.isNumber).prefix(8))
                        }
                }

                Section("Хаяг") {
                    Picker("Хот", selection: $city) {
                        Text("Улаанбаатар").tag("Улаанбаатар")
                    }

                    if isLoadingGeo {
                        HStack {
                            ProgressView()
                                .tint(.accent)
                            Text("Байршлын мэдээлэл ачаалж байна")
                                .foregroundColor(.textSecondary)
                        }
                    }

                    Menu {
                        ForEach(geoMetadata.districts) { item in
                            Button(item.name) { selectDistrict(item) }
                        }
                    } label: {
                        rowLabel(title: "Дүүрэг", value: district, placeholder: "Дүүрэг сонгох")
                    }

                    Menu {
                        ForEach(availableHoroos) { item in
                            Button(item.name) { selectHoroo(item) }
                        }
                    } label: {
                        rowLabel(title: "Хороо", value: khoroo, placeholder: "Хороо сонгох")
                    }
                    .disabled(districtId == nil)

                    TextField("Байр, гудамж", text: $building)

                    HStack(spacing: 12) {
                        TextField("Орц", text: $entrance)
                            .keyboardType(.numberPad)
                        TextField("Давхар", text: $floor)
                            .keyboardType(.numberPad)
                        TextField("Тоот", text: $unit)
                            .keyboardType(.numberPad)
                    }
                }

                Section {
                    Toggle("Үндсэн хаяг болгох", isOn: $isDefault)
                }

                if let error = errorMessage {
                    Section {
                        Text(error)
                            .foregroundColor(.destructive)
                    }
                }
            }
            .navigationTitle(isEditing ? "Хаяг засах" : "Хаяг нэмэх")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Болих") { dismiss() }
                        .foregroundColor(.textSecondary)
                }

                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        saveAddress()
                    } label: {
                        if isLoading {
                            ProgressView().tint(.accent)
                        } else {
                            Text("Хадгалах")
                                .foregroundColor(isValid ? .accent : .textSecondary)
                        }
                    }
                    .disabled(!isValid || isLoading)
                }
            }
            .onAppear {
                loadAddress()
                loadGeoMetadata()
            }
            .tint(.accent)
        }
    }

    @ViewBuilder
    private func rowLabel(title: String, value: String, placeholder: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value.isEmpty ? placeholder : value)
                .foregroundColor(value.isEmpty ? .textSecondary : .textPrimary)
            Image(systemName: "chevron.down")
                .font(.system(size: 12))
                .foregroundColor(.textSecondary)
        }
    }

    private func loadAddress() {
        guard let address else { return }
        fullName = address.fullName
        phone = String(address.phone.filter(\.isNumber).suffix(8))
        city = address.city
        district = address.district
        districtId = address.districtId
        khoroo = address.khoroo
        horooId = address.horooId
        building = address.building.isEmpty ? address.addressLine : address.building
        applySavedApartment(address.apartment)
        isDefault = address.isDefault
    }

    private func applySavedApartment(_ value: String) {
        let parts = value
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

        entrance = ""
        floor = ""
        unit = ""

        for part in parts {
            if part.contains("орц") {
                entrance = part.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
            } else if part.contains("давхар") {
                floor = part.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
            } else if part.contains("тоот") {
                unit = part.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
            }
        }
    }

    private func loadGeoMetadata() {
        isLoadingGeo = true

        Task {
            do {
                let metadata = try await BoxfoxMetadataService.shared.fetchGeoMetadata()
                await MainActor.run {
                    geoMetadata = metadata
                    reconcileSelection()
                    isLoadingGeo = false
                }
            } catch {
                await MainActor.run {
                    errorMessage = "Байршлын мэдээлэл ачаалж чадсангүй."
                    isLoadingGeo = false
                }
            }
        }
    }

    private func reconcileSelection() {
        if let districtId,
           let matched = geoMetadata.districts.first(where: { $0.id == districtId }) {
            district = matched.name
        } else if let matched = geoMetadata.district(named: district) {
            district = matched.name
            districtId = matched.id
        } else {
            districtId = nil
        }

        if let matchedHoroo = geoMetadata.horoo(districtId: districtId, horooId: horooId, horooName: khoroo) {
            khoroo = matchedHoroo.name
            horooId = matchedHoroo.id
        } else {
            horooId = nil
        }
    }

    private func selectDistrict(_ selected: BoxfoxDistrict) {
        district = selected.name
        districtId = selected.id
        if let matchedHoroo = geoMetadata.horoo(districtId: selected.id, horooId: horooId, horooName: khoroo) {
            khoroo = matchedHoroo.name
            horooId = matchedHoroo.id
        } else {
            khoroo = ""
            horooId = nil
        }
    }

    private func selectHoroo(_ selected: BoxfoxHoroo) {
        khoroo = selected.name
        horooId = selected.id
    }

    private func saveAddress() {
        guard let userId = appState.currentUser?.id else {
            saveLocalAddress()
            return
        }

        isLoading = true
        errorMessage = nil

        let newAddress = Address(
            id: address?.id ?? UUID().uuidString,
            userId: userId,
            fullName: fullName,
            phone: phone,
            city: city,
            district: district,
            districtId: districtId,
            khoroo: khoroo,
            horooId: horooId,
            building: building,
            apartment: apartmentDetails,
            addressLine: addressLine,
            isDefault: isDefault
        )

        Task {
            do {
                try await ProfileService.shared.saveAddress(newAddress, userId: userId)

                await MainActor.run {
                    appState.addresses = ProfileService.shared.addresses
                    isLoading = false
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    errorMessage = "Алдаа гарлаа. Дахин оролдоно уу."
                    isLoading = false
                }
            }
        }
    }

    private func saveLocalAddress() {
        let newAddress = Address(
            id: address?.id ?? UUID().uuidString,
            userId: appState.currentUser?.id ?? UUID().uuidString,
            fullName: fullName,
            phone: phone,
            city: city,
            district: district,
            districtId: districtId,
            khoroo: khoroo,
            horooId: horooId,
            building: building,
            apartment: apartmentDetails,
            addressLine: addressLine,
            isDefault: isDefault || appState.addresses.isEmpty
        )

        if let existingAddress = address,
           let index = appState.addresses.firstIndex(where: { $0.id == existingAddress.id }) {
            appState.addresses[index] = newAddress
        } else {
            appState.addAddress(newAddress)
        }

        dismiss()
    }
}
