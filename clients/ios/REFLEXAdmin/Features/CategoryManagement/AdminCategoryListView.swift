import SwiftUI
import REFLEXCore

struct AdminCategoryListView: View {
    @Environment(AdminAppState.self) private var appState
    @State private var store = CategoryListStore()

    @State private var showAddCategory = false
    @State private var categoryToDelete: REFLEXCore.Category?

    var body: some View {
        ZStack {
            Color.adminBackground
                .ignoresSafeArea()

            content
        }
        .navigationTitle("Ангилал")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                HStack(spacing: Spacing.sm) {
                    AdminEditButton()
                        .foregroundColor(.adminRed)

                    Button {
                        showAddCategory = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.reflexBody(16, weight: .semibold))
                            .foregroundColor(.adminRed)
                    }
                }
            }
        }
        .sheet(isPresented: $showAddCategory) {
            NavigationStack {
                AdminCategoryFormView(category: nil) {
                    Task { await store.reload() }
                }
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
                categoryToDelete = nil
            }
            Button("Устгах", role: .destructive) {
                guard let category = categoryToDelete else { return }
                Task { await deleteCategory(category) }
                categoryToDelete = nil
            }
        } message: {
            Text(categoryToDelete.map { "\($0.name) ангилалыг устгах уу?" } ?? "")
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
            AdminCenteredLoadingView(title: "Ангилал ачааллаж байна...")
        } else if let message = store.state.errorMessage {
            AdminErrorStateView(
                title: "Ангилал ачаалагдсангүй",
                message: message
            ) {
                Task { await store.reload() }
            }
        } else if store.categories.isEmpty {
            AdminEmptyStateView(
                icon: "square.grid.2x2",
                title: "Ангилал олдсонгүй",
                message: "Шинэ ангилал нэмснээр цэсийг удирдаж эхэлнэ."
            )
        } else {
            List {
                ForEach(store.categories) { category in
                    NavigationLink {
                        AdminCategoryFormView(category: category) {
                            Task { await store.reload() }
                        }
                    } label: {
                        AdminCategoryRow(category: category)
                    }
                    .listRowBackground(Color.adminBackground)
                    .listRowSeparator(.hidden)
                    .listRowInsets(
                        EdgeInsets(
                            top: Spacing.xs,
                            leading: Spacing.screenPadding,
                            bottom: Spacing.xs,
                            trailing: Spacing.screenPadding
                        )
                    )
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            categoryToDelete = category
                        } label: {
                            Label("Устгах", systemImage: "trash")
                        }
                    }
                }
                .onMove(perform: moveCategories)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    private var deleteAlertIsPresented: Binding<Bool> {
        Binding(
            get: { categoryToDelete != nil },
            set: { if !$0 { categoryToDelete = nil } }
        )
    }

    private func moveCategories(from source: IndexSet, to destination: Int) {
        Task {
            let didMove = await store.moveCategories(from: source, to: destination)
            if !didMove {
                appState.showToast("Дараалал хадгалахад алдаа гарлаа", type: .error)
            }
        }
    }

    private func deleteCategory(_ category: REFLEXCore.Category) async {
        let didDelete = await store.deleteCategory(category)
        if didDelete {
            appState.showToast("Ангилал устгагдлаа", type: .success)
        } else {
            appState.showToast("Устгахад алдаа гарлаа", type: .error)
        }
    }
}

struct AdminCategoryRow: View {
    let category: REFLEXCore.Category

    var body: some View {
        HStack(spacing: Spacing.md) {
            ZStack {
                RoundedRectangle(cornerRadius: CornerRadius.small)
                    .fill(Color.adminRed.opacity(0.1))
                    .frame(width: 44, height: 44)

                if let icon = category.icon {
                    Image(systemName: icon)
                        .font(.reflexBody(18, weight: .medium))
                        .foregroundColor(.adminRed)
                } else {
                    Text(String(category.name.prefix(1)))
                        .font(.reflexBody(18, weight: .semibold))
                        .foregroundColor(.adminRed)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(category.name)
                    .font(.reflexBody(15, weight: .medium))
                    .foregroundColor(.adminTextPrimary)

                Text("ID: \(category.id)")
                    .font(.reflexBody(11))
                    .foregroundColor(.adminTextSecondary)
            }

            Spacer()

            Image(systemName: "line.3.horizontal")
                .font(.reflexBody(14, weight: .medium))
                .foregroundColor(.adminTextSecondary)
        }
        .padding(Spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.adminSurface)
        )
    }
}

struct AdminCategoryFormView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AdminAppState.self) private var appState

    let category: REFLEXCore.Category?
    let onSave: (() -> Void)?

    @State private var store: CategoryFormStore

    init(category: REFLEXCore.Category?, onSave: (() -> Void)? = nil) {
        self.category = category
        self.onSave = onSave
        _store = State(initialValue: CategoryFormStore(category: category))
    }

    private var isEditing: Bool {
        category != nil
    }

    var body: some View {
        ZStack {
            Color.adminBackground
                .ignoresSafeArea()

            VStack(spacing: Spacing.lg) {
                VStack(alignment: .leading, spacing: Spacing.sm) {
                    AdminSectionLabel(title: "АНГИЛАЛЫН МЭДЭЭЛЭЛ")

                    if !isEditing {
                        AdminFormTextField(
                            placeholder: "ID (жишээ: dresses)",
                            text: binding(\.categoryId),
                            icon: "number"
                        )
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    }

                    AdminFormTextField(
                        placeholder: "Ангилалын нэр",
                        text: binding(\.name),
                        icon: "folder"
                    )

                    AdminFormTextField(
                        placeholder: "Дүрсний нэр (жишээ: tshirt)",
                        text: binding(\.icon),
                        icon: "sparkles"
                    )

                    if !store.draft.icon.isEmpty {
                        HStack(spacing: Spacing.sm) {
                            Text("Урьдчилан харах:")
                                .font(.reflexBody(12))
                                .foregroundColor(.adminTextSecondary)

                            Image(systemName: store.draft.icon)
                                .font(.reflexDisplay(24, weight: .light))
                                .foregroundColor(.adminRed)
                        }
                        .padding(.top, Spacing.xs)
                    }

                    if let errorMessage = store.errorMessage {
                        Text(errorMessage)
                            .font(.reflexBody(12))
                            .foregroundColor(.adminRed)
                    }
                }

                Spacer()

                Button {
                    Task { await saveCategory() }
                } label: {
                    HStack {
                        if store.isSaving {
                            ProgressView()
                                .tint(.white)
                        }

                        Text(isEditing ? "ХАДГАЛАХ" : "НЭМЭХ")
                            .font(.buttonText)
                            .tracking(2)
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Spacing.md)
                    .background(
                        RoundedRectangle(cornerRadius: CornerRadius.medium)
                            .fill(store.draft.isValid ? Color.adminRed : Color.adminTextSecondary)
                    )
                }
                .disabled(store.isSaving)
            }
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.vertical, Spacing.md)
        }
        .navigationTitle(isEditing ? "Засах" : "Шинэ ангилал")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button("Болих") {
                    dismiss()
                }
                .foregroundColor(.adminTextPrimary)
            }
        }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<CategoryDraft, Value>) -> Binding<Value> {
        Binding(
            get: {
                MainActor.assumeIsolated {
                    store.draft[keyPath: keyPath]
                }
            },
            set: { newValue in
                MainActor.assumeIsolated {
                    store.draft[keyPath: keyPath] = newValue
                }
            }
        )
    }

    private func saveCategory() async {
        let didSave = await store.save(existingCategory: category)
        if didSave {
            appState.showToast(isEditing ? "Ангилал шинэчлэгдлээ" : "Ангилал нэмэгдлээ", type: .success)
            onSave?()
            dismiss()
        } else if let errorMessage = store.errorMessage {
            appState.showToast(errorMessage, type: .error)
        }
    }
}

#Preview {
    NavigationStack {
        AdminCategoryListView()
            .environment(AdminAppState())
    }
}
