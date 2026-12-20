import SwiftUI
import REFLEXCore

/// Борлуулалт tab: sales made outside the app (shop, Instagram, other
/// sites). "Шинэ" opens the new-sale form; a row opens its detail, where an
/// admin can undo a wrong entry.
struct AdminSalesView: View {
    @Environment(AdminAppState.self) private var appState
    @State private var store = SalesListStore()
    @State private var showNewSale = false

    var body: some View {
        ZStack {
            Color.adminBackground
                .ignoresSafeArea()

            VStack(spacing: 0) {
                VStack(spacing: Spacing.sm) {
                    AdminMasthead()

                    HStack(alignment: .firstTextBaseline, spacing: Spacing.md) {
                        AdminScreenTitle(title: "Борлуулалт")

                        Button("Шинэ") {
                            showNewSale = true
                        }
                        .font(.reflexBody(15, weight: .bold))
                        .foregroundColor(.adminTextPrimary)
                    }

                    todayRow
                }
                .padding(.horizontal, Spacing.screenPadding)
                .padding(.vertical, Spacing.sm)

                content
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        // Reload on close too: a save whose reply was lost may still have
        // gone through, and the list should show it.
        .sheet(isPresented: $showNewSale, onDismiss: { Task { await store.reload() } }) {
            NavigationStack {
                AdminNewSaleView { sale in
                    store.insert(sale)
                    appState.showToast("Борлуулалт хадгалагдлаа", type: .success)
                }
            }
        }
        .task {
            await store.loadIfNeeded()
        }
    }

    private var todayRow: some View {
        let summary = store.todaySummary
        return HStack {
            Text("Өнөөдөр")
                .font(.reflexBody(14))
                .foregroundColor(.adminTextSecondary)
            Spacer()
            Text("\(Decimal(summary.total).formattedAsMoney) · \(summary.units) ш")
                .font(.reflexBody(15, weight: .bold))
                .monospacedDigit()
                .foregroundColor(.adminTextPrimary)
        }
        .padding(.vertical, Spacing.xs)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.adminHairline).frame(height: 1)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch store.state {
        case .idle, .loading:
            AdminCenteredLoadingView(title: "Ачааллаж байна...")
        case let .failed(message):
            AdminErrorStateView(title: "Борлуулалт ачаалагдсангүй", message: message) {
                Task { await store.reload() }
            }
        case .loaded where store.sales.isEmpty:
            AdminEmptyStateView(
                icon: "banknote",
                title: "Борлуулалт алга",
                message: "Дэлгүүр, Instagram эсвэл өөр сайтад зарсан барааг \"Шинэ\" дээр дарж бүртгэнэ."
            )
        case .loaded:
            List {
                if let reloadError = store.reloadErrorMessage {
                    Text(reloadError)
                        .font(.reflexBody(12))
                        .foregroundColor(.adminRed)
                        .listRowBackground(Color.adminBackground)
                }
                ForEach(store.sales) { sale in
                    AdminSaleRow(sale: sale)
                        .background(
                            NavigationLink {
                                AdminSaleDetailView(sale: sale, store: store)
                            } label: {
                                EmptyView()
                            }
                            .opacity(0)
                        )
                        .listRowBackground(Color.adminBackground)
                        .listRowSeparatorTint(Color.adminHairline)
                        .listRowInsets(EdgeInsets(top: Spacing.xs, leading: Spacing.screenPadding, bottom: Spacing.xs, trailing: Spacing.screenPadding))
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable {
                await store.reload()
            }
        }
    }
}

struct AdminSaleRow: View {
    let sale: ManualSale

    private var title: String {
        sale.items.map(\.productName).joined(separator: ", ")
    }

    private var metaText: String {
        var parts = [sale.channelLabel, sale.paymentMethod.label, AdminSaleFormat.time(sale.createdAt)]
        if let soldBy = sale.soldByName, !soldBy.isEmpty {
            parts.append(soldBy)
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.sm) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.reflexBody(15, weight: .semibold))
                    .foregroundColor(sale.isVoided ? .adminTextSecondary : .adminTextPrimary)
                    .strikethrough(sale.isVoided)
                    .lineLimit(1)

                Text(metaText)
                    .font(.reflexBody(12))
                    .foregroundColor(.adminTextSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: Spacing.sm)

            VStack(alignment: .trailing, spacing: 3) {
                Text(Decimal(sale.total).formattedAsMoney)
                    .font(.reflexBody(15, weight: .bold))
                    .monospacedDigit()
                    .foregroundColor(sale.isVoided ? .adminTextSecondary : .adminTextPrimary)
                    .strikethrough(sale.isVoided)

                if sale.isVoided {
                    AdminStatusCaps(text: "Буцаасан", color: .adminRed)
                }
            }
        }
        .padding(.vertical, Spacing.xxs)
    }
}

struct AdminSaleDetailView: View {
    @Environment(AdminAppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    let sale: ManualSale
    let store: SalesListStore

    @State private var confirmVoid = false

    // The list holds the fresh copy after an undo.
    private var current: ManualSale {
        store.sales.first { $0.id == sale.id } ?? sale
    }

    var body: some View {
        ZStack {
            Color.adminBackground
                .ignoresSafeArea()

            List {
                Section {
                    ForEach(Array(current.items.enumerated()), id: \.offset) { _, item in
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.productName)
                                    .font(.reflexBody(15, weight: .semibold))
                                    .foregroundColor(.adminTextPrimary)
                                Text(AdminSaleFormat.lineDetail(size: item.size, color: item.color, quantity: item.quantity, unitPrice: item.unitPrice))
                                    .font(.reflexBody(12))
                                    .foregroundColor(.adminTextSecondary)
                            }
                            Spacer()
                            Text(Decimal(item.lineTotal).formattedAsMoney)
                                .font(.reflexBody(15, weight: .bold))
                                .monospacedDigit()
                                .foregroundColor(.adminTextPrimary)
                        }
                    }
                }
                .listRowBackground(Color.adminBackground)

                Section {
                    detailRow("Нийт", Decimal(current.total).formattedAsMoney)
                    detailRow("Хаана", current.channelLabel)
                    detailRow("Төлбөр", current.paymentMethod.label)
                    detailRow("Огноо", AdminSaleFormat.dateTime(current.createdAt))
                    detailRow("Бүртгэсэн", current.soldByName ?? "-")
                    if let note = current.note {
                        detailRow("Тэмдэглэл", note)
                    }
                    if let voidedAt = current.voidedAt {
                        detailRow("Буцаасан", AdminSaleFormat.dateTime(voidedAt))
                    }
                }
                .listRowBackground(Color.adminBackground)

                if appState.currentUser?.role == .admin, !current.isVoided {
                    Section {
                        Button(role: .destructive) {
                            confirmVoid = true
                        } label: {
                            HStack {
                                Text("Буцаах")
                                    .font(.reflexBody(15, weight: .semibold))
                                Spacer()
                                if store.voidingSaleId == current.id {
                                    ProgressView()
                                }
                            }
                        }
                        .disabled(store.voidingSaleId != nil)
                    } footer: {
                        Text("Буруу бүртгэлийг буцаавал бараа үлдэгдэлдээ буцаж орно.")
                            .font(.reflexBody(12))
                    }
                    .listRowBackground(Color.adminBackground)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
        .navigationTitle("Борлуулалт")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Энэ борлуулалтыг буцаах уу?", isPresented: $confirmVoid) {
            Button("Болих", role: .cancel) {}
            Button("Буцаах", role: .destructive) {
                Task {
                    if let message = await store.void(current) {
                        appState.showToast(message, type: .error)
                    } else {
                        appState.showToast("Буцаалаа. Үлдэгдэл нэмэгдлээ.", type: .success)
                        dismiss()
                    }
                }
            }
        } message: {
            Text("\(Decimal(current.total).formattedAsMoney) борлуулалтын бараа үлдэгдэлд буцаж орно.")
        }
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.reflexBody(14))
                .foregroundColor(.adminTextSecondary)
            Spacer()
            Text(value)
                .font(.reflexBody(14, weight: .semibold))
                .foregroundColor(.adminTextPrimary)
                .multilineTextAlignment(.trailing)
        }
    }
}

enum AdminSaleFormat {
    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let dateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy.MM.dd HH:mm"
        return formatter
    }()

    /// "14:20" today, "11.24 14:20" on other days.
    static func time(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) {
            return timeFormatter.string(from: date)
        }
        return String(dateTimeFormatter.string(from: date).dropFirst(5))
    }

    static func dateTime(_ date: Date) -> String {
        dateTimeFormatter.string(from: date)
    }

    /// "L · Хар · 2 ш × 80,000₮"
    static func lineDetail(size: String, color: String?, quantity: Int, unitPrice: Int) -> String {
        var parts = [size]
        if let color, !color.isEmpty {
            parts.append(color)
        }
        parts.append("\(quantity) ш × \(Decimal(unitPrice).formattedAsMoney)")
        return parts.joined(separator: " · ")
    }
}
