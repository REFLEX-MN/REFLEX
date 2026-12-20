import SwiftUI
import REFLEXCore

/// New manual sale, like a small cash register: add products (size, color,
/// count, price), pick where it sold and how it was paid, then save. Saving
/// takes the items out of stock.
struct AdminNewSaleView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var store = NewSaleStore()
    @State private var showProductPicker = false

    let onSaved: (ManualSale) -> Void

    var body: some View {
        @Bindable var store = store

        ZStack {
            Color.adminBackground
                .ignoresSafeArea()

            List {
                Section {
                    ForEach(store.lines) { line in
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(line.productName)
                                    .font(.reflexBody(15, weight: .semibold))
                                    .foregroundColor(.adminTextPrimary)
                                Text(AdminSaleFormat.lineDetail(size: line.size, color: line.color, quantity: line.quantity, unitPrice: line.unitPrice))
                                    .font(.reflexBody(12))
                                    .foregroundColor(.adminTextSecondary)
                            }
                            Spacer()
                            Text(Decimal(line.lineTotal).formattedAsMoney)
                                .font(.reflexBody(15, weight: .bold))
                                .monospacedDigit()
                                .foregroundColor(.adminTextPrimary)
                        }
                    }
                    .onDelete { store.removeLines(at: $0) }

                    Button {
                        showProductPicker = true
                    } label: {
                        Label("Бараа нэмэх", systemImage: "plus")
                            .font(.reflexBody(15, weight: .semibold))
                            .foregroundColor(.adminTextPrimary)
                    }
                }
                .listRowBackground(Color.adminBackground)

                Section {
                    AdminSaleOptionRow(
                        title: "Хаана",
                        options: ManualSaleChannel.allCases,
                        selection: $store.channel,
                        label: \.label
                    )
                    if store.channel == .other {
                        TextField("Сайтын нэр", text: $store.channelName)
                            .font(.reflexBody(15))
                            .foregroundColor(.adminTextPrimary)
                    }
                    AdminSaleOptionRow(
                        title: "Төлбөр",
                        options: ManualSalePayment.allCases,
                        selection: $store.paymentMethod,
                        label: \.label
                    )
                    TextField("Тэмдэглэл (заавал биш)", text: $store.note)
                        .font(.reflexBody(15))
                        .foregroundColor(.adminTextPrimary)
                }
                .listRowBackground(Color.adminBackground)

                Section {
                    if let errorMessage = store.errorMessage {
                        Text(errorMessage)
                            .font(.reflexBody(13))
                            .foregroundColor(.adminRed)
                    }
                    AdminPrimaryButton(
                        title: "Хадгалах · \(Decimal(store.total).formattedAsMoney)",
                        action: save,
                        isLoading: store.isSaving,
                        isDisabled: !store.canSave
                    )
                }
                .listRowBackground(Color.adminBackground)
                .listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
        .navigationTitle("Шинэ борлуулалт")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Болих") { dismiss() }
                    .disabled(store.isSaving)
            }
        }
        // Closing mid-save would drop the retry key while the sale may
        // still be saved; keep the form until the request ends.
        .interactiveDismissDisabled(store.isSaving)
        .sheet(isPresented: $showProductPicker) {
            NavigationStack {
                AdminSaleProductPicker(store: store)
            }
        }
        .task {
            await store.loadProducts()
        }
    }

    private func save() {
        Task {
            if let sale = await store.save() {
                onSaved(sale)
                dismiss()
            }
        }
    }
}

/// One row of square, outlined choices (selected = white outline), the
/// same chip language as the order filters.
struct AdminSaleOptionRow<Option: Hashable>: View {
    let title: String
    let options: [Option]
    @Binding var selection: Option
    let label: KeyPath<Option, String>

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(title)
                .font(.reflexBody(12))
                .foregroundColor(.adminTextSecondary)
            FlowLayout(spacing: Spacing.xs) {
                ForEach(options, id: \.self) { option in
                    AdminSaleChoice(title: option[keyPath: label], isSelected: option == selection) {
                        selection = option
                    }
                }
            }
        }
        .padding(.vertical, Spacing.xxs)
    }
}

struct AdminSaleChoice: View {
    let title: String
    let isSelected: Bool
    var isEnabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.reflexBody(14, weight: isSelected ? .bold : .medium))
                .foregroundColor(isEnabled ? (isSelected ? .adminTextPrimary : .adminTextSecondary) : .adminHairline)
                .strikethrough(!isEnabled)
                .padding(.horizontal, Spacing.sm)
                .frame(minHeight: 38)
                .overlay(
                    Rectangle()
                        .stroke(isSelected ? Color.adminTextPrimary : Color.adminHairline, lineWidth: 1)
                )
        }
        .buttonStyle(.borderless)
        .disabled(!isEnabled)
    }
}

/// Search the catalog, then pick size, color, count and price for one line.
struct AdminSaleProductPicker: View {
    @Environment(\.dismiss) private var dismiss
    let store: NewSaleStore
    @State private var searchText = ""

    private var products: [AdminProduct] {
        let all = store.productsState.value ?? []
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return all }
        return all.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        ZStack {
            Color.adminBackground
                .ignoresSafeArea()

            VStack(spacing: Spacing.sm) {
                AdminSearchField(title: "Бараа хайх", text: $searchText)
                    .padding(.horizontal, Spacing.screenPadding)

                switch store.productsState {
                case .idle, .loading:
                    AdminCenteredLoadingView(title: "Ачааллаж байна...")
                case let .failed(message):
                    AdminErrorStateView(title: "Бараа ачаалагдсангүй", message: message) {
                        Task { await store.loadProducts() }
                    }
                case .loaded:
                    List(products) { product in
                        NavigationLink {
                            AdminSaleLineEditor(store: store, product: product) {
                                dismiss()
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(product.name)
                                        .font(.reflexBody(15, weight: .semibold))
                                        .foregroundColor(.adminTextPrimary)
                                    Text("Үлдэгдэл \(product.stock.values.reduce(0, +))")
                                        .font(.reflexBody(12))
                                        .foregroundColor(.adminTextSecondary)
                                }
                                Spacer()
                                Text(Decimal(product.salePrice ?? product.price).formattedAsMoney)
                                    .font(.reflexBody(14, weight: .bold))
                                    .monospacedDigit()
                                    .foregroundColor(.adminTextPrimary)
                            }
                        }
                        .listRowBackground(Color.adminBackground)
                        .listRowSeparatorTint(Color.adminHairline)
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .padding(.top, Spacing.sm)
        }
        .navigationTitle("Бараа сонгох")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Болих") { dismiss() }
            }
        }
    }
}

struct AdminSaleLineEditor: View {
    let store: NewSaleStore
    let product: AdminProduct
    let onAdded: () -> Void

    @State private var size: String?
    @State private var color: String?
    @State private var quantity = 1
    @State private var unitPrice: Int

    init(store: NewSaleStore, product: AdminProduct, onAdded: @escaping () -> Void) {
        self.store = store
        self.product = product
        self.onAdded = onAdded
        _unitPrice = State(initialValue: Int(product.salePrice ?? product.price))
        _color = State(initialValue: product.colors.count == 1 ? product.colors.first : nil)
    }

    private var available: Int {
        size.map { store.available(product, size: $0) } ?? 0
    }

    private var canAdd: Bool {
        size != nil && quantity >= 1 && quantity <= available
            && (product.colors.isEmpty || color != nil)
    }

    var body: some View {
        ZStack {
            Color.adminBackground
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.md) {
                    Text(product.name)
                        .font(.reflexBody(20, weight: .heavy))
                        .foregroundColor(.adminTextPrimary)

                    section("Хэмжээ (үлдэгдэл)") {
                        FlowLayout(spacing: Spacing.xs) {
                            ForEach(store.sizes(of: product), id: \.self) { option in
                                let left = store.available(product, size: option)
                                AdminSaleChoice(title: "\(option) \(left)", isSelected: size == option, isEnabled: left > 0) {
                                    size = option
                                    quantity = min(max(quantity, 1), left)
                                }
                            }
                        }
                    }

                    if !product.colors.isEmpty {
                        section("Өнгө") {
                            FlowLayout(spacing: Spacing.xs) {
                                ForEach(product.colors, id: \.self) { option in
                                    AdminSaleChoice(title: option, isSelected: color == option) {
                                        color = option
                                    }
                                }
                            }
                        }
                    }

                    section("Тоо") {
                        Stepper(value: $quantity, in: 1...max(1, available)) {
                            Text("\(quantity) ш")
                                .font(.reflexBody(17, weight: .bold))
                                .monospacedDigit()
                                .foregroundColor(.adminTextPrimary)
                        }
                        .disabled(size == nil)
                    }

                    section("Нэгж үнэ (хямдруулбал засна)") {
                        TextField("Үнэ", value: $unitPrice, format: .number)
                            .keyboardType(.numberPad)
                            .font(.reflexBody(17, weight: .bold))
                            .foregroundColor(.adminTextPrimary)
                            .padding(.vertical, Spacing.xs)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(Color.adminHairline).frame(height: 1)
                            }
                    }

                    AdminPrimaryButton(
                        title: "Нэмэх · \(Decimal(max(0, unitPrice) * quantity).formattedAsMoney)",
                        action: add,
                        isDisabled: !canAdd || unitPrice < 0
                    )
                }
                .padding(Spacing.screenPadding)
            }
        }
        .navigationTitle("Бараа нэмэх")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(title)
                .font(.reflexBody(12))
                .foregroundColor(.adminTextSecondary)
            content()
        }
    }

    private func add() {
        guard let size, canAdd else { return }
        store.addLine(product: product, size: size, color: color, quantity: quantity, unitPrice: max(0, unitPrice))
        onAdded()
    }
}
