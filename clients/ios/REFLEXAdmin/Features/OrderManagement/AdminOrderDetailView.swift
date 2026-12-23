import SwiftUI
import UIKit
import REFLEXCore

extension AdminOrderFlow {
    static let receivedInUBTitle = "УБ-Д ХҮЛЭЭЖ АВСАН"
}

// One job: move the order forward. A single white primary button advances
// the flow (confirm -> [goods arrived, preorders] -> ship -> deliver); cancel and refund are gray-outline
// secondary actions behind plain-language confirmations that repeat the
// order number.
struct AdminOrderDetailView: View {
    @Environment(AdminAppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    let order: AdminOrder
    let onStatusChange: (() -> Void)?

    @State private var store: OrderDetailStore
    @State private var isRefundSheetPresented = false
    @State private var confirmAction: ConfirmAction?
    @State private var isStatusDialogPresented = false
    @State private var purchaseLines: [SupplierLine] = []
    @State private var purchaseLoadFailed = false

    init(order: AdminOrder, onStatusChange: (() -> Void)? = nil) {
        self.order = order
        self.onStatusChange = onStatusChange
        _store = State(initialValue: OrderDetailStore(order: order))
    }

    private enum ConfirmAction: Identifiable {
        case deliver
        case cancel
        case confirmRefund

        var id: Self { self }
    }

    private var orderNumber: String {
        "#\(order.id.prefix(8).uppercased())"
    }

    private var formattedTotal: String {
        Decimal(order.total).formattedAsMoney
    }

    private var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy.MM.dd HH:mm"
        return formatter.string(from: order.createdAt ?? Date())
    }

    private var canManagePayments: Bool {
        appState.currentUser?.role.canManagePayments == true
    }

    var body: some View {
        ZStack {
            Color.adminBackground
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.lg) {
                    header
                    AdminHairline()
                    primaryActionSection
                    AdminHairline()
                    customerSection
                    AdminHairline()
                    itemsSection
                    AdminHairline()
                    paymentSection
                    AdminHairline()
                    secondaryActions
                }
                .padding(.horizontal, Spacing.screenPadding)
                .padding(.vertical, Spacing.md)
                .padding(.bottom, Spacing.xl)
            }
        }
        .navigationTitle("Захиалга \(orderNumber)")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: purchaseOrderID) {
            await loadPurchaseLines()
        }
        .sheet(isPresented: $isRefundSheetPresented) {
            RefundRequestSheet(
                order: order,
                existingRequest: store.refundRequest,
                isSubmitting: store.isCreatingRefundRequest
            ) { input in
                await createRefundRequest(input: input)
            }
        }
        .alert(
            confirmTitle(for: confirmAction),
            isPresented: confirmAlertIsPresented,
            presenting: confirmAction
        ) { action in
            Button(confirmButtonTitle(for: action), role: action == .cancel ? .destructive : nil) {
                Task { await perform(action) }
            }
            Button("Үгүй, буцах", role: .cancel) {}
        } message: { action in
            Text(confirmMessage(for: action))
        }
        .confirmationDialog(
            "Захиалга \(orderNumber)-н төлөвийг сонгоно уу",
            isPresented: $isStatusDialogPresented,
            titleVisibility: .visible
        ) {
            ForEach([OrderStatus.confirmed, .processing, .shipped, .delivered], id: \.self) { status in
                if status != store.currentStatus {
                    Button(status == .processing && order.hasPreorderItems
                           ? AdminOrderFlow.receivedInUBTitle : AdminOrderStatusStyle.label(for: status)) {
                        // "Delivered" is terminal, so it always goes through
                        // the same confirmation as the primary button.
                        if status == .delivered {
                            confirmAction = .deliver
                        } else {
                            Task { await updateStatus(to: status) }
                        }
                    }
                }
            }
            Button("Болих", role: .cancel) {}
        }
    }

    // MARK: - Header

    // The order number is the hero: 30pt heavy tabular numerals with the
    // status as tracked caps on the same baseline.
    private var header: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack(alignment: .firstTextBaseline) {
                Text(orderNumber)
                    .font(.reflexBody(30, weight: .heavy))
                    .monospacedDigit()
                    .foregroundColor(.adminTextPrimary)

                Spacer()

                AdminStatusCaps(
                    text: AdminOrderStatusStyle.label(for: store.currentStatus),
                    color: AdminOrderStatusStyle.color(for: store.currentStatus)
                )
            }

            HStack(alignment: .firstTextBaseline) {
                Text("Төлбөр:")
                    .font(.reflexBody(16))
                    .foregroundColor(.adminTextSecondary)

                Text(store.currentPaymentStatus.displayName)
                    .font(.reflexBody(16, weight: .semibold))
                    .foregroundColor(paymentColor(for: store.currentPaymentStatus))

                Text(order.paymentMethod.uppercased())
                    .font(.reflexBody(16))
                    .foregroundColor(.adminTextSecondary)
            }

            if order.hasPreorderItems {
                AdminStatusCaps(text: AdminOrderFlow.preorderLabel, color: .adminTextPrimary)
            }

            Text("\(formattedDate) · \(formattedTotal)")
                .font(.reflexBody(16))
                .foregroundColor(.adminTextSecondary)

            if let externalStatus = order.deliveryStatusExternal, !externalStatus.isEmpty {
                Text("Boxfox: \(externalStatus)")
                    .font(.reflexBody(16))
                    .foregroundColor(.adminTextSecondary)
            }

            if let handoffCode = order.handoffCode, !handoffCode.isEmpty {
                HStack {
                    Text("Хүргэлтийн код: \(handoffCode)")
                        .font(.reflexBody(16))
                        .foregroundColor(.adminTextSecondary)

                    if let handoffStatus = order.handoffStatus, !handoffStatus.isEmpty {
                        Text(handoffStatusLabel(handoffStatus))
                            .font(.reflexBody(16, weight: .medium))
                            .foregroundColor(.adminTextPrimary)
                    }
                }
            }
        }
    }

    // MARK: - Primary action

    /// The one action that moves the order to its next state. The mapping
    /// lives in AdminOrderFlow, shared with the list's inline row action;
    /// the confirm step just gets its longer label here.
    private var nextStep: (title: String, status: OrderStatus)? {
        guard let step = AdminOrderFlow.nextStep(
            for: store.currentStatus,
            hasPreorderItems: order.hasPreorderItems
        ) else { return nil }
        if step.status == .processing && order.hasPreorderItems { return (AdminOrderFlow.receivedInUBTitle, step.status) }
        return step.status == .confirmed ? ("ЗАХИАЛГА БАТАЛГААЖУУЛАХ", step.status) : step
    }

    // QPay orders must be paid before they can be fulfilled (server rejects
    // otherwise), so we explain instead of showing a button that will fail.
    private var isBlockedByUnpaidQPay: Bool {
        AdminOrderFlow.isBlockedByUnpaidQPay(
            paymentMethod: order.paymentMethod,
            paymentStatus: store.currentPaymentStatus
        )
    }

    @ViewBuilder
    private var primaryActionSection: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            if let nextStep {
                if isBlockedByUnpaidQPay {
                    Text(AdminOrderFlow.unpaidQPayReason)
                        .font(.reflexBody(16))
                        .foregroundColor(.adminRed)

                    AdminPrimaryButton(
                        title: nextStep.title,
                        action: {},
                        isDisabled: true
                    )
                } else {
                    AdminPrimaryButton(
                        title: nextStep.title,
                        action: {
                            if nextStep.status == .delivered {
                                confirmAction = .deliver
                            } else {
                                Task { await updateStatus(to: nextStep.status) }
                            }
                        },
                        isLoading: store.isUpdatingStatus
                    )
                }
            } else {
                Text(store.currentStatus == .delivered
                    ? "Захиалга амжилттай дууссан."
                    : "Захиалга цуцлагдсан.")
                    .font(.reflexBody(18, weight: .semibold))
                    .foregroundColor(AdminOrderStatusStyle.color(for: store.currentStatus))
            }
        }
    }

    // MARK: - Customer

    private var customerSection: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            AdminScreenSectionTitle(title: "Хэрэглэгч")

            AdminInfoRow(icon: "phone", title: "Утас", value: order.phone) {
                callCustomer()
            }

            AdminInfoRow(
                icon: "location",
                title: "Хаяг",
                value: order.address.isEmpty ? "Хаяг бүртгэгдээгүй" : order.address
            )
        }
    }

    // MARK: - Items

    private var purchaseOrderID: String? {
        guard order.hasPreorderItems, store.currentStatus == .confirmed, store.currentPaymentStatus == .paid else {
            return nil
        }
        return order.id
    }

    private func loadPurchaseLines() async {
        purchaseLines = []
        purchaseLoadFailed = false
        guard let id = purchaseOrderID else { return }
        do {
            let lines = try await AdminService.shared.fetchSupplierLines(orderId: id)
            guard !Task.isCancelled, purchaseOrderID == id else { return }
            purchaseLines = lines
        } catch {
            guard !Task.isCancelled, purchaseOrderID == id else { return }
            purchaseLoadFailed = true
        }
    }

    private var itemsSection: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            AdminScreenSectionTitle(title: "Бараа")

            VStack(spacing: Spacing.sm) {
                ForEach(order.items) { item in
                    OrderItemRow(item: item, purchaseLine: purchaseOrderID == nil ? nil : purchaseLines.first {
                        $0.productId == item.productId && $0.size == item.size
                    })
                }
                if purchaseOrderID != nil && purchaseLoadFailed {
                    Button("Нийлүүлэгчийн мэдээллийг дахин ачаалах") {
                        Task { await loadPurchaseLines() }
                    }
                    .font(.reflexBody(14))
                    .foregroundColor(.adminTextPrimary)
                }
            }

            HStack {
                Text("Нийт дүн")
                    .font(.reflexBody(16))
                    .foregroundColor(.adminTextSecondary)

                Spacer()

                Text(formattedTotal)
                    .font(.reflexBody(18, weight: .bold))
                    .foregroundColor(.adminTextPrimary)
            }
        }
    }

    // MARK: - Payment

    @ViewBuilder
    private var paymentSection: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            AdminScreenSectionTitle(title: "Төлбөр")

            if canManagePayments {
                PaymentStatusPicker(
                    currentStatus: $store.currentPaymentStatus,
                    isUpdating: store.isUpdatingPayment,
                    disabledStatuses: disabledPaymentStatuses()
                ) { newStatus in
                    if newStatus == .refunded {
                        confirmAction = .confirmRefund
                    } else {
                        Task { await updatePaymentStatus(to: newStatus) }
                    }
                }
            } else {
                Text("Төлбөрийн төлөвийг зөвхөн админ өөрчилнө.")
                    .font(.reflexBody(16))
                    .foregroundColor(.adminTextSecondary)
            }

            refundCard
        }
    }

    @ViewBuilder
    private var refundCard: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            if let refundRequest = store.refundRequest {
                Text("Буцаалт")
                    .font(.reflexBody(16, weight: .semibold))
                    .foregroundColor(.adminTextPrimary)

                refundMetaRow(title: "Төлөв", value: refundStatusText(refundRequest.status))
                refundMetaRow(title: "Шалтгаан", value: refundRequest.reason)
                refundMetaRow(
                    title: "Дүн",
                    value: Decimal(refundRequest.amount ?? order.total).formattedAsMoney
                )

                if let notes = refundRequest.notes, !notes.isEmpty {
                    refundMetaRow(title: "Тэмдэглэл", value: notes)
                }

                refundMetaRow(
                    title: "Лавлах",
                    value: (refundRequest.externalReference?.isEmpty == false)
                        ? refundRequest.externalReference!
                        : "Оруулаагүй"
                )

                // An open request without a reference (e.g. auto-created)
                // cannot be confirmed; the same POST adds the reference.
                if needsRefundReference(refundRequest) {
                    Text("Буцаалтыг баталгаажуулахын тулд гүйлгээний лавлах оруулна уу.")
                        .font(.reflexBody(16))
                        .foregroundColor(.adminTextSecondary)

                    AdminBigOutlineButton(
                        title: "Лавлах оруулах",
                        isLoading: store.isCreatingRefundRequest
                    ) {
                        isRefundSheetPresented = true
                    }
                }

                if canManagePayments && refundRequest.status == "requested" && store.currentPaymentStatus != .refunded {
                    AdminBigOutlineButton(
                        title: "Буцаалтыг баталгаажуулах",
                        isLoading: store.isUpdatingPayment,
                        isDisabled: !canConfirmRefund()
                    ) {
                        confirmAction = .confirmRefund
                    }
                }
            } else if canCreateRefundRequest() {
                Text("Төлөгдсөн захиалгад буцаалтын хүсэлт үүсгээд дараа нь баталгаажуулна.")
                    .font(.reflexBody(16))
                    .foregroundColor(.adminTextSecondary)

                AdminBigOutlineButton(title: "Буцаалтын хүсэлт үүсгэх") {
                    isRefundSheetPresented = true
                }
            }
        }
    }

    // MARK: - Secondary actions

    @ViewBuilder
    private var secondaryActions: some View {
        VStack(spacing: Spacing.sm) {
            AdminBigOutlineButton(title: "Хэрэглэгч рүү залгах") {
                callCustomer()
            }

            if store.currentStatus != .cancelled && store.currentStatus != .delivered {
                // Same guard as the primary button: every status this dialog
                // offers is a fulfillment step, which the backend rejects
                // while a QPay order is unpaid.
                if !isBlockedByUnpaidQPay {
                    AdminBigOutlineButton(title: "Өөр төлөв сонгох") {
                        isStatusDialogPresented = true
                    }
                }

                AdminBigOutlineButton(
                    title: "Захиалга цуцлах",
                    titleColor: .adminRed,
                    isLoading: store.isUpdatingStatus
                ) {
                    confirmAction = .cancel
                }
            }
        }
    }

    // MARK: - Confirmation dialogs

    private var confirmAlertIsPresented: Binding<Bool> {
        Binding(
            get: { confirmAction != nil },
            set: { if !$0 { confirmAction = nil } }
        )
    }

    private func confirmTitle(for action: ConfirmAction?) -> String {
        switch action {
        case .deliver: return "Захиалга \(orderNumber) хүргэгдсэн үү?"
        case .cancel: return "Захиалга \(orderNumber)-г цуцлах уу?"
        case .confirmRefund: return "Захиалга \(orderNumber)-н төлбөрийг буцаах уу?"
        case nil: return ""
        }
    }

    private func confirmMessage(for action: ConfirmAction) -> String {
        switch action {
        case .deliver:
            return "Захиалга дууссан гэж тэмдэглэгдэнэ. Дараа нь өөрчлөх боломжгүй."
        case .cancel:
            return "Захиалга цуцлагдаж, барааны нөөц буцаан нэмэгдэнэ. Дараа нь өөрчлөх боломжгүй."
        case .confirmRefund:
            return "\(Decimal(store.refundRequest?.amount ?? order.total).formattedAsMoney) буцаагдсан гэж бүртгэгдэнэ."
        }
    }

    private func confirmButtonTitle(for action: ConfirmAction) -> String {
        switch action {
        case .deliver: return "Тийм, хүргэгдсэн"
        case .cancel: return "Тийм, цуцлах"
        case .confirmRefund: return "Тийм, буцаах"
        }
    }

    private func perform(_ action: ConfirmAction) async {
        switch action {
        case .deliver:
            await updateStatus(to: .delivered)
        case .cancel:
            await updateStatus(to: .cancelled)
        case .confirmRefund:
            await updatePaymentStatus(to: .refunded)
        }
    }

    // MARK: - Helpers

    private func refundMetaRow(title: String, value: String) -> some View {
        HStack(alignment: .top, spacing: Spacing.sm) {
            Text(title)
                .font(.reflexBody(16))
                .foregroundColor(.adminTextSecondary)
                .frame(width: 100, alignment: .leading)

            Text(value)
                .font(.reflexBody(16))
                .foregroundColor(.adminTextPrimary)
                .multilineTextAlignment(.leading)

            Spacer()
        }
    }

    private func refundStatusText(_ status: String) -> String {
        switch status {
        case "confirmed":
            return "Баталгаажсан"
        default:
            return "Хүсэлт үүссэн"
        }
    }

    private func handoffStatusLabel(_ status: String) -> String {
        switch status {
        case "ready_for_handoff":
            return "Бэлдэж байна"
        case "handed_to_boxfox":
            return "Boxfox-д хүлээлгэв"
        case "in_transit":
            return "Хүргэлтэнд явж байна"
        case "delivered":
            return "Хүргэгдсэн"
        case "issue":
            return "Анхаарах"
        default:
            return status
        }
    }

    private func paymentColor(for status: PaymentStatus) -> Color {
        switch status {
        case .pending, .awaitingPayment: return .adminAmber
        case .paid: return .adminSuccess
        case .expired: return .adminTextSecondary
        case .failed: return .adminRed
        case .refunded: return .adminTextPrimary
        }
    }

    private func canCreateRefundRequest() -> Bool {
        store.currentPaymentStatus == .paid && store.refundRequest == nil && !store.isCreatingRefundRequest
    }

    private func needsRefundReference(_ refundRequest: AdminRefundRequest) -> Bool {
        refundRequest.status == "requested"
            && store.currentPaymentStatus == .paid
            && (refundRequest.externalReference?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    private func canConfirmRefund() -> Bool {
        guard let refundRequest = store.refundRequest else { return false }
        return refundRequest.status == "requested"
            && !(refundRequest.externalReference?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    private func disabledPaymentStatuses() -> Set<PaymentStatus> {
        var disabled: Set<PaymentStatus> = []
        if store.currentStatus == .cancelled {
            disabled.insert(.awaitingPayment)
            disabled.insert(.paid)
        }
        if store.refundRequest == nil || !canConfirmRefund() {
            disabled.insert(.refunded)
        }
        // The backend rejects any non-paid payment status on a QPay order
        // that has entered fulfillment (only refund-with-cancel is allowed),
        // so downgrades are guaranteed 409s.
        let isFulfilled = ![OrderStatus.pending, .cancelled].contains(store.currentStatus)
        if order.paymentMethod.lowercased() == "qpay" && isFulfilled {
            disabled.formUnion([.pending, .awaitingPayment, .expired, .failed])
        }
        return disabled
    }

    private func updateStatus(to newStatus: OrderStatus) async {
        let didUpdate = await store.updateStatus(for: order, to: newStatus)
        if didUpdate {
            appState.showToast("Захиалгын төлөв шинэчлэгдлээ", type: .success)
            onStatusChange?()
            if newStatus == .cancelled {
                dismiss()
            }
        } else {
            appState.showToast(store.errorMessage ?? "Төлөв шинэчлэхэд алдаа гарлаа", type: .error)
        }
    }

    private func updatePaymentStatus(to newStatus: PaymentStatus) async {
        let didUpdate = await store.updatePaymentStatus(for: order, to: newStatus)
        if didUpdate {
            let message = newStatus == .refunded ? "Буцаалт баталгаажлаа" : "Төлбөрийн төлөв шинэчлэгдлээ"
            appState.showToast(message, type: .success)
            onStatusChange?()
        } else {
            appState.showToast(store.errorMessage ?? "Төлбөрийн төлөв шинэчлэхэд алдаа гарлаа", type: .error)
        }
    }

    private func createRefundRequest(input: AdminRefundRequestInput) async {
        let isAddingReference = store.refundRequest != nil
        let didCreate = await store.createRefundRequest(for: order, input: input)
        if didCreate {
            isRefundSheetPresented = false
            appState.showToast(isAddingReference ? "Лавлах хадгалагдлаа" : "Буцаалтын хүсэлт үүслээ", type: .success)
            onStatusChange?()
        } else {
            appState.showToast(store.errorMessage ?? "Буцаалтын хүсэлт үүсгэхэд алдаа гарлаа", type: .error)
        }
    }

    private func callCustomer() {
        let phone = order.phone.replacingOccurrences(of: " ", with: "")
        guard let url = URL(string: "tel://\(phone)") else { return }
        UIApplication.shared.open(url)
    }
}

struct OrderItemRow: View {
    let item: AdminOrderItem
    let purchaseLine: SupplierLine?

    private static let suppliers = [
        "mobile.yangkeduo.com": "Pinduoduo", "detail.1688.com": "1688",
        "item.taobao.com": "Taobao", "www.alibaba.com": "Alibaba.com"
    ]

    private func supplierStatus(_ status: String) -> String {
        switch status {
        case "manual": "Гараар захиална"
        case "paid": "Төлсөн"
        case "shipped": "Ачуулсан"
        case "awaiting_payment": "төлбөр хүлээж байна"
        case "review": "захиалгыг шалгана уу"
        default: "захиалга хийгдэж байна"
        }
    }

    private var formattedPrice: String {
        Decimal(item.price).formattedAsMoney
    }

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.productName)
                    .font(.reflexBody(16, weight: .medium))
                    .foregroundColor(.adminTextPrimary)
                    .lineLimit(2)

                Text("Размер \(item.size) · \(item.quantity) ширхэг" + (item.preorder ? " · Урьдчилсан" : ""))
                    .font(.reflexBody(16))
                    .foregroundColor(.adminTextSecondary)

                Text("Код: \(item.lineCode)")
                    .font(.reflexBody(16))
                    .foregroundColor(.adminTextSecondary)

                if let line = purchaseLine, let url = URL(string: line.link),
                   url.scheme == "https", let supplier = Self.suppliers[url.host ?? ""] {
                    if let status = line.purchaseStatus {
                        Text(supplierStatus(status) + (line.supplierOrderId.map { " · " + $0 } ?? ""))
                            .font(.reflexBody(14))
                            .textSelection(.enabled)
                    }
                    Link(destination: url) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(line.label) × \(line.quantity)")
                            Text("\(supplier) · SKU \(line.skuId) ↗").underline()
                        }
                        .font(.reflexBody(14))
                        .foregroundColor(.adminTextPrimary)
                    }
                    .padding(.top, Spacing.xs)
                }
            }

            Spacer()

            Text(formattedPrice)
                .font(.reflexBody(16, weight: .semibold))
                .foregroundColor(.adminTextPrimary)
        }
    }
}

// Payment states as labeled rows; word plus color, tap to change.
struct PaymentStatusPicker: View {
    @Binding var currentStatus: PaymentStatus
    let isUpdating: Bool
    let disabledStatuses: Set<PaymentStatus>
    let onStatusChange: (PaymentStatus) -> Void

    private let statuses: [PaymentStatus] = [
        .pending,
        .awaitingPayment,
        .paid,
        .failed,
        .expired,
        .refunded,
    ]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(statuses, id: \.self) { status in
                Button {
                    guard status != currentStatus else { return }
                    onStatusChange(status)
                } label: {
                    HStack {
                        Text(status.displayName)
                            .font(.reflexBody(16, weight: currentStatus == status ? .bold : .regular))
                            .foregroundColor(
                                disabledStatuses.contains(status)
                                    ? .adminTextSecondary
                                    : (currentStatus == status ? paymentColor(for: status) : .adminTextPrimary)
                            )

                        Spacer()

                        if currentStatus == status {
                            if isUpdating {
                                ProgressView()
                            } else {
                                Text("Одоогийн төлөв")
                                    .font(.reflexBody(16, weight: .medium))
                                    .foregroundColor(.adminTextSecondary)
                            }
                        }
                    }
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isUpdating || disabledStatuses.contains(status))

                if status != statuses.last {
                    AdminHairline()
                }
            }
        }
    }

    private func paymentColor(for status: PaymentStatus) -> Color {
        switch status {
        case .pending, .awaitingPayment: return .adminAmber
        case .paid: return .adminSuccess
        case .expired: return .adminTextSecondary
        case .failed: return .adminRed
        case .refunded: return .adminTextPrimary
        }
    }
}

private struct RefundRequestSheet: View {
    @Environment(\.dismiss) private var dismiss

    let order: AdminOrder
    /// Set when adding the reference to an open request: fields start from
    /// it and the backend updates that request instead of making a new one.
    var existingRequest: AdminRefundRequest?
    let isSubmitting: Bool
    let onSubmit: (AdminRefundRequestInput) async -> Void

    @State private var reason = ""
    @State private var notes = ""
    @State private var amountText = ""
    @State private var externalReference = ""

    private var isValid: Bool {
        !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !externalReference.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.md) {
                    AdminFormTextField(
                        placeholder: "Буцаалтын шалтгаан",
                        text: $reason,
                        icon: "text.bubble"
                    )

                    AdminFormTextField(
                        placeholder: "Тэмдэглэл",
                        text: $notes,
                        icon: "note.text",
                        isMultiline: true
                    )

                    AdminFormTextField(
                        placeholder: "Буцаах дүн",
                        text: $amountText,
                        icon: "creditcard",
                        keyboardType: .decimalPad
                    )

                    AdminFormTextField(
                        placeholder: "Гүйлгээний лавлах дугаар",
                        text: $externalReference,
                        icon: "number"
                    )

                    Text("Буцаалтыг дараа нь баталгаажуулахын тулд лавлах заавал шаардлагатай.")
                        .font(.reflexBody(16))
                        .foregroundColor(.adminTextSecondary)
                }
                .padding(Spacing.screenPadding)
            }
            .background(Color.adminBackground)
            .navigationTitle(existingRequest == nil ? "Буцаалтын хүсэлт" : "Гүйлгээний лавлах")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Хаах") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(isSubmitting ? "Илгээж байна..." : (existingRequest == nil ? "Үүсгэх" : "Хадгалах")) {
                        Task {
                            await onSubmit(
                                AdminRefundRequestInput(
                                    orderId: order.id,
                                    reason: reason.trimmingCharacters(in: .whitespacesAndNewlines),
                                    notes: notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                        ? nil
                                        : notes.trimmingCharacters(in: .whitespacesAndNewlines),
                                    amount: Double(amountText.trimmingCharacters(in: .whitespacesAndNewlines)),
                                    externalReference: externalReference.trimmingCharacters(in: .whitespacesAndNewlines)
                                )
                            )
                        }
                    }
                    .disabled(!isValid || isSubmitting)
                }
            }
            .task {
                if let existingRequest, reason.isEmpty {
                    reason = existingRequest.reason
                    notes = existingRequest.notes ?? ""
                    if let amount = existingRequest.amount {
                        amountText = String(Int(amount.rounded()))
                    }
                }
                if amountText.isEmpty {
                    amountText = String(Int(order.total.rounded()))
                }
            }
        }
    }
}

#Preview {
    NavigationStack {
        AdminOrderDetailView(
            order: AdminOrder(
                id: "preview-123",
                data: [
                    "phone": "+976 99123456",
                    "address": "Улаанбаатар, Сүхбаатар дүүрэг, 1-р хороо",
                    "items": [
                        ["productId": "1", "productName": "Ноосон цамц", "size": "M", "quantity": 2, "price": 89000.0],
                        ["productId": "2", "productName": "Джинс өмд", "size": "L", "quantity": 1, "price": 120000.0]
                    ],
                    "total": 298000.0,
                    "status": "confirmed",
                    "paymentMethod": "qpay",
                    "paymentStatus": "paid"
                ]
            )
        )
        .environment(AdminAppState())
    }
}
