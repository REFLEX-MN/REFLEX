import SwiftUI
import REFLEXCore

struct AdminProductListView: View {
    @Environment(AdminAppState.self) private var appState
    @State private var store = ProductListStore()

    @State private var showAddProduct = false
    @State private var showDuplicateManager = false
    @State private var productToDelete: AdminProduct?

    var body: some View {
        @Bindable var store = store

        ZStack {
            Color.adminBackground
                .ignoresSafeArea()

            VStack(spacing: 0) {
                VStack(spacing: Spacing.sm) {
                    AdminMasthead()

                    HStack(alignment: .firstTextBaseline, spacing: Spacing.md) {
                        AdminScreenTitle(title: "Бараа")

                        if appState.currentUser?.role.hasFullAdminAccess == true {
                            Button("Давхардал") {
                                showDuplicateManager = true
                            }
                            .font(.reflexBody(15, weight: .semibold))
                            .foregroundColor(.adminTextSecondary)
                        }

                        Button("Нэмэх") {
                            showAddProduct = true
                        }
                        .font(.reflexBody(15, weight: .bold))
                        .foregroundColor(.adminTextPrimary)
                    }

                    AdminSearchField(title: "Бүтээгдэхүүн хайх", text: $store.searchText)
                }
                .padding(.horizontal, Spacing.screenPadding)
                .padding(.vertical, Spacing.sm)

                content
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showAddProduct) {
            NavigationStack {
                AdminProductFormView(product: nil) {
                    Task { await store.reload() }
                }
            }
        }
        .sheet(isPresented: $showDuplicateManager) {
            NavigationStack {
                DuplicateProductManagerView()
            }
        }
        .task {
            await store.loadIfNeeded()
        }
        .refreshable {
            await store.reload()
        }
        .alert("Устгах уу?", isPresented: deleteAlertIsPresented) {
            Button("Болих", role: .cancel) {
                productToDelete = nil
            }
            Button("Устгах", role: .destructive) {
                guard let product = productToDelete else { return }
                Task { await deleteProduct(product) }
                productToDelete = nil
            }
        } message: {
            Text(productToDelete.map { "\($0.name) бүтээгдэхүүнийг устгах уу?" } ?? "")
        }
        .onChange(of: store.state.errorMessage) { _, message in
            guard let message else { return }
            appState.showToast(message, type: .error)
        }
        .onChange(of: store.reloadErrorMessage) { _, message in
            guard let message else { return }
            appState.showToast(message, type: .error)
        }
    }

    @ViewBuilder
    private var content: some View {
        if store.state.isLoading {
            AdminCenteredLoadingView(title: "Бүтээгдэхүүн ачааллаж байна...")
        } else if let message = store.state.errorMessage {
            AdminErrorStateView(
                title: "Бүтээгдэхүүн ачаалагдсангүй",
                message: message
            ) {
                Task { await store.reload() }
            }
        } else if store.filteredProducts.isEmpty {
            AdminEmptyStateView(
                icon: "tshirt",
                title: "Бүтээгдэхүүн олдсонгүй",
                message: "Шүүлтүүрээ өөрчилж эсвэл шинэ бүтээгдэхүүн нэмнэ үү."
            )
        } else {
            List {
                ForEach(store.filteredProducts) { product in
                    AdminProductRow(product: product)
                        // Invisible link keeps row-tap navigation without a
                        // second, system chevron; the row draws its own.
                        .background(
                            NavigationLink {
                                AdminProductFormView(product: product) {
                                    Task { await store.reload() }
                                }
                            } label: {
                                EmptyView()
                            }
                            .opacity(0)
                        )
                    .listRowBackground(Color.adminBackground)
                    .listRowSeparatorTint(Color.adminHairline)
                    .listRowInsets(
                        EdgeInsets(
                            top: Spacing.xs,
                            leading: Spacing.screenPadding,
                            bottom: Spacing.xs,
                            trailing: Spacing.screenPadding
                        )
                    )
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        if appState.currentUser?.role.canManageCatalog == true {
                            Button(role: .destructive) {
                                productToDelete = product
                            } label: {
                                Label("Устгах", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    private var deleteAlertIsPresented: Binding<Bool> {
        Binding(
            get: { productToDelete != nil },
            set: { if !$0 { productToDelete = nil } }
        )
    }

    private func deleteProduct(_ product: AdminProduct) async {
        let didDelete = await store.deleteProduct(product)
        if didDelete {
            appState.showToast("Бүтээгдэхүүн устгагдлаа", type: .success)
        } else {
            appState.showToast("Устгахад алдаа гарлаа", type: .error)
        }
    }
}

struct AdminProductRow: View {
    let product: AdminProduct

    private var formattedPrice: String {
        Decimal(product.salePrice ?? product.price).formattedAsMoney
    }

    var body: some View {
        HStack(spacing: Spacing.md) {
            if let imageURL = product.images.first {
                CachedImage(urlString: imageURL)
                .frame(width: 60, height: 75)
                .clipShape(RoundedRectangle(cornerRadius: CornerRadius.small))
            } else {
                RoundedRectangle(cornerRadius: CornerRadius.small)
                    .fill(Color.adminSurface)
                    .frame(width: 60, height: 75)
                    .overlay {
                        Image(systemName: "photo")
                            .foregroundColor(.adminTextSecondary)
                    }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(product.name)
                        .font(.reflexBody(16, weight: .medium))
                        .foregroundColor(.adminTextPrimary)
                        .lineLimit(2)

                    if !product.isActive {
                        AdminTagBadge(text: "Идэвхгүй", color: .adminTextSecondary)
                    }
                }

                Text(formattedPrice)
                    .font(.reflexBody(16, weight: .bold))
                    .monospacedDigit()
                    .foregroundColor(product.salePrice != nil ? .adminRed : .adminTextPrimary)

                FlowLayout(spacing: Spacing.xs) {
                    if product.isFeatured {
                        AdminTagBadge(text: "Онцлох", color: .adminTextSecondary)
                    }
                    if product.isNewArrival {
                        AdminTagBadge(text: "Шинэ", color: .adminTextSecondary)
                    }
                    if product.salePrice != nil {
                        AdminTagBadge(text: "Хямдрал", color: .adminRed)
                    }

                    if product.isOutOfStock {
                        AdminTagBadge(text: "Нөөц дууссан", color: .adminRed)
                    } else if product.isLowStock {
                        AdminTagBadge(text: "Нөөц бага", color: .adminAmber)
                    } else {
                        AdminTagBadge(text: "Нөөц \(product.totalStock) ш", color: .adminSuccess)
                    }
                }
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.reflexBody(14, weight: .medium))
                .foregroundColor(.adminTextSecondary)
        }
        .padding(.vertical, Spacing.xs)
        .opacity(product.isActive ? 1 : 0.6)
    }
}

#Preview {
    NavigationStack {
        AdminProductListView()
            .environment(AdminAppState())
    }
}
