import SwiftUI
import REFLEXCore

enum CheckoutField: Hashable {
    case building
    case entrance
    case floor
    case unit
    case phone
    case otp
    case notes
}

// MARK: - Checkout View
struct CheckoutView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    let deliveryOption: DeliveryOption
    /// Шууд авах: check out this one line instead of the cart. The cart
    /// is left untouched when the order goes through.
    var buyNowItem: CartItem? = nil

    // Address fields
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
    @State private var phone = ""
    @State private var notes = ""
    @State private var showConfirmation = false
    @State private var placedOrder: Order?
    @State private var hasInitializedCheckout = false
    @State private var checkoutUserId: String?

    // QPay payment states
    @State private var showQPayPayment = false
    @State private var qpayInvoice: QPayInvoice?
    @State private var pendingOrderId: String?
    @State private var paymentAmount: Decimal = 0
    @State private var paymentItems: [CartItem] = []
    @State private var isCreatingInvoice = false
    @State private var showError = false
    @State private var errorMessage = ""
    @State private var canRetryPayment = false
    @State private var cartQuote: CartQuote?
    @State private var showQuoteError = false
    /// Bumped after a coupon error so the quote is fetched again.
    @State private var quoteRetry = 0

    // Mock summary rows: collapsed by default, expanded on tap or when
    // the Төлөх press finds them incomplete.
    @State private var showItemsSection = false
    @State private var showRecipientSection = false
    @State private var showAddressSection = false

    // Inline phone verification state
    @State private var otpCode = ""
    @State private var verifiedPhone: String?
    @State private var otpRequestedPhone: String?
    @State private var isSendingOTP = false
    @State private var isVerifyingOTP = false
    @State private var hasSentOTP = false
    @State private var resendTimer = 0
    @State private var resendAvailableAt: Date?
    @State private var resendTimerTask: Task<Void, Never>?
    @State private var verificationError: String?
    @FocusState private var focusedField: CheckoutField?

    private var cartItems: [CartItem] {
        buyNowItem.map { [$0] } ?? appState.cartItems
    }

    private var isCurrentCheckoutCustomer: Bool {
        !hasInitializedCheckout || checkoutUserId == appState.currentUser?.id
    }

    private var quoteKey: String {
        CartQuote.key(items: cartItems, delivery: deliveryOption, userId: checkoutUserId, retry: quoteRetry)
    }

    /// Server price with coupons for this exact cart. Its coupon ids go to
    /// checkout; nil means local totals (still loading, or no quote).
    private var quote: OrderQuote? {
        cartQuote.quote(for: quoteKey)
    }

    /// Guests use the same button to open OTP. Only an authenticated
    /// checkout needs a quote, and a failed one can reopen the retry alert.
    private var isQuotePending: Bool {
        checkoutUserId != nil && cartQuote?.key != quoteKey
    }

    private var subtotal: Decimal {
        quote.map { Decimal($0.subtotal) } ?? cartItems.reduce(0) { $0 + $1.totalPrice }
    }

    private var deliveryFee: Decimal {
        deliveryOption.fee
    }

    private var total: Decimal {
        quote.map { Decimal($0.total) } ?? subtotal + deliveryFee
    }

    private var apartmentDetails: String {
        [
            entrance.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty.map { "\($0)-р орц" },
            floor.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty.map { "\($0) давхар" },
            unit.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty.map { "\($0) тоот" },
        ]
        .compactMap { $0 }
        .joined(separator: ", ")
    }

    private var isCheckoutInfoValid: Bool {
        let hasValidPhone = phone.count == 8 && phone.allSatisfy { $0.isNumber }
        guard deliveryOption == .delivery else {
            return hasValidPhone
        }

        return districtId != nil &&
            horooId != nil &&
            !building.trimmingCharacters(in: .whitespaces).isEmpty &&
            !entrance.trimmingCharacters(in: .whitespaces).isEmpty &&
            !floor.trimmingCharacters(in: .whitespaces).isEmpty &&
            !unit.trimmingCharacters(in: .whitespaces).isEmpty &&
            hasValidPhone
    }

    private var isPhoneVerified: Bool {
        phone.count == 8 && verifiedPhone == phone
    }

    private var availableHoroos: [BoxfoxHoroo] {
        geoMetadata.horoos(for: districtId)
    }

    private var structuredDeliveryAddress: StructuredDeliveryAddress? {
        guard deliveryOption == .delivery else {
            return nil
        }

        guard
            let districtId,
            let horooId,
            !district.isEmpty,
            !khoroo.isEmpty,
            !building.trimmingCharacters(in: .whitespaces).isEmpty,
            !apartmentDetails.isEmpty
        else {
            return nil
        }

        return StructuredDeliveryAddress(
            district: district,
            districtId: districtId,
            khoroo: khoroo,
            horooId: horooId,
            building: building.trimmingCharacters(in: .whitespacesAndNewlines),
            apartment: apartmentDetails
        )
    }

    private var fullAddress: String {
        if deliveryOption == .pickup {
            return StorefrontInfo.pickupAddress
        }
        return structuredDeliveryAddress?.deliveryAddress ?? ""
    }

    /// Collapsed ХҮЛЭЭН АВАГЧ row value (mock: "Ирмүүн · 9911 2233").
    private var recipientSummary: String {
        guard phone.count == 8 else { return "Утасны дугаараа оруулна уу" }
        let formatted = "\(phone.prefix(4)) \(phone.suffix(4))"
        return isPhoneVerified ? formatted : "\(formatted) · баталгаажуулаагүй"
    }

    /// Collapsed ХАЯГ row value.
    private var addressSummary: String {
        structuredDeliveryAddress?.deliveryAddress ?? "Хаягаа оруулна уу"
    }

    var body: some View {
            ZStack {
                Color.backgroundPrimary
                    .ignoresSafeArea()

                if !isCurrentCheckoutCustomer {
                    Color.clear
                } else if showConfirmation, let order = placedOrder {
                    OrderConfirmationView(
                        order: order,
                        orderDisplayId: pendingOrderId ?? order.id,
                        deliveryOption: order.deliveryOption == "pickup" ? .pickup : .delivery
                    ) {
                        dismiss()
                    }
                } else {
                    ScrollView {
                        VStack(spacing: 0) {
                            // Mock .hdr: heavy in-body title, no nav-bar title.
                            HStack {
                                Text("Хүргэлт ба төлбөр")
                                    .font(.reflexHeavy(20))
                                    .foregroundColor(.textPrimary)
                                Spacer()
                            }
                            .accessibilityAddTraits(.isHeader)
                            .padding(.bottom, Spacing.md)

                            // Mock summary rows — collapsed like the mock,
                            // tapping a row opens its editor (Irmuun's call,
                            // 2026-09-13). Incomplete rows carry a red dot.
                            // The first .frow carries a top hairline in the
                            // mock, so the stack draws one.
                            VStack(spacing: 0) {
                                CheckoutDisclosureRow(
                                    label: "БАРАА",
                                    value: "\(cartItems.count) бараа · \(subtotal.formattedAsMoney)",
                                    isExpanded: $showItemsSection
                                ) {
                                    OrderSummarySection(items: cartItems)
                                }

                                CheckoutDisclosureRow(
                                    label: "ХҮЛЭЭН АВАГЧ",
                                    value: recipientSummary,
                                    incomplete: !isPhoneVerified,
                                    isExpanded: $showRecipientSection
                                ) {
                                    PhoneVerifySection(
                                        phone: $phone,
                                        otpCode: $otpCode,
                                        focusedField: $focusedField,
                                        isPhoneVerified: isPhoneVerified,
                                        hasSentOTP: hasSentOTP,
                                        isSendingOTP: isSendingOTP,
                                        isVerifyingOTP: isVerifyingOTP,
                                        resendTimer: resendTimer,
                                        verificationError: verificationError,
                                        onPhoneChanged: handlePhoneChange,
                                        onSendOTP: sendOTP,
                                        onVerifyOTP: verifyOTP
                                    )
                                }

                                if deliveryOption == .delivery {
                                    CheckoutDisclosureRow(
                                        label: "ХАЯГ",
                                        value: addressSummary,
                                        incomplete: structuredDeliveryAddress == nil,
                                        isExpanded: $showAddressSection
                                    ) {
                                        AddressFieldsSection(
                                            districts: geoMetadata.districts,
                                            availableHoroos: availableHoroos,
                                            isLoadingGeo: isLoadingGeo,
                                            district: $district,
                                            districtId: $districtId,
                                            khoroo: $khoroo,
                                            horooId: $horooId,
                                            building: $building,
                                            entrance: $entrance,
                                            floor: $floor,
                                            unit: $unit,
                                            notes: $notes,
                                            focusedField: $focusedField,
                                            onSelectDistrict: selectDistrict,
                                            onSelectHoroo: selectHoroo
                                        )
                                    }
                                } else {
                                    CheckoutDisclosureRow(
                                        label: "ДЭЛГҮҮРЭЭС АВАХ",
                                        value: StorefrontInfo.address,
                                        isExpanded: $showAddressSection
                                    ) {
                                        PickupStoreCard(
                                            onOpenGoogleMaps: openStoreInGoogleMaps,
                                            onCallStore: callStore
                                        )
                                    }
                                }

                                CheckoutStaticRow(
                                    label: "ХҮРГЭЛТ",
                                    value: deliveryOption == .delivery
                                        ? "Boxfox · 1-3 ажлын өдөр · 6,000₮"
                                        : "Дэлгүүрээс авах · үнэгүй"
                                )

                                CheckoutStaticRow(label: "ТӨЛБӨР", value: "QPay")
                            }
                            .overlay(alignment: .top) {
                                Rectangle().fill(Color.hairline).frame(height: 1)
                            }

                            // One quiet notice when any item is preorder.
                            if cartItems.contains(where: { $0.product.displayPreorder != nil }) {
                                PreorderCheckoutNotice()
                                    .padding(.vertical, Spacing.sm)
                            }

                            // Mock .tot directly after the rows, CTA after it.
                            PaymentSummarySection(
                                subtotal: subtotal,
                                deliveryFee: deliveryFee,
                                total: total,
                                quote: quote
                            )

                            // Tappable except while this cart's quote loads: an
                            // incomplete form expands the missing rows instead
                            // of graying the CTA out.
                            PlaceOrderButton(
                                isEnabled: !isCreatingInvoice && !isQuotePending,
                                isLoading: isCreatingInvoice
                            ) {
                                handleCheckout()
                            }
                            // Render: CTA top sits 42pt under the Нийт
                            // baseline (CSS 14px margin plus .tot line
                            // leads), on top of the .tot 15pt bottom inset.
                            .padding(.top, 23)
                        }
                        .padding(.horizontal, Spacing.screenPadding)
                        .padding(.top, 20) // mock .hdr top padding 16px
                        .padding(.bottom, Spacing.lg)
                        .frame(maxWidth: 560)
                        .frame(maxWidth: .infinity)
                    }
                    .scrollDismissesKeyboard(.interactively)
                }
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .preferredColorScheme(.dark)
            .navigationBarBackButtonHidden(true)
            .toolbar {
                if !showConfirmation {
                    PlainNavButton {
                        if focusedField != nil {
                            focusedField = nil
                            return
                        }
                        // Analytics: track checkout abandonment
                        AnalyticsService.trackCheckoutAbandoned(
                            step: "checkout_form",
                            items: cartItems,
                            totalValue: total
                        )
                        dismiss()
                    }
                }
            }
            .onAppear {
                initializeCheckoutIfNeeded()
                resumeResendTimer()
            }
            .onDisappear {
                resendTimerTask?.cancel()
                resendTimerTask = nil
            }
            .onChange(of: NetworkMonitor.shared.isConnected) { _, isConnected in
                if isConnected {
                    loadGeoMetadata()
                }
            }
            .onChange(of: appState.currentUser?.id) { _, _ in
                guard !isCurrentCheckoutCustomer else { return }
                resetOTPEntry()
                verifiedPhone = nil
                showQPayPayment = false
                dismiss()
            }
            .fullScreenCover(isPresented: $showQPayPayment) {
                if isCurrentCheckoutCustomer, let customerId = checkoutUserId,
                   let invoice = qpayInvoice, let orderId = pendingOrderId {
                    QPayPaymentView(
                        amount: paymentAmount,
                        invoice: invoice,
                        cartItems: paymentItems,
                        pendingOrderId: orderId,
                        customerId: customerId,
                        deliveryAddress: fullAddress,
                        phone: phone,
                        deliveryOption: deliveryOption,
                        onPaymentComplete: { order in
                            guard isCurrentCheckoutCustomer else { return }
                            placedOrder = order
                            withAnimation(.reflexSpring) {
                                showConfirmation = true
                            }
                        }
                    )
                }
            }
            .task(id: quoteKey) {
                await loadCheckoutQuote()
            }
            .alert("Купон шалгаж чадсангүй.", isPresented: $showQuoteError) {
                Button("Дахин шалгах") { quoteRetry += 1 }
                Button("Болих", role: .cancel) { }
            }
            .alert("Төлбөр", isPresented: $showError) {
                if canRetryPayment {
                    Button("Дахин оролдох") {
                        proceedToPayment()
                    }
                    Button("Болих", role: .cancel) { }
                } else {
                    Button("OK") { }
                }
            } message: {
                Text(errorMessage)
            }
    }

    @MainActor
    private func loadCheckoutQuote() async {
        showQuoteError = false
        guard let customerId = checkoutUserId, !cartItems.isEmpty, !showConfirmation else { return }
        let key = quoteKey
        cartQuote = nil
        await CouponService.shared.refresh()
        guard !Task.isCancelled, key == quoteKey else { return }
        let result = await CartQuote.load(items: cartItems, delivery: deliveryOption, key: key)
        guard !Task.isCancelled, key == quoteKey, isCurrentCheckoutCustomer else { return }
        if result.quote == nil, !isCreatingInvoice, !showQPayPayment, !showConfirmation {
            // A paid attempt must still be recoverable during a quote outage.
            do {
                let paid = try await QPayService.shared.recoverExistingPayment(customerId: customerId)
                guard !Task.isCancelled, key == quoteKey, isCurrentCheckoutCustomer else { return }
                if let paid {
                    try completePaidOrder(paid, customerId: customerId, items: cartItems)
                    return
                }
            } catch QPayError.refundPending(let orderId) {
                guard !Task.isCancelled, key == quoteKey, isCurrentCheckoutCustomer else { return }
                cartQuote = result
                errorMessage = QPayError.refundPending(orderId: orderId).localizedDescription
                canRetryPayment = false
                showError = true
                return
            } catch {
                // Keep the saved attempt and retry verification with the quote.
            }
            guard !Task.isCancelled, key == quoteKey, isCurrentCheckoutCustomer else { return }
            showQuoteError = !showError
        }
        cartQuote = result
    }

    private func completePaidOrder(_ order: Order, customerId: String, items: [CartItem]) throws {
        try QPayService.shared.completeCheckout(order: order, customerId: customerId) { cartUpdate in
            try appState.reconcileCart(orderId: order.id, customerId: customerId, after: cartUpdate)
            pendingOrderId = order.id
            paymentAmount = order.total
            placedOrder = order
            AnalyticsService.trackPurchase(orderId: order.id, total: order.total, items: items)
            withAnimation(.reflexSpring) {
                showConfirmation = true
            }
        }
    }

    private func initializeCheckoutIfNeeded() {
        // A sheet, bank-app return or resize belongs to the same attempt.
        if !hasInitializedCheckout {
            hasInitializedCheckout = true
            checkoutUserId = appState.currentUser?.id
            autoFillFromProfile()
            AnalyticsService.trackScreen("Checkout")
            AnalyticsService.trackBeginCheckout(items: cartItems, total: total)
        }
        loadGeoMetadata()
    }

    private func autoFillFromProfile() {
        // Fill address from last checkout
        if let lastDistrict = appState.lastCheckoutDistrict, !lastDistrict.isEmpty {
            district = lastDistrict
        }
        districtId = appState.lastCheckoutDistrictId
        if let lastKhoroo = appState.lastCheckoutKhoroo, !lastKhoroo.isEmpty {
            khoroo = lastKhoroo
        }
        horooId = appState.lastCheckoutHorooId
        if let lastBuilding = appState.lastCheckoutBuilding, !lastBuilding.isEmpty {
            building = lastBuilding
        }
        if let lastApartment = appState.lastCheckoutApartment, !lastApartment.isEmpty {
            applySavedApartment(lastApartment)
        }
        // Phone from account (not last checkout)
        if let user = appState.currentUser, let userPhone = user.phone, !userPhone.isEmpty {
            let normalizedPhone = String(userPhone.replacingOccurrences(of: "+976", with: "").filter { $0.isNumber }.prefix(8))
            phone = normalizedPhone
            verifiedPhone = appState.isCheckoutPhoneTrusted(phone: normalizedPhone, userId: user.id) ? normalizedPhone : nil
        }
    }

    private func handleCheckout() {
        if checkoutUserId != nil, !isQuotePending, quote == nil {
            showQuoteError = true
            return
        }
        guard isCheckoutInfoValid else {
            // Open whichever collapsed row is missing information.
            withAnimation(.reflexQuick) {
                if phone.count != 8 { showRecipientSection = true }
                if deliveryOption == .delivery && structuredDeliveryAddress == nil {
                    showAddressSection = true
                }
            }
            Haptics.warning()
            return
        }

        guard isPhoneVerified else {
            verificationError = "Дугаараа баталгаажуулна уу"
            withAnimation(.reflexQuick) {
                showRecipientSection = true
            }
            Haptics.warning()
            return
        }

        saveAndProceed()
    }

    private func handlePhoneChange(_ newPhone: String) {
        verificationError = nil

        let userId = appState.currentUser?.id ?? ""
        if !userId.isEmpty && appState.isCheckoutPhoneTrusted(phone: newPhone, userId: userId) {
            verifiedPhone = newPhone
        } else if verifiedPhone != nil && verifiedPhone != newPhone {
            verifiedPhone = nil
        }

        if otpRequestedPhone != newPhone {
            resetOTPEntry()
        }
    }

    private func sendOTP() {
        guard isCurrentCheckoutCustomer else { return }
        let requestedPhone = phone
        guard requestedPhone.count == 8 else {
            verificationError = "8 оронтой дугаар оруулна уу"
            return
        }

        if hasSentOTP && resendTimer > 0 && otpRequestedPhone == requestedPhone {
            return
        }

        guard !isSendingOTP else { return }

        isSendingOTP = true
        verificationError = nil

        Task {
            do {
                try await AuthService.shared.sendOTP(phone: requestedPhone)
                await MainActor.run {
                    if !isCurrentCheckoutCustomer || phone != requestedPhone {
                        isSendingOTP = false
                        return
                    }
                    isSendingOTP = false
                    hasSentOTP = true
                    otpRequestedPhone = requestedPhone
                    otpCode = ""
                    startResendTimer()
                }
            } catch {
                await MainActor.run {
                    isSendingOTP = false
                    guard isCurrentCheckoutCustomer else { return }
                    verificationError = "Код илгээж чадсангүй"
                }
            }
        }
    }

    private func verifyOTP() {
        guard isCurrentCheckoutCustomer else { return }
        guard phone.count == 8 else {
            verificationError = "Дугаараа шалгана уу"
            return
        }

        guard hasSentOTP, otpRequestedPhone == phone else {
            verificationError = "Дугаараа дахин баталгаажуулна уу"
            return
        }

        guard otpCode.count == 6 else {
            verificationError = "6 оронтой код оруулна уу"
            return
        }

        guard !isVerifyingOTP else { return }

        isVerifyingOTP = true
        verificationError = nil
        let requestedPhone = phone
        let requestedCode = otpCode
        let requestedUserId = checkoutUserId

        Task {
            do {
                let verifiedUserID = try await AuthService.shared.verifyCheckoutOTP(phone: requestedPhone, code: requestedCode)

                let verifiedProfile = AuthService.shared.currentUser.flatMap { $0.id == verifiedUserID ? $0 : nil }
                let resolvedUser = verifiedProfile ?? User(
                    id: verifiedUserID,
                    phone: "+976\(requestedPhone)",
                    email: nil,
                    fullName: nil,
                    role: .customer,
                    createdAt: Date()
                )

                await MainActor.run {
                    isVerifyingOTP = false
                    guard isCurrentCheckoutCustomer, checkoutUserId == requestedUserId,
                          phone == requestedPhone, FirebaseConfig.currentUserId == verifiedUserID else { return }
                    checkoutUserId = resolvedUser.id
                    verifiedPhone = requestedPhone
                    appState.saveCheckoutPhoneVerification(phone: requestedPhone, userId: resolvedUser.id)
                    appState.onUserLogin(user: resolvedUser)
                    resetOTPEntry()
                }
            } catch {
                await MainActor.run {
                    isVerifyingOTP = false
                    guard isCurrentCheckoutCustomer else { return }
                    otpCode = ""
                    verificationError = "Код буруу байна"
                }
            }
        }
    }

    private func startResendTimer() {
        resendTimerTask?.cancel()
        resendTimerTask = nil
        resendAvailableAt = Date().addingTimeInterval(60)
        resumeResendTimer()
    }

    private func resumeResendTimer() {
        guard resendTimerTask == nil, let resendAvailableAt else { return }
        resendTimer = max(0, Int(ceil(resendAvailableAt.timeIntervalSinceNow)))
        guard resendTimer > 0 else { return }

        resendTimerTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { return }
                resendTimer = max(0, Int(ceil(resendAvailableAt.timeIntervalSinceNow)))
                if resendTimer == 0 {
                    resendTimerTask = nil
                    return
                }
            }
        }
    }

    private func resetOTPEntry() {
        hasSentOTP = false
        otpRequestedPhone = nil
        otpCode = ""
        resendTimer = 0
        resendAvailableAt = nil
        resendTimerTask?.cancel()
        resendTimerTask = nil
    }

    private func saveAndProceed() {
        guard isCurrentCheckoutCustomer else { return }
        if deliveryOption == .delivery {
            appState.saveLastCheckoutInfo(
                district: district,
                districtId: districtId,
                khoroo: khoroo,
                horooId: horooId,
                building: building,
                apartment: apartmentDetails
            )
        }
        proceedToPayment()
    }

    private func proceedToPayment() {
        guard isCurrentCheckoutCustomer else { return }
        guard !isCreatingInvoice else { return }
        guard isPhoneVerified else {
            verificationError = "Дугаараа баталгаажуулна уу"
            Haptics.warning()
            return
        }

        guard let customerId = checkoutUserId, !customerId.isEmpty,
              FirebaseConfig.currentUserId == customerId else {
            errorMessage = "Нэвтрэлт хүчингүй байна. Дугаараа дахин баталгаажуулаад үргэлжлүүлнэ үү."
            canRetryPayment = false
            showError = true
            return
        }

        AnalyticsService.trackAddPaymentInfo(paymentMethod: "qpay")

        guard NetworkMonitor.shared.isConnected else {
            errorMessage = "Интернэт холболтгүй байна. Wi-Fi эсвэл мобайл дата асаалттай эсэхээ шалгана уу."
            canRetryPayment = true
            showError = true
            return
        }

        // Never price an unfinished quote as "no coupons".
        guard let couponIds = cartQuote.couponIds(for: quoteKey) else {
            if !isQuotePending { showQuoteError = true }
            return
        }

        isCreatingInvoice = true
        let itemsSnapshot = cartItems
        paymentItems = itemsSnapshot

        Task {
            do {
                let result = try await QPayService.shared.createCheckoutSession(
                    items: itemsSnapshot.checkoutRequestItems,
                    deliveryOption: deliveryOption == .delivery ? "delivery" : "pickup",
                    deliveryAddress: fullAddress,
                    structuredDelivery: structuredDeliveryAddress,
                    notes: deliveryOption == .delivery ? notes.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty : nil,
                    clearCartOnSuccess: buyNowItem == nil,
                    cartItems: buyNowItem == nil ? itemsSnapshot : nil,
                    couponIds: couponIds
                )

                try await MainActor.run {
                    isCreatingInvoice = false
                    guard isCurrentCheckoutCustomer, checkoutUserId == customerId,
                          FirebaseConfig.currentUserId == customerId else { return }
                    switch result {
                    case .paid(let order):
                        try completePaidOrder(order, customerId: customerId, items: itemsSnapshot)
                    case .payment(let session):
                        pendingOrderId = session.orderId
                        paymentAmount = session.total
                        qpayInvoice = session.invoice
                        showQPayPayment = true
                    }
                    if deliveryOption == .delivery {
                        appState.saveLastCheckoutInfo(
                            district: district,
                            districtId: districtId,
                            khoroo: khoroo,
                            horooId: horooId,
                            building: building,
                            apartment: apartmentDetails
                        )
                    }
                }
            } catch let qpayError as QPayError {
                await MainActor.run {
                    isCreatingInvoice = false
                    guard isCurrentCheckoutCustomer, checkoutUserId == customerId else { return }
                    pendingOrderId = nil
                    paymentAmount = 0
                    paymentItems = []

                    // The earlier QPay order was paid after all: show it
                    // instead of an error. The cart stays as it is.
                    if case .earlierOrderPaid(let orderId) = qpayError {
                        appState.showToast(qpayError.errorDescription ?? "", type: .success)
                        appState.pendingOrderNavigation = orderId
                        appState.navigateToOrders = true
                        appState.selectedTab = .profile
                        dismiss()
                        return
                    }
                    showError = true

                    // Analytics: track payment failed
                    AnalyticsService.trackPaymentFailed(
                        orderId: "pending",
                        error: qpayError.errorDescription ?? "QPay error"
                    )

                    switch qpayError {
                    case .notConfigured:
                        errorMessage = "QPay одоогоор ашиглах боломжгүй байна. Түр хүлээгээд дахин оролдоно уу."
                        canRetryPayment = true
                    case .authenticationFailed:
                        errorMessage = "QPay одоогоор ашиглах боломжгүй байна. Түр хүлээгээд дахин оролдоно уу."
                        canRetryPayment = true
                    case .invoiceCreationFailed(let message):
                        errorMessage = message ?? "QPay нэхэмжлэх үүсгэж чадсангүй. Дахин оролдоно уу."
                        canRetryPayment = true
                    case .networkError:
                        errorMessage = "Сүлжээний алдаа. Интернэт холболтоо шалгаад дахин оролдоно уу."
                        canRetryPayment = true
                    case .invalidResponse:
                        errorMessage = "Серверээс буруу хариу ирлээ. Дахин оролдоно уу."
                        canRetryPayment = true
                    case .coupon(let code):
                        // Re-price first so the next Төлөх sends fresh coupons.
                        errorMessage = code.message
                        canRetryPayment = false
                        quoteRetry += 1
                        Task { await CouponService.shared.refresh(force: true) }
                    case .refundPending:
                        errorMessage = qpayError.localizedDescription
                        canRetryPayment = false
                    case .checkoutBusy:
                        errorMessage = qpayError.errorDescription ?? ""
                        canRetryPayment = true
                    default:
                        errorMessage = qpayError.errorDescription ?? "Алдаа гарлаа"
                        canRetryPayment = true
                    }
                }
            } catch {
                await MainActor.run {
                    isCreatingInvoice = false
                    guard isCurrentCheckoutCustomer, checkoutUserId == customerId else { return }
                    pendingOrderId = nil
                    paymentItems = []
                    showError = true
                    errorMessage = "Төлбөрийн систем түр ажиллахгүй байна. Дахин оролдоно уу."
                    canRetryPayment = true
                }
            }
        }
    }

    private func loadGeoMetadata() {
        guard isCurrentCheckoutCustomer, !isLoadingGeo,
              geoMetadata.districts.isEmpty || geoMetadata.horoos.isEmpty else { return }
        isLoadingGeo = true

        Task {
            do {
                let metadata = try await BoxfoxMetadataService.shared.fetchGeoMetadata()
                await MainActor.run {
                    isLoadingGeo = false
                    guard isCurrentCheckoutCustomer,
                          !metadata.districts.isEmpty, !metadata.horoos.isEmpty else { return }
                    geoMetadata = metadata
                    reconcileGeoSelection()
                }
            } catch {
                await MainActor.run {
                    isLoadingGeo = false
                }
            }
        }
    }

    private func reconcileGeoSelection() {
        if let exactDistrictId = districtId,
           let matched = geoMetadata.districts.first(where: { $0.id == exactDistrictId }) {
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

    private func openStoreInGoogleMaps() {
        if let appURL = StorefrontInfo.googleMapsAppURL, UIApplication.shared.canOpenURL(appURL) {
            UIApplication.shared.open(appURL)
            return
        }

        if let webURL = StorefrontInfo.googleMapsWebURL {
            UIApplication.shared.open(webURL)
        }
    }

    private func callStore() {
        guard let url = StorefrontInfo.phoneURL else { return }
        UIApplication.shared.open(url)
    }

    private func applySavedApartment(_ value: String) {
        let segments = value
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

        entrance = ""
        floor = ""
        unit = ""

        for segment in segments {
            let digits = segment.filter(\.isNumber)
            if segment.contains("орц") {
                entrance = digits
            } else if segment.contains("давхар") {
                floor = digits
            } else if segment.contains("тоот") {
                unit = digits
            }
        }

        let digitSegments = segments.map { $0.filter(\.isNumber) }.filter { !$0.isEmpty }
        if entrance.isEmpty, digitSegments.indices.contains(0) {
            entrance = digitSegments[0]
        }
        if floor.isEmpty, digitSegments.indices.contains(1) {
            floor = digitSegments[1]
        }
        if unit.isEmpty, digitSegments.indices.contains(2) {
            unit = digitSegments[2]
        }
    }
}

// MARK: - Order Summary Section
struct OrderSummarySection: View {
    let items: [CartItem]

    var body: some View {
        // Mock .itm rows: flat, hairline-split, 69pt square image.
        VStack(spacing: 0) {
            ForEach(items) { item in
                HStack(spacing: Spacing.md) {
                    ProductImageView(
                        imageURL: item.product.primaryImage?.url,
                        thumbnailURL: item.product.primaryImage?.thumbnailURL
                    )
                    .frame(width: 69, height: 69)
                    .clipped()

                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.product.name)
                            .font(.reflexBody(15, weight: .semibold))
                            .foregroundColor(.textPrimary)
                            .lineLimit(1)

                        Text("\(item.variant.size.rawValue) размер · \(item.quantity)ш")
                            .font(.reflexBody(13))
                            .foregroundColor(.textSecondary)

                        // Preorder items arrive later; the wait shows here.
                        if let preorder = item.product.displayPreorder {
                            Text("Урьдчилсан · \(preorder.etaText)")
                                .font(.reflexBody(13))
                                .foregroundColor(.textSecondary)
                        }
                    }

                    Spacer()

                    Text(item.totalPrice.formattedAsMoney)
                        .font(.reflexBody(15, weight: .semibold))
                        .foregroundColor(.textPrimary)
                }
                .padding(.vertical, 13)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Color.hairline).frame(height: 1)
                }
            }
        }
        .overlay(alignment: .top) {
            Rectangle().fill(Color.hairline).frame(height: 1)
        }
    }
}

// MARK: - Checkout Rows (mock .frow)

// Mock .frow geometry, measured off the locked render (its 1.5 line-height
// pads every line): caps top 20pt under the hairline, value caps at 44pt,
// 78pt row. With SwiftUI's tight line boxes that is 17pt top padding, 9pt
// label→value gap, 19pt bottom padding.
private enum FrowMetrics {
    static let topPadding: CGFloat = 17
    static let labelToValue: CGFloat = 9
    static let bottomPadding: CGFloat = 19
}

private extension Color {
    /// Mock border tone #2A2A2A for inputs/boxes (white at 0.16 over black,
    /// adaptive) — brighter than the #1F1F1F hairline.
    static var borderTone: Color { Color.textPrimary.opacity(0.16) }
}

/// Mock .frow .t: 10px caps, 0.1em tracking, #9A9A9A, regular weight.
private func frowLabel(_ text: String) -> some View {
    Text(text)
        .font(.reflexBody(12))
        .foregroundColor(.textSecondary)
        .tracking(1.2)
}

/// Static mock .frow: caps label over a value, hairline below.
struct CheckoutStaticRow: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: FrowMetrics.labelToValue) {
            frowLabel(label)
            Text(value)
                .font(.reflexBody(16))
                .foregroundColor(.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, FrowMetrics.topPadding)
        .padding(.bottom, FrowMetrics.bottomPadding)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.hairline).frame(height: 1)
        }
    }
}

/// Mock .frow that expands its editor on tap. Incomplete rows carry the
/// red dot; expanded rows show their content below the summary line.
struct CheckoutDisclosureRow<Content: View>: View {
    let label: String
    let value: String
    var incomplete: Bool = false
    @Binding var isExpanded: Bool
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Bare .frow like the mock — no chevron; the red dot is the only
            // trailing mark (incomplete rows), tap still toggles the editor.
            Button {
                withAnimation(.reflexQuick) {
                    isExpanded.toggle()
                }
            } label: {
                VStack(alignment: .leading, spacing: FrowMetrics.labelToValue) {
                    frowLabel(label)

                    HStack(spacing: Spacing.sm) {
                        Text(value)
                            .font(.reflexBody(16))
                            .foregroundColor(.textPrimary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)

                        Spacer()

                        if incomplete {
                            Circle()
                                .fill(Color.brandRed)
                                .frame(width: 8, height: 8)
                        }
                    }
                }
                .padding(.top, FrowMetrics.topPadding)
                .padding(.bottom, FrowMetrics.bottomPadding)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                content
                    .padding(.bottom, Spacing.md)
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.hairline).frame(height: 1)
        }
    }
}

// MARK: - Address Fields (ХАЯГ expansion)
struct AddressFieldsSection: View {
    let districts: [BoxfoxDistrict]
    let availableHoroos: [BoxfoxHoroo]
    let isLoadingGeo: Bool
    @Binding var district: String
    @Binding var districtId: Int?
    @Binding var khoroo: String
    @Binding var horooId: Int?
    @Binding var building: String
    @Binding var entrance: String
    @Binding var floor: String
    @Binding var unit: String
    @Binding var notes: String
    @FocusState.Binding var focusedField: CheckoutField?
    let onSelectDistrict: (BoxfoxDistrict) -> Void
    let onSelectHoroo: (BoxfoxHoroo) -> Void
    @State private var showsDistrictPicker = false
    @State private var showsHorooPicker = false

    var body: some View {
        VStack(spacing: Spacing.sm) {
            if isLoadingGeo {
                CheckoutFieldCard(title: "Байршлын мэдээлэл") {
                    HStack {
                        ProgressView()
                            .tint(.accent)
                        Text("Дүүрэг, хорооны мэдээлэл ачаалж байна")
                            .font(.reflexBody(12))
                            .foregroundColor(.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            CheckoutFieldCard(title: "Дүүрэг") {
                Button {
                    showsDistrictPicker = true
                } label: {
                    CheckoutSelectorField(
                        value: district,
                        placeholder: "Дүүрэг сонгох"
                    )
                }
                .buttonStyle(.plain)
                .sheet(isPresented: $showsDistrictPicker) {
                    CheckoutSelectionSheet(
                        title: "Дүүрэг сонгох",
                        options: districts,
                        selectedName: district,
                        optionName: \.name,
                        onSelect: { item in
                            onSelectDistrict(item)
                            showsDistrictPicker = false
                        }
                    )
                }
            }

            CheckoutFieldCard(title: "Хороо") {
                Button {
                    guard districtId != nil else { return }
                    showsHorooPicker = true
                } label: {
                    CheckoutSelectorField(
                        value: khoroo,
                        placeholder: districtId == nil ? "Эхлээд дүүрэг сонгоно уу" : "Хороо сонгох"
                    )
                }
                .buttonStyle(.plain)
                .disabled(districtId == nil)
                .sheet(isPresented: $showsHorooPicker) {
                    CheckoutSelectionSheet(
                        title: "Хороо сонгох",
                        options: availableHoroos,
                        selectedName: khoroo,
                        optionName: \.name,
                        onSelect: { item in
                            onSelectHoroo(item)
                            showsHorooPicker = false
                        }
                    )
                }
            }

            CheckoutFieldCard(title: "Байр, гудамж") {
                TextField("Жишээ: 3-р хороолол, 24-р байр", text: $building)
                    .textFieldStyle(.plain)
                    .font(.reflexBody(16))
                    .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                    .focused($focusedField, equals: .building)
            }

            HStack(alignment: .top, spacing: Spacing.sm) {
                CompactCheckoutFieldCard(title: "Орц") {
                    TextField("2", text: $entrance)
                        .textFieldStyle(.plain)
                        .font(.reflexBody(16))
                        .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                        .keyboardType(.numberPad)
                        .focused($focusedField, equals: .entrance)
                }

                CompactCheckoutFieldCard(title: "Давхар") {
                    TextField("5", text: $floor)
                        .textFieldStyle(.plain)
                        .font(.reflexBody(16))
                        .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                        .keyboardType(.numberPad)
                        .focused($focusedField, equals: .floor)
                }

                CompactCheckoutFieldCard(title: "Тоот") {
                    TextField("18", text: $unit)
                        .textFieldStyle(.plain)
                        .font(.reflexBody(16))
                        .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                        .keyboardType(.numberPad)
                        .focused($focusedField, equals: .unit)
                }
            }

            CheckoutFieldCard(title: "Нэмэлт тэмдэглэл") {
                TextField("Жишээ: жижүүр дээр үлдээнэ үү", text: $notes)
                    .textFieldStyle(.plain)
                    .font(.reflexBody(16))
                    .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                    .focused($focusedField, equals: .notes)
            }
        }
    }
}

// MARK: - Phone Verification (ХҮЛЭЭН АВАГЧ expansion)
struct PhoneVerifySection: View {
    @Binding var phone: String
    @Binding var otpCode: String
    @FocusState.Binding var focusedField: CheckoutField?
    let isPhoneVerified: Bool
    let hasSentOTP: Bool
    let isSendingOTP: Bool
    let isVerifyingOTP: Bool
    let resendTimer: Int
    let verificationError: String?
    let onPhoneChanged: (String) -> Void
    let onSendOTP: () -> Void
    let onVerifyOTP: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack(spacing: 0) {
                Text("+976")
                    .font(.reflexBody(16))
                    .foregroundColor(.textSecondary)
                    .padding(.leading, Spacing.md)

                TextField("Утасны дугаар", text: $phone)
                    .font(.reflexBody(16))
                    .keyboardType(.phonePad)
                    .frame(minWidth: 80)
                    .padding(.leading, Spacing.sm)
                    .padding(.vertical, Spacing.md)
                    .focused($focusedField, equals: .phone)
                    .onChange(of: phone) { _, newValue in
                        let filtered = String(newValue.filter { $0.isNumber }.prefix(8))
                        if filtered != phone {
                            phone = filtered
                        }
                        onPhoneChanged(filtered)
                    }

                if isPhoneVerified {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 14))
                        .foregroundColor(.green)
                        .padding(.trailing, Spacing.md)
                }
            }
            .background(Rectangle().stroke(Color.borderTone, lineWidth: 1))
            .frame(minHeight: 54)

            if !isPhoneVerified && phone.count == 8 && !hasSentOTP {
                Button(action: onSendOTP) {
                    if isSendingOTP {
                        ProgressView()
                            .tint(.accent)
                    } else {
                        Text("Баталгаажуулах")
                            .font(.reflexBody(12, weight: .semibold))
                            .foregroundColor(.accent)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .trailing)
                .disabled(isSendingOTP || isVerifyingOTP)
            }

            if hasSentOTP && !isPhoneVerified {
                HStack(spacing: Spacing.sm) {
                    TextField("Код", text: $otpCode)
                        .font(.reflexBody(16))
                        .keyboardType(.numberPad)
                        .padding(.horizontal, Spacing.md)
                        .padding(.vertical, Spacing.sm)
                        .focused($focusedField, equals: .otp)
                        .onChange(of: otpCode) { _, newValue in
                            let filtered = String(newValue.filter { $0.isNumber }.prefix(6))
                            if filtered != otpCode {
                                otpCode = filtered
                            }
                        }

                    Button(action: onVerifyOTP) {
                        if isVerifyingOTP {
                            ProgressView()
                                .tint(.accent)
                        } else {
                            Text("Батлах")
                                .font(.reflexBody(12, weight: .semibold))
                                .foregroundColor(.accent)
                        }
                    }
                    .padding(.trailing, Spacing.md)
                    .disabled(otpCode.count != 6 || isVerifyingOTP)
                }
                .background(Rectangle().stroke(Color.borderTone, lineWidth: 1))
                .frame(minHeight: 54)

                if resendTimer > 0 {
                    Text("Дахин \(resendTimer)с")
                        .font(.reflexBody(12))
                        .foregroundColor(.textSecondary)
                } else {
                    Button(action: onSendOTP) {
                        Text("Дахин илгээх")
                            .font(.reflexBody(12, weight: .medium))
                            .foregroundColor(.accent)
                    }
                    .disabled(isSendingOTP || isVerifyingOTP)
                }
            }

            if let verificationError, !verificationError.isEmpty {
                Text(verificationError)
                    .font(.reflexBody(12))
                    .foregroundColor(.destructive)
            }
        }
    }
}

struct CheckoutSelectorField: View {
    let value: String
    let placeholder: String

    var body: some View {
        HStack {
            Text(value.isEmpty ? placeholder : value)
                .font(.reflexBody(16))
                .foregroundColor(value.isEmpty ? .textSecondary : .textPrimary)
                .multilineTextAlignment(.leading)
            Spacer()
            Image(systemName: "chevron.down")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.textSecondary)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }
}

// Mock .frow made editable: tiny caps label over the field, hairline below,
// no card chrome.
struct CheckoutFieldCard<Content: View>: View {
    let title: String
    let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            frowLabel(title.uppercased())

            content
        }
        .padding(.vertical, Spacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.hairline).frame(height: 1)
        }
        .contentShape(Rectangle())
    }
}

struct CompactCheckoutFieldCard<Content: View>: View {
    let title: String
    let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            frowLabel(title.uppercased())
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            content
        }
        .padding(.vertical, Spacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.hairline).frame(height: 1)
        }
        .contentShape(Rectangle())
    }
}

struct PickupStoreCard: View {
    let onOpenGoogleMaps: () -> Void
    let onCallStore: () -> Void

    var body: some View {
        // Flat .frow rows for the store details, sharp buttons, no card.
        VStack(alignment: .leading, spacing: 0) {
            PickupInfoRow(title: "ХАЯГ", value: StorefrontInfo.address)
            PickupInfoRow(title: "АЖЛЫН ЦАГ", value: StorefrontInfo.businessHours)
            PickupInfoRow(title: "УТАС", value: StorefrontInfo.phone)

            HStack(spacing: Spacing.sm) {
                Button(action: onOpenGoogleMaps) {
                    Text("Google Maps")
                        .font(.reflexBody(13, weight: .semibold))
                        .foregroundColor(.onAccent)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Rectangle().fill(Color.accent))
                }

                Button(action: onCallStore) {
                    Text("Залгах")
                        .font(.reflexBody(13, weight: .semibold))
                        .foregroundColor(.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Rectangle().stroke(Color.borderTone, lineWidth: 1))
                }
            }
            .padding(.top, Spacing.md)
        }
    }
}

struct PickupInfoRow: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            frowLabel(title)

            Text(value)
                .font(.reflexBody(16))
                .foregroundColor(.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Spacing.sm)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.hairline).frame(height: 1)
        }
    }
}

private struct CheckoutSelectionSheet<Option: Identifiable>: View {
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

extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}

// MARK: - Payment Summary Section
struct PaymentSummarySection: View {
    let subtotal: Decimal
    let deliveryFee: Decimal
    let total: Decimal
    /// Coupon quote; adds the red Купон line when it saves money.
    var quote: OrderQuote? = nil

    var body: some View {
        // Mock .tot: flat totals over a hairline, bold Нийт line. Same
        // render-matched metrics as the cart .tot (20pt in, 10pt pitch).
        VStack(spacing: 10) {
            SummaryRow(label: "Барааны дүн", value: subtotal.formattedAsMoney)
            SummaryRow(label: "Хүргэлт", value: deliveryFee.formattedAsMoney)
            if let quote {
                CouponSavingsRow(quote: quote)
            }
            SummaryRow(label: "Нийт", value: total.formattedAsMoney, isBold: true)
                .padding(.top, 6)
        }
        .padding(.top, 20)
        .padding(.bottom, 15)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.hairline).frame(height: 1)
        }
    }
}

// MARK: - Summary Row
struct SummaryRow: View {
    let label: String
    let value: String
    var isBold: Bool = false

    var body: some View {
        HStack {
            Text(label)
                .font(.reflexBody(isBold ? 17 : 15, weight: isBold ? .bold : .regular))
                .foregroundColor(isBold ? .textPrimary : .textSecondary)
            Spacer()
            Text(value)
                .font(.reflexBody(isBold ? 17 : 15, weight: isBold ? .bold : .regular))
                .foregroundColor(isBold ? .textPrimary : .textSecondary)
        }
    }
}

// MARK: - Place Order Button
struct PlaceOrderButton: View {
    let isEnabled: Bool
    var isLoading: Bool = false
    let action: () -> Void

    var body: some View {
        // Mock .cta: sharp white bar, sentence case. The render draws it
        // 17pt REGULAR in a 58pt bar (the CSS "600 13.5px" shorthand is
        // invalid and falls back to the 14px body face) — render is locked.
        Button(action: action) {
            HStack(spacing: Spacing.sm) {
                if isLoading {
                    ProgressView()
                        .tint(.onAccent)
                }

                Text(isLoading ? "Боловсруулж байна..." : "Төлөх")
                    .font(.reflexBody(17))
                    .foregroundColor(isEnabled ? .onAccent : .textSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 19)
            .background(Rectangle().fill(isEnabled ? Color.accent : Color.surface))
        }
        .disabled(!isEnabled)
    }
}
