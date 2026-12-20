import SwiftUI
import REFLEXCore

struct AddressesView: View {
    @Environment(AppState.self) private var appState
    @State private var showAddSheet = false
    @State private var editingAddress: Address?
    @State private var isLoading = false

    var body: some View {
        ZStack {
            Color.backgroundPrimary
                .ignoresSafeArea()

            if appState.addresses.isEmpty {
                VStack(spacing: Spacing.md) {
                    Image(systemName: "mappin.circle")
                        .font(.system(size: 48, weight: .light))
                        .foregroundColor(.reflexGray)

                    Text("Хаяг байхгүй")
                        .font(.reflexBody(16, weight: .medium))
                        .foregroundColor(.textPrimary)

                    Text("Хүргэлтийн хаягаа нэмнэ үү")
                        .font(.reflexBody(14))
                        .foregroundColor(.textSecondary)

                    Button {
                        showAddSheet = true
                    } label: {
                        Text("ХАЯГ НЭМЭХ")
                            .font(.buttonText)
                            .tracking(1)
                            .foregroundColor(.onAccent)
                            .padding(.horizontal, Spacing.lg)
                            .padding(.vertical, Spacing.sm)
                            .background(Capsule().fill(Color.accent))
                    }
                    .padding(.top, Spacing.sm)
                }
            } else {
                List {
                    ForEach(appState.addresses) { address in
                        AddressRow(
                            address: address,
                            onEdit: { editingAddress = address },
                            onSetDefault: { setDefaultAddress(address) }
                        )
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                deleteAddress(address)
                            } label: {
                                Label("Устгах", systemImage: "trash")
                            }

                            Button {
                                editingAddress = address
                            } label: {
                                Label("Засах", systemImage: "pencil")
                            }
                            .tint(.blue)
                        }
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            if !address.isDefault {
                                Button {
                                    setDefaultAddress(address)
                                } label: {
                                    Label("Үндсэн", systemImage: "star.fill")
                                }
                                .tint(.gray)
                            }
                        }
                    }
                }
                .listStyle(.plain)
            }

            if isLoading {
                Color.black.opacity(0.2)
                    .ignoresSafeArea()
                ProgressView()
                    .tint(.accent)
            }
        }
        .navigationTitle("Хаягууд")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showAddSheet = true
                } label: {
                    Image(systemName: "plus")
                        .foregroundColor(.accent)
                }
            }
        }
        .sheet(isPresented: $showAddSheet) {
            EditAddressView(address: nil)
        }
        .sheet(item: $editingAddress) { address in
            EditAddressView(address: address)
        }
        .onAppear {
            loadAddresses()
        }
    }

    private func loadAddresses() {
        guard let userId = appState.currentUser?.id else { return }

        Task {
            await ProfileService.shared.fetchProfile(userId: userId)
            await MainActor.run {
                appState.addresses = ProfileService.shared.addresses
            }
        }
    }

    private func deleteAddress(_ address: Address) {
        guard let userId = appState.currentUser?.id else {
            appState.removeAddress(id: address.id)
            return
        }

        isLoading = true
        Task {
            do {
                try await ProfileService.shared.deleteAddress(id: address.id, userId: userId)
                await MainActor.run {
                    appState.addresses = ProfileService.shared.addresses
                    isLoading = false
                }
            } catch {
                await MainActor.run {
                    isLoading = false
                }
            }
        }
    }

    private func setDefaultAddress(_ address: Address) {
        guard let userId = appState.currentUser?.id else {
            appState.addresses = appState.addresses.map { addr in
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
                    isDefault: addr.id == address.id
                )
            }
            return
        }

        isLoading = true
        Task {
            do {
                try await ProfileService.shared.setDefaultAddress(id: address.id, userId: userId)
                await MainActor.run {
                    appState.addresses = ProfileService.shared.addresses
                    isLoading = false
                }
            } catch {
                await MainActor.run {
                    isLoading = false
                }
            }
        }
    }
}

struct AddressRow: View {
    let address: Address
    let onEdit: () -> Void
    let onSetDefault: () -> Void

    var body: some View {
        Button(action: onEdit) {
            HStack(alignment: .top, spacing: Spacing.md) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    HStack(spacing: Spacing.sm) {
                        Text(address.fullName)
                            .font(.reflexBody(15, weight: .medium))
                            .foregroundColor(.textPrimary)

                        if address.isDefault {
                            Text("Үндсэн")
                                .font(.reflexBody(10, weight: .semibold))
                                .foregroundColor(.onAccent)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.accent))
                        }
                    }

                    Text(address.formattedAddress)
                        .font(.reflexBody(14))
                        .foregroundColor(.textSecondary)
                        .multilineTextAlignment(.leading)

                    Text(address.phone)
                        .font(.reflexBody(14))
                        .foregroundColor(.textSecondary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.reflexGray)
            }
            .padding(.vertical, Spacing.xs)
        }
        .buttonStyle(.plain)
    }
}
