import SwiftUI
import Observation
import REFLEXCore

@MainActor
@Observable
final class SendNotificationStore {
    private let operationsService: AdminOperationsServicing

    var input = AdminNotificationSendInput()
    var payloadText = ""
    var isSending = false
    var errorMessage: String?
    var lastResult: AdminNotificationSendResult?

    init(operationsService: AdminOperationsServicing? = nil) {
        self.operationsService = operationsService ?? LiveAdminOperationsService()
    }

    @discardableResult
    func send() async -> Bool {
        isSending = true
        errorMessage = nil
        lastResult = nil
        defer { isSending = false }

        do {
            input.payload = parsePayload(from: payloadText)
            lastResult = try await operationsService.sendNotification(input)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    private func parsePayload(from text: String) -> [String: String] {
        text
            .split(separator: "\n")
            .reduce(into: [String: String]()) { result, line in
                let parts = line.split(separator: "=", maxSplits: 1).map(String.init)
                guard parts.count == 2 else { return }
                let key = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                let value = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                guard !key.isEmpty else { return }
                result[key] = value
            }
    }
}

struct AdminSendNotificationView: View {
    @Environment(AdminAppState.self) private var appState
    @State private var store = SendNotificationStore()

    var body: some View {
        @Bindable var store = store

        ZStack {
            Color.adminBackground
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: Spacing.md) {
                    VStack(alignment: .leading, spacing: Spacing.sm) {
                        AdminSectionLabel(title: "ШУУД МЭДЭГДЭЛ")

                        AdminFormTextField(
                            placeholder: "Хэрэглэгчийн ID",
                            text: $store.input.userId,
                            icon: "person"
                        )

                        typePicker(selection: $store.input.type)

                        AdminFormTextField(
                            placeholder: "Гарчиг",
                            text: $store.input.title,
                            icon: "textformat"
                        )

                        AdminFormTextField(
                            placeholder: "Мэдэгдлийн текст",
                            text: $store.input.body,
                            icon: "text.alignleft",
                            isMultiline: true
                        )

                        AdminFormTextField(
                            placeholder: "Нэмэлт өгөгдөл (мөр бүрт нэр=утга)",
                            text: $store.payloadText,
                            icon: "curlybraces",
                            isMultiline: true
                        )
                    }

                    AdminPrimaryButton(
                        title: "Илгээх",
                        action: {
                            Task { await send() }
                        },
                        isLoading: store.isSending,
                        isDisabled: !isValid(store.input)
                    )

                    if let result = store.lastResult {
                        VStack(alignment: .leading, spacing: Spacing.sm) {
                            AdminSectionLabel(title: "ҮР ДҮН")

                            resultRow(title: "Мэдэгдлийн ID", value: result.id)
                            resultRow(title: "Амжилттай", value: "\(result.successCount)")
                            resultRow(title: "Алдаа", value: "\(result.failureCount)")
                            resultRow(title: "Алгассан", value: result.skippedByPreference ? "Тийм" : "Үгүй")
                        }
                        .padding(Spacing.md)
                        .background(
                            RoundedRectangle(cornerRadius: CornerRadius.medium)
                                .fill(Color.adminSurface)
                        )
                    }
                }
                .padding(.horizontal, Spacing.screenPadding)
                .padding(.vertical, Spacing.md)
            }
        }
        .navigationTitle("Шууд мэдэгдэл")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func isValid(_ input: AdminNotificationSendInput) -> Bool {
        !input.userId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !input.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !input.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Notification type as a 2-column grid of outlined buttons (same look as
    /// the Цэс appearance picker), so long labels like "Захиалгын шинэчлэлт"
    /// stay readable instead of being cut off in a segmented control.
    private func typePicker(selection: Binding<AdminNotificationType>) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("ТӨРӨЛ")
                .font(.reflexBody(10, weight: .semibold))
                .tracking(1.6)
                .foregroundColor(.adminTextSecondary)

            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: Spacing.xs), GridItem(.flexible(), spacing: Spacing.xs)],
                spacing: Spacing.xs
            ) {
                ForEach(AdminNotificationType.allCases, id: \.self) { type in
                    let isSelected = selection.wrappedValue == type
                    Button {
                        selection.wrappedValue = type
                    } label: {
                        Text(type.displayName)
                            .font(.reflexBody(14, weight: isSelected ? .bold : .medium))
                            .foregroundColor(isSelected ? .adminTextPrimary : .adminTextSecondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 44)
                            .overlay(
                                Rectangle()
                                    .stroke(isSelected ? Color.adminTextPrimary : Color.adminHairline, lineWidth: 1)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
    }

    private func resultRow(title: String, value: String) -> some View {
        HStack {
            Text(title)
                .font(.reflexBody(12, weight: .medium))
                .foregroundColor(.adminTextSecondary)

            Spacer()

            Text(value)
                .font(.reflexBody(12))
                .foregroundColor(.adminTextPrimary)
                .multilineTextAlignment(.trailing)
        }
    }

    private func send() async {
        if await store.send() {
            appState.showToast("Мэдэгдэл илгээгдлээ", type: .success)
        } else {
            appState.showToast(store.errorMessage ?? "Мэдэгдэл илгээхэд алдаа гарлаа", type: .error)
        }
    }
}

#Preview {
    NavigationStack {
        AdminSendNotificationView()
            .environment(AdminAppState())
    }
}
