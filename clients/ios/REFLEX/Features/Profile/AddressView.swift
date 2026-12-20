import SwiftUI
import REFLEXCore

// MARK: - Хаяг
/// The mock's Хаяг row: shows the saved delivery address (last checkout)
/// and lets the user edit it. Checkout keeps auto-filling from here.
struct AddressView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var district = ""
    @State private var districtId: Int?
    @State private var khoroo = ""
    @State private var horooId: Int?
    @State private var building = ""
    @State private var apartment = ""
    @State private var geoMetadata = BoxfoxGeoMetadata()
    @State private var showsDistrictPicker = false
    @State private var showsHorooPicker = false
    @State private var saved = false

    private var availableHoroos: [BoxfoxHoroo] {
        geoMetadata.horoos(for: districtId)
    }

    private var canSave: Bool {
        districtId != nil && horooId != nil
            && !building.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Хаяг")
                    .font(.reflexHeavy(20))
                    .foregroundColor(.textPrimary)
                    .padding(.top, 8)
                    .padding(.bottom, 4)
                    .accessibilityAddTraits(.isHeader)

                Text("Захиалга бүрд энэ хаяг автоматаар бөглөгдөнө.")
                    .font(.reflexBody(13))
                    .foregroundColor(.textSecondary)
                    .padding(.bottom, Spacing.md)

                CheckoutFieldCard(title: "Дүүрэг") {
                    Button {
                        showsDistrictPicker = true
                    } label: {
                        addressSelector(value: district, placeholder: "Дүүрэг сонгох")
                    }
                    .buttonStyle(.plain)
                }

                CheckoutFieldCard(title: "Хороо") {
                    Button {
                        guard districtId != nil else { return }
                        showsHorooPicker = true
                    } label: {
                        addressSelector(
                            value: khoroo,
                            placeholder: districtId == nil ? "Эхлээд дүүрэг сонгоно уу" : "Хороо сонгох"
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(districtId == nil)
                }

                CheckoutFieldCard(title: "Байр, гудамж") {
                    TextField("Жишээ: 3-р хороолол, 24-р байр", text: $building)
                        .textFieldStyle(.plain)
                        .font(.reflexBody(16))
                }

                CheckoutFieldCard(title: "Орц, давхар, тоот") {
                    TextField("Жишээ: 2-р орц, 5 давхар, 18 тоот", text: $apartment)
                        .textFieldStyle(.plain)
                        .font(.reflexBody(16))
                }

                Button {
                    appState.saveLastCheckoutInfo(
                        district: district,
                        districtId: districtId,
                        khoroo: khoroo,
                        horooId: horooId,
                        building: building.trimmingCharacters(in: .whitespacesAndNewlines),
                        apartment: apartment.trimmingCharacters(in: .whitespacesAndNewlines)
                    )
                    saved = true
                    Haptics.light()
                } label: {
                    Text(saved ? "Хадгалагдлаа" : "Хадгалах")
                        .font(.reflexBody(16, weight: .semibold))
                        .foregroundColor(canSave ? .onAccent : .textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, Spacing.md)
                        .background(Rectangle().fill(canSave ? Color.accent : Color.surface))
                }
                .disabled(!canSave)
                .padding(.top, Spacing.lg)
            }
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.bottom, 85)
        }
        .background(Color.backgroundPrimary.ignoresSafeArea())
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            PlainNavButton {
                dismiss()
            }
        }
        .sheet(isPresented: $showsDistrictPicker) {
            AddressSelectionSheet(
                title: "Дүүрэг сонгох",
                options: geoMetadata.districts,
                selectedName: district,
                optionName: \.name
            ) { item in
                district = item.name
                districtId = item.id
                if geoMetadata.horoo(districtId: item.id, horooId: horooId, horooName: khoroo) == nil {
                    khoroo = ""
                    horooId = nil
                }
                saved = false
                showsDistrictPicker = false
            }
        }
        .sheet(isPresented: $showsHorooPicker) {
            AddressSelectionSheet(
                title: "Хороо сонгох",
                options: availableHoroos,
                selectedName: khoroo,
                optionName: \.name
            ) { item in
                khoroo = item.name
                horooId = item.id
                saved = false
                showsHorooPicker = false
            }
        }
        .onChange(of: building) { _, _ in saved = false }
        .onChange(of: apartment) { _, _ in saved = false }
        .task {
            district = appState.lastCheckoutDistrict ?? ""
            districtId = appState.lastCheckoutDistrictId
            khoroo = appState.lastCheckoutKhoroo ?? ""
            horooId = appState.lastCheckoutHorooId
            building = appState.lastCheckoutBuilding ?? ""
            apartment = appState.lastCheckoutApartment ?? ""
            geoMetadata = (try? await BoxfoxMetadataService.shared.fetchGeoMetadata()) ?? BoxfoxGeoMetadata()
        }
    }

    private func addressSelector(value: String, placeholder: String) -> some View {
        HStack {
            Text(value.isEmpty ? placeholder : value)
                .font(.reflexBody(16))
                .foregroundColor(value.isEmpty ? .textSecondary : .textPrimary)
            Spacer()
            Image(systemName: "chevron.down")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.textSecondary)
        }
        .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// Plain selection list used by the address pickers.
private struct AddressSelectionSheet<Option: Identifiable>: View {
    let title: String
    let options: [Option]
    let selectedName: String
    let optionName: KeyPath<Option, String>
    let onSelect: (Option) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(options) { option in
                let name = option[keyPath: optionName]

                Button {
                    onSelect(option)
                } label: {
                    HStack {
                        Text(name)
                            .font(.reflexBody(15))
                            .foregroundColor(.textPrimary)

                        Spacer()

                        if name == selectedName {
                            Image(systemName: "checkmark")
                                .foregroundColor(.accent)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Хаах") {
                        dismiss()
                    }
                    .foregroundColor(.textPrimary)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

#Preview {
    NavigationStack {
        AddressView()
    }
    .environment(AppState())
}
