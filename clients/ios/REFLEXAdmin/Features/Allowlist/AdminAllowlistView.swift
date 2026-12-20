import SwiftUI
import REFLEXCore

struct AdminAllowlistView: View {
    @Environment(AdminAppState.self) private var appState
    @State private var store = AdminAllowlistStore()
    @State private var showAddSheet = false
    @State private var pendingRevoke: AdminAllowlistEntry?

    var body: some View {
        ZStack {
            Color.adminBackground
                .ignoresSafeArea()

            content
        }
        .navigationTitle("Хандалтын жагсаалт")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showAddSheet = true
                } label: {
                    Image(systemName: "plus")
                }
                .disabled(store.isMutating)
            }
        }
        .task {
            await store.loadIfNeeded()
        }
        .refreshable {
            await store.reload()
        }
        .sheet(isPresented: $showAddSheet) {
            AdminAllowlistAddSheet(store: store)
                .environment(appState)
        }
        .alert(
            "Хандалт цуцлах уу?",
            isPresented: Binding(
                get: { pendingRevoke != nil },
                set: { if !$0 { pendingRevoke = nil } }
            ),
            presenting: pendingRevoke
        ) { entry in
            Button("Цуцлах", role: .destructive) {
                Task {
                    let ok = await store.revoke(phone: entry.phone)
                    if ok {
                        appState.showToast("Хандалт цуцлагдсан", type: .success)
                    } else if let message = store.mutationErrorMessage {
                        appState.showToast(message, type: .error)
                    }
                    pendingRevoke = nil
                }
            }
            Button("Болих", role: .cancel) {
                pendingRevoke = nil
            }
        } message: { entry in
            Text("\(entry.phone) дугаарын \(entry.role.displayName) эрхийг цуцлахдаа итгэлтэй байна уу?")
        }
        .onChange(of: store.reloadErrorMessage) { _, message in
            guard let message else { return }
            appState.showToast(message, type: .error)
        }
    }

    @ViewBuilder
    private var content: some View {
        if store.state.isLoading {
            AdminCenteredLoadingView(title: "Жагсаалт ачааллаж байна...")
        } else if let message = store.state.errorMessage {
            AdminErrorStateView(
                title: "Жагсаалт ачаалагдсангүй",
                message: message
            ) {
                Task { await store.reload() }
            }
        } else if store.entries.isEmpty {
            AdminEmptyStateView(
                icon: "person.crop.circle.badge.checkmark",
                title: "Хандалт бүртгэгдээгүй",
                message: "Шинээр админ эсвэл ажилтан нэмэхийн тулд + товчийг дарна уу."
            )
        } else {
            List {
                ForEach(store.entries) { entry in
                    AdminAllowlistRow(entry: entry)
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
                                pendingRevoke = entry
                            } label: {
                                Label("Цуцлах", systemImage: "trash")
                            }
                        }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }
}

private struct AdminAllowlistRow: View {
    let entry: AdminAllowlistEntry

    private var roleColor: Color {
        switch entry.role {
        case .admin: return .purple
        case .staff: return .blue
        }
    }

    var body: some View {
        HStack(spacing: Spacing.md) {
            ZStack {
                Circle()
                    .fill(roleColor.opacity(0.15))
                    .frame(width: 44, height: 44)
                Image(systemName: entry.role == .admin ? "person.badge.shield.checkmark" : "person.fill")
                    .foregroundColor(roleColor)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.phone)
                    .font(.reflexBody(15, weight: .semibold))
                    .foregroundColor(.adminTextPrimary)

                Text(entry.role.displayName)
                    .font(.reflexBody(12, weight: .medium))
                    .foregroundColor(roleColor)
            }

            Spacer()
        }
        .padding(Spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.adminSurface)
        )
    }
}

private struct AdminAllowlistAddSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AdminAppState.self) private var appState

    let store: AdminAllowlistStore

    @State private var phoneDigits = ""
    @State private var role: AllowlistRole = .staff

    private var normalizedPhone: String? {
        let digits = phoneDigits.filter { $0.isNumber }
        guard digits.count == 8 else { return nil }
        return "+976\(digits)"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Утасны дугаар") {
                    TextField("8 оронтой дугаар", text: $phoneDigits)
                        .keyboardType(.numberPad)
                        .textContentType(.telephoneNumber)
                }

                Section("Эрх") {
                    Picker("Эрх", selection: $role) {
                        ForEach(AllowlistRole.allCases, id: \.self) { value in
                            Text(value.displayName).tag(value)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if let normalizedPhone {
                    Section {
                        Text("Хадгалах: \(normalizedPhone) — \(role.displayName)")
                            .font(.reflexBody(12))
                            .foregroundColor(.adminTextSecondary)
                    }
                }
            }
            .navigationTitle("Шинэ хандалт")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Болих") { dismiss() }
                        .disabled(store.isMutating)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        guard let normalizedPhone else { return }
                        Task {
                            let ok = await store.add(phone: normalizedPhone, role: role)
                            if ok {
                                appState.showToast("Хандалт нэмэгдлээ", type: .success)
                                dismiss()
                            } else if let message = store.mutationErrorMessage {
                                appState.showToast(message, type: .error)
                            }
                        }
                    } label: {
                        if store.isMutating {
                            ProgressView()
                        } else {
                            Text("Хадгалах").bold()
                        }
                    }
                    .disabled(normalizedPhone == nil || store.isMutating)
                }
            }
        }
    }
}

#Preview {
    NavigationStack {
        AdminAllowlistView()
            .environment(AdminAppState())
    }
}
