import SwiftUI
import UIKit
import REFLEXCore

struct QPayPaymentView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase

    let amount: Decimal
    let invoice: QPayInvoice
    let cartItems: [CartItem]
    let pendingOrderId: String
    let customerId: String
    let deliveryAddress: String
    let phone: String
    let deliveryOption: DeliveryOption
    let onPaymentComplete: (Order) -> Void

    @State private var isPolling = false
    @State private var pollingTask: Task<Void, Never>?
    @State private var showError = false
    @State private var errorMessage = ""
    @State private var canRetry = false
    @State private var timeRemaining: TimeInterval = 0
    @State private var timerTask: Task<Void, Never>?
    @State private var foregroundCheckTask: Task<Void, Never>?
    @State private var networkErrorCount = 0
    @State private var paymentSuccess = false
    @State private var retryOrderFinalization = false
    @State private var retryCancellation = false
    @State private var isHandlingPaymentSuccess = false
    @State private var isFinalizingOrder = false
    @State private var hasCompletedPayment = false
    @State private var isCancellingPayment = false
    @State private var isVisible = false

    // Animation states
    @State private var appeared = false

    private var paymentDeadline: Date {
        invoice.expiresAt
    }

    private var isCurrentCustomer: Bool {
        appState.currentUser?.id == customerId && FirebaseConfig.currentUserId == customerId
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.backgroundPrimary
                    .ignoresSafeArea()

                if !isCurrentCustomer {
                    Color.clear
                } else if paymentSuccess {
                    ScrollView {
                        PaymentSuccessView()
                            .frame(maxWidth: 560)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, Spacing.lg)
                    }
                } else {
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: Spacing.lg) {
                            // Amount Display with Compact Timer - ON TOP
                            AmountDisplayCard(amount: amount, timeRemaining: $timeRemaining)
                                .opacity(appeared ? 1 : 0)
                                .offset(y: appeared ? 0 : 20)

                            if !invoice.qrImage.isEmpty || !invoice.qrText.isEmpty {
                                QRCodeCard(invoice: invoice)
                                    .opacity(appeared ? 1 : 0)
                            }

                            // Bank Buttons
                            BankButtonsGrid(banks: invoice.urls)
                                .opacity(appeared ? 1 : 0)

                            // Polling Status
                            if isPolling {
                                PaymentPollingView()
                            }

                            CancelTextButton {
                                cancelPayment()
                            }
                            .disabled(isCancellingPayment || isHandlingPaymentSuccess)
                        }
                        .padding(.horizontal, Spacing.screenPadding)
                        .padding(.top, Spacing.lg)
                        .padding(.bottom, Spacing.md)
                        .frame(maxWidth: 560)
                        .frame(maxWidth: .infinity)
                    }
                    .contentShape(Rectangle())
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .preferredColorScheme(.dark)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("ТӨЛБӨР")
                        .font(.reflexBody(14, weight: .semibold))
                        .tracking(3)
                        .foregroundColor(.textPrimary)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        cancelPayment()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(.textSecondary)
                    }
                    .disabled(isCancellingPayment || isHandlingPaymentSuccess)
                }
            }
            .onAppear {
                isVisible = true
                guard isCurrentCustomer else {
                    dismiss()
                    return
                }
                timeRemaining = max(0, paymentDeadline.timeIntervalSinceNow)
                // Reappearance resumes observation, never order finalization or cancellation.
                guard !paymentSuccess, !isHandlingPaymentSuccess,
                      !isCancellingPayment, !retryCancellation, !showError else { return }

                if !appeared {
                    AnalyticsService.trackScreen("QPay Payment")
                    withAnimation(.reflexSpring.delay(0.1)) {
                        appeared = true
                    }
                }

                if !NetworkMonitor.shared.isConnected {
                    errorMessage = "Интернэт холболтгүй байна. Холболтоо шалгаад дахин оролдоно уу."
                    canRetry = true
                    showError = true
                    return
                }

                startPolling()
                startTimer()
            }
            .onDisappear {
                isVisible = false
                stopPolling()
                stopTimer()
                foregroundCheckTask?.cancel()
                foregroundCheckTask = nil
            }
            .onChange(of: appState.currentUser?.id) { _, _ in
                guard !isCurrentCustomer else { return }
                stopPolling()
                stopTimer()
                foregroundCheckTask?.cancel()
                foregroundCheckTask = nil
                dismiss()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    triggerForegroundPaymentCheck()
                }
            }
            .alert("Төлбөр", isPresented: $showError) {
                if canRetry {
                    Button("Дахин оролдох") {
                        showError = false
                        if retryCancellation {
                            cancelPayment()
                        } else if retryOrderFinalization {
                            retryOrderCreation()
                        } else {
                            networkErrorCount = 0
                            startPolling()
                            startTimer()
                        }
                    }
                    Button("Болих", role: .cancel) {
                        showError = false
                        if retryCancellation {
                            retryCancellation = false
                            startPolling()
                            startTimer()
                        } else {
                            dismiss()
                        }
                    }
                } else {
                    Button("OK") {
                        dismiss()
                    }
                }
            } message: {
                Text(errorMessage)
            }
        }
    }

    // MARK: - Timer

    private func startTimer() {
        guard isVisible, isCurrentCustomer, !paymentSuccess,
              !isHandlingPaymentSuccess, !isCancellingPayment, timerTask == nil else { return }
        timerTask = Task { @MainActor in
            defer {
                if !Task.isCancelled { timerTask = nil }
            }
            while !Task.isCancelled {
                guard isCurrentCustomer else { return }
                let remaining = max(0, paymentDeadline.timeIntervalSinceNow)
                timeRemaining = remaining

                if remaining <= 0 {
                    showError = true
                    errorMessage = "Төлбөрийн хугацаа дууссан. Дахин оролдоно уу."
                    canRetry = false
                    // Analytics: track payment timeout
                    AnalyticsService.trackPaymentTimeout(orderId: invoice.invoiceId)
                    stopPolling()
                    break
                }

                // Haptic feedback at low time
                if timeRemaining == 30 {
                    UINotificationFeedbackGenerator().notificationOccurred(.warning)
                }

                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    private func stopTimer() {
        timerTask?.cancel()
        timerTask = nil
    }

    // MARK: - Polling

    private func startPolling() {
        guard isVisible, isCurrentCustomer, !paymentSuccess,
              !isHandlingPaymentSuccess, !isCancellingPayment, pollingTask == nil else { return }
        isPolling = true

        pollingTask = Task { @MainActor in
            defer {
                if !Task.isCancelled {
                    pollingTask = nil
                    isPolling = false
                }
            }
            guard !Task.isCancelled, isVisible, isCurrentCustomer else { return }
            for await result in QPayService.shared.pollCheckoutStatus(orderId: pendingOrderId, expiresAt: paymentDeadline) {
                guard !Task.isCancelled, isVisible, isCurrentCustomer,
                      !isHandlingPaymentSuccess, !isCancellingPayment else { return }

                switch result {
                case .success(let status):
                    if status.isPaid {
                        await handlePaymentSuccess()
                        return
                    }
                    networkErrorCount = 0

                case .failure(let error):
                    if case .authenticationFailed = error {
                        stopTimer()
                        errorMessage = "QPay системтэй холбогдож чадсангүй. Дахин оролдоно уу."
                        canRetry = true
                        showError = true
                        return
                    }
                    if case .paymentTimeout = error {
                        stopTimer()
                        showError = true
                        errorMessage = "Төлбөрийн хугацаа дууссан. Дахин захиалга үүсгэнэ үү."
                        canRetry = false
                        isPolling = false
                        return
                    }

                    networkErrorCount += 1

                    if networkErrorCount >= 5 {
                        stopPolling()
                        stopTimer()

                        if case .networkError = error {
                            errorMessage = "Интернэт холболт тасарсан байна. Холболтоо шалгаад дахин оролдоно уу."
                        } else {
                            errorMessage = "Төлбөр шалгахад алдаа гарлаа. Дахин оролдоно уу."
                        }
                        canRetry = true
                        showError = true
                        isPolling = false
                        return
                    }
                }
            }
        }
    }

    private func stopPolling() {
        pollingTask?.cancel()
        pollingTask = nil
        isPolling = false
    }

    @MainActor
    private func handlePaymentSuccess() async {
        guard isCurrentCustomer, !isHandlingPaymentSuccess, !isCancellingPayment else { return }
        isHandlingPaymentSuccess = true

        // Either observer may report payment. Let its order fetch finish
        // through reappearance instead of cancelling it with the observers.
        pollingTask = nil
        foregroundCheckTask = nil
        isPolling = false
        stopTimer()

        // Show success animation
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation(.reflexSpring) {
            paymentSuccess = true
        }

        // Wait for animation
        try? await Task.sleep(nanoseconds: 350_000_000)

        await finalizePaymentCompletion()
    }

    @MainActor
    private func retryOrderCreation() {
        guard isCurrentCustomer, !isFinalizingOrder, !hasCompletedPayment else { return }
        AnalyticsService.trackOrderFinalizeRetry(
            orderId: pendingOrderId,
            invoiceId: invoice.invoiceId
        )
        retryOrderFinalization = true
        showError = false
        Task { @MainActor in
            await finalizePaymentCompletion()
        }
    }

    @MainActor
    private func finalizePaymentCompletion() async {
        guard isCurrentCustomer, !isFinalizingOrder, !hasCompletedPayment else { return }
        isFinalizingOrder = true
        defer { isFinalizingOrder = false }
        AnalyticsService.trackOrderFinalizeStarted(
            orderId: pendingOrderId,
            invoiceId: invoice.invoiceId,
            hasUserId: !(FirebaseConfig.currentUserId?.isEmpty ?? true),
            itemCount: cartItems.count,
            total: amount,
            deliveryOption: deliveryOption == .delivery ? "delivery" : "pickup"
        )

        do {
            let order = try await QPayService.shared.getCheckoutOrder(orderId: pendingOrderId)
            guard isCurrentCustomer else { return }
            guard order.paymentStatus == .paid else {
                throw QPayError.paymentCheckFailed
            }
            try QPayService.shared.completeCheckout(order: order, customerId: customerId) { cartUpdate in
                try appState.reconcileCart(orderId: order.id, customerId: customerId, after: cartUpdate)
                hasCompletedPayment = true

                AnalyticsService.trackOrderFinalizeSuccess(
                    orderId: pendingOrderId,
                    invoiceId: invoice.invoiceId
                )
                AnalyticsService.trackPurchase(
                    orderId: pendingOrderId,
                    total: amount,
                    items: cartItems
                )

                retryOrderFinalization = false
                onPaymentComplete(order)
            }
            dismiss()
        } catch {
            guard isCurrentCustomer else { return }
            retryOrderFinalization = true
            canRetry = true
            errorMessage = "Төлбөр баталгаажсан ч захиалгын мэдээлэл ачаалсангүй. Дахин оролдоно уу."
            showError = true
            return
        }
    }

    private func triggerForegroundPaymentCheck() {
        guard isVisible, isCurrentCustomer else { return }
        guard scenePhase == .active else { return }
        guard isPolling else { return }
        guard !paymentSuccess else { return }
        guard !isHandlingPaymentSuccess else { return }
        guard !isCancellingPayment else { return }
        guard foregroundCheckTask == nil else { return }

        foregroundCheckTask = Task { @MainActor in
            defer {
                if !Task.isCancelled { foregroundCheckTask = nil }
            }

            guard !Task.isCancelled, isVisible, isCurrentCustomer else { return }
            do {
                let status = try await QPayService.shared.getCheckoutStatus(orderId: pendingOrderId)
                guard !Task.isCancelled, isVisible, isCurrentCustomer else { return }
                if status.isPaid {
                    await handlePaymentSuccess()
                }
            } catch {
                // Background polling already handles retries and timeout UX.
            }
        }
    }

    private func cancelPayment() {
        guard isCurrentCustomer, !isHandlingPaymentSuccess, !isCancellingPayment else { return }
        isCancellingPayment = true
        stopPolling()
        stopTimer()
        foregroundCheckTask?.cancel()
        foregroundCheckTask = nil
        Task { @MainActor in
            defer { isCancellingPayment = false }
            guard isCurrentCustomer else { return }
            do {
                try await QPayService.shared.cancelCheckout(orderId: pendingOrderId)
                guard isCurrentCustomer else { return }
                AnalyticsService.trackCheckoutAbandoned(
                    step: "payment",
                    items: cartItems,
                    totalValue: amount
                )
                retryCancellation = false
                stopPolling()
                stopTimer()
                dismiss()
            } catch {
                guard isCurrentCustomer else { return }
                retryCancellation = true
                canRetry = true
                errorMessage = "Төлбөрийн нэхэмжлэл цуцлагдсангүй. Интернэтээ шалгаад дахин оролдоно уу."
                showError = true
            }
        }
    }
}

// MARK: - Amount Display Card with Compact Timer

struct AmountDisplayCard: View {
    let amount: Decimal
    @Binding var timeRemaining: TimeInterval
    @State private var appeared = false

    private var formattedAmount: String {
        amount.formattedAsMoneyPrefix
    }

    private var formattedTime: String {
        let minutes = Int(timeRemaining) / 60
        let seconds = Int(timeRemaining) % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }

    private var timerColor: Color {
        if timeRemaining > 300 { // > 5 min
            return .textPrimary.opacity(0.7)
        } else if timeRemaining > 120 { // > 2 min
            return .yellow
        } else {
            return .textPrimary
        }
    }

    var body: some View {
        VStack(spacing: Spacing.sm) {
            Text(formattedAmount)
                .font(.system(size: 36, weight: .bold))
                .foregroundColor(.textPrimary)

            // Compact timer badge
            HStack(spacing: 6) {
                Image(systemName: "clock")
                    .font(.system(size: 12, weight: .medium))
                Text("\(formattedTime) үлдсэн")
                    .font(.reflexBody(12, weight: .medium))
            }
            .foregroundColor(timerColor)
            .padding(.horizontal, Spacing.sm)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(Color.textPrimary.opacity(0.15))
            )
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.lg)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.large)
                .fill(Color.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: CornerRadius.large)
                        .stroke(Color.hairline, lineWidth: 1)
                )
        )
        .scaleEffect(appeared ? 1 : 0.95)
        .onAppear {
            withAnimation(.reflexSpring.delay(0.3)) {
                appeared = true
            }
        }
    }
}

// MARK: - Bank Buttons Grid

struct BankButtonsGrid: View {
    let banks: [QPayDeepLink]

    private let columns = [
        GridItem(.adaptive(minimum: 88), spacing: Spacing.sm)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Text("БАНКНЫ АПП-ААР ТӨЛӨХ")
                .font(.reflexBody(11, weight: .medium))
                .foregroundColor(.textSecondary)
                .tracking(2)

            LazyVGrid(columns: columns, spacing: Spacing.sm) {
                ForEach(Array(banks.enumerated()), id: \.element.id) { index, bank in
                    BankButtonCard(bank: bank, index: index)
                }
            }
        }
    }
}

struct QRCodeCard: View {
    let invoice: QPayInvoice
    @State private var copied = false

    private var qrImage: UIImage? {
        guard !invoice.qrImage.isEmpty else { return nil }
        let rawValue: String
        if let commaIndex = invoice.qrImage.firstIndex(of: ",") {
            rawValue = String(invoice.qrImage[invoice.qrImage.index(after: commaIndex)...])
        } else {
            rawValue = invoice.qrImage
        }
        guard let data = Data(base64Encoded: rawValue, options: [.ignoreUnknownCharacters]) else {
            return nil
        }
        return UIImage(data: data)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Text("QPAY QR")
                .font(.reflexBody(11, weight: .medium))
                .foregroundColor(.textSecondary)
                .tracking(2)

            VStack(spacing: Spacing.md) {
                if let qrImage {
                    Image(uiImage: qrImage)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 220)
                }

                Text("Хэрэв банкны апп нээгдэхгүй бол энэ QR кодоор төлнө үү.")
                    .font(.reflexBody(13))
                    .foregroundColor(.textSecondary)
                    .multilineTextAlignment(.center)

                Button {
                    UIPasteboard.general.string = invoice.qrText
                    copied = true
                } label: {
                    Text(copied ? "QPay код хуулсан" : "QPay код хуулах")
                        .font(.reflexBody(13, weight: .medium))
                        .foregroundColor(.textPrimary)
                        .padding(.horizontal, Spacing.md)
                        .padding(.vertical, Spacing.sm)
                        .background(
                            Capsule()
                                .fill(Color.backgroundPrimary)
                        )
                }
                .disabled(invoice.qrText.isEmpty)
            }
            .frame(maxWidth: .infinity)
            .padding(Spacing.lg)
            .background(
                RoundedRectangle(cornerRadius: CornerRadius.large)
                    .fill(Color.backgroundSecondary)
            )
        }
    }
}

// Custom button style that doesn't block scroll gestures
struct BankButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1.0)
            .animation(.easeInOut(duration: 0.1), value: configuration.isPressed)
    }
}

struct BankButtonCard: View {
    let bank: QPayDeepLink
    let index: Int
    @State private var appeared = false
    @State private var showAppNotInstalled = false

    // Local bank logo file names (bundled in app for 100% reliability)
    private static let bankLocalLogos: [String: String] = [
        "Khan bank": "khanbank",
        "Social Pay": "socialpay",
        "Trade and Development bank": "tdbbank",
        "State bank 3.0": "statebank",
        "Xac bank": "xacbank",
        "M bank": "mbank",
        "Bogd bank": "bogdbank",
        "Capitron bank": "capitronbank",
        "Chinggis khaan bank": "ckbank",
        "Most money": "most",
        "National investment bank": "nibank",
        "Trans bank": "transbank",
        "Monpay": "monpay",
        "Hipay": "hipay",
        "qPay wallet": "qpaywallet",
        "Ard App": "ardapp",
        "Toki App": "toki",
        "Arig bank": "arig",
        "Happy Pay": "tdbwallet"
    ]

    // Get local logo image name for this bank
    private var localLogoName: String? {
        Self.bankLocalLogos[bank.name]
    }

    // Fallback colors for when logo fails to load
    private static let bankColors: [String: Color] = [
        "Khan bank": Color(red: 0.0, green: 0.4, blue: 0.8),
        "Golomt bank": Color(red: 0.9, green: 0.1, blue: 0.1),
        "TDB": Color(red: 0.0, green: 0.5, blue: 0.4),
        "State bank": Color(red: 0.2, green: 0.4, blue: 0.7),
        "State bank 2.0": Color(red: 0.2, green: 0.4, blue: 0.7),
        "XacBank": Color(red: 0.95, green: 0.6, blue: 0.0),
        "M bank": Color(red: 0.6, green: 0.0, blue: 0.6),
        "Bogd bank": Color(red: 0.0, green: 0.6, blue: 0.3),
        "Capitron bank": Color(red: 0.1, green: 0.3, blue: 0.6),
        "Chinggis khaan bank": Color(red: 0.8, green: 0.6, blue: 0.0),
        "Most money": Color(red: 0.0, green: 0.7, blue: 0.4),
        "Social Pay": Color(red: 0.2, green: 0.5, blue: 0.9),
        "Pocket": Color(red: 0.9, green: 0.3, blue: 0.3),
        "Hi-Pay": Color(red: 0.4, green: 0.2, blue: 0.8),
        "QPay wallet": Color(red: 0.2, green: 0.6, blue: 0.9)
    ]

    // Fallback abbreviations
    private static let bankAbbreviations: [String: String] = [
        "Khan bank": "KB",
        "Golomt bank": "GB",
        "TDB": "TDB",
        "State bank": "SB",
        "State bank 2.0": "SB",
        "XacBank": "XB",
        "M bank": "MB",
        "Bogd bank": "BB",
        "Capitron bank": "CB",
        "Chinggis khaan bank": "CK",
        "Most money": "MM",
        "Social Pay": "SP",
        "Pocket": "PK",
        "Hi-Pay": "HP",
        "QPay wallet": "QP"
    ]

    private var bankColor: Color {
        Self.bankColors[bank.name] ?? .reflexRed
    }

    private var bankAbbrev: String {
        Self.bankAbbreviations[bank.name] ?? String(bank.name.prefix(2)).uppercased()
    }

    // App Store IDs for Mongolian bank apps (verified January 2026)
    // Names must match QPay response exactly
    private static let bankAppStoreIds: [String: String] = [
        "Khan bank": "1555908766",
        "Social Pay": "1152919460",
        "Trade and Development bank": "1458831706",
        "State bank 3.0": "6469474361",
        "Xac bank": "1534265552",
        "M bank": "1455928972",
        "Bogd bank": "1475442374",
        "Capitron bank": "1312706504",
        "Chinggis khaan bank": "1180620714",
        "Most money": "487144325",
        "National investment bank": "6480429353",
        "Trans bank": "1604334470",
        "Ard App": "1369846744",
        "Toki App": "1504679492",
        "Arig bank": "6444022675",
        "Monpay": "978594162",
        "Hipay": "1530550896",
        "Happy Pay": "6701997861",
        "qPay wallet": "1501873159"
    ]

    private func openBankApp() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()

        guard !bank.link.isEmpty else {
            showAppNotInstalled = true
            return
        }

        guard let url = URL(string: bank.link) else {
            showAppNotInstalled = true
            return
        }

        UIApplication.shared.open(url, options: [:]) { success in
            if !success {
                DispatchQueue.main.async {
                    self.showAppNotInstalled = true
                }
            }
        }
    }

    private func openAppStore() {
        // Try direct App Store ID first
        if let appStoreId = Self.bankAppStoreIds[bank.name],
           let url = URL(string: "https://apps.apple.com/app/id\(appStoreId)") {
            UIApplication.shared.open(url)
        } else {
            // Fallback: search App Store by bank name (future-proof)
            let searchQuery = bank.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? bank.name
            if let searchURL = URL(string: "https://apps.apple.com/search?term=\(searchQuery)") {
                UIApplication.shared.open(searchURL)
            }
        }
    }

    // Fallback view when logo is unavailable
    @ViewBuilder
    private var fallbackLogo: some View {
        Circle()
            .fill(bankColor)
            .frame(width: 56, height: 56)
            .overlay(
                Text(bankAbbrev)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.white)
            )
    }

    var body: some View {
        Button(action: openBankApp) {
            VStack(spacing: Spacing.xs) {
                // Bank logo - prioritize local bundled image for reliability
                if let localName = localLogoName {
                    // Use local bundled logo (always loads instantly)
                    Image(localName)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                } else if let logoURL = bank.logo, let url = URL(string: logoURL) {
                    // Fallback to QPay URL for banks not in local bundle
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .empty:
                            // Loading placeholder
                            Circle()
                                .fill(Color.backgroundSecondary)
                                .frame(width: 56, height: 56)
                                .overlay(
                                    ProgressView()
                                        .scaleEffect(0.8)
                                )
                        case .success(let image):
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 56, height: 56)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        case .failure:
                            // Show fallback on error
                            fallbackLogo
                        @unknown default:
                            fallbackLogo
                        }
                    }
                } else {
                    // No logo available - use colored circle fallback
                    fallbackLogo
                }

                Text(bank.name)
                    .font(.reflexBody(11, weight: .medium))
                    .foregroundColor(.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 100)
            .padding(.vertical, Spacing.xs)
            .padding(.horizontal, Spacing.xxs)
            .background(
                RoundedRectangle(cornerRadius: CornerRadius.medium)
                    .fill(Color.backgroundSecondary)
                    .shadow(color: .black.opacity(0.04), radius: 4, y: 2)
            )
        }
        .buttonStyle(BankButtonStyle())
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : 10)
        .onAppear {
            withAnimation(.reflexSpring.delay(Double(index) * 0.05)) {
                appeared = true
            }
        }
        .alert("\(bank.name) апп", isPresented: $showAppNotInstalled) {
            Button("App Store-оос татах") {
                openAppStore()
            }
            Button("Болих", role: .cancel) { }
        } message: {
            Text("\(bank.name) апп суугдаагүй байна. Төлбөр хийхийн тулд уг банкны аппыг татаж суулгана уу.")
        }
    }
}

// MARK: - Payment Polling View

struct PaymentPollingView: View {
    var body: some View {
        Text("Төлбөр хүлээж байна...")
            .font(.reflexBody(14))
            .foregroundColor(.textSecondary)
            .padding(.vertical, Spacing.md)
    }
}

// MARK: - Payment Success View

struct PaymentSuccessView: View {
    @State private var showCheckmark = false
    @State private var showText = false

    var body: some View {
        VStack(spacing: Spacing.xl) {
            ZStack {
                Circle()
                    .fill(Color.green.opacity(0.1))
                    .frame(width: 140, height: 140)
                    .scaleEffect(showCheckmark ? 1 : 0)

                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 80))
                    .foregroundColor(.green)
                    .scaleEffect(showCheckmark ? 1 : 0)
            }
            .animation(.spring(response: 0.5, dampingFraction: 0.6), value: showCheckmark)

            VStack(spacing: Spacing.sm) {
                Text("Төлбөр амжилттай!")
                    .font(.reflexDisplay(28, weight: .bold))
                    .foregroundColor(.textPrimary)

                Text("Захиалга үүсгэж байна...")
                    .font(.reflexBody(14))
                    .foregroundColor(.textSecondary)
            }
            .opacity(showText ? 1 : 0)
            .offset(y: showText ? 0 : 20)
            .animation(.easeOut(duration: 0.4).delay(0.3), value: showText)
        }
        .onAppear {
            showCheckmark = true
            showText = true
        }
    }
}

// MARK: - Cancel Text Button

struct CancelTextButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("Цуцлах")
                .font(.reflexBody(14))
                .foregroundColor(.textSecondary)
                .padding(.vertical, Spacing.md)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, Spacing.screenPadding)
        .padding(.bottom, Spacing.md)
        .background(Color.backgroundPrimary)
    }
}
