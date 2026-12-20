import Foundation
import Observation
import REFLEXCore

@MainActor
@Observable
final class AdminNotificationComposerStore {
    private let userService: AdminUserServicing
    private let notificationService: AdminNotificationServicing
    private var hasLoaded = false

    var usersState: LoadState<[User]> = .idle
    var draft = AdminNotificationDraft()
    var searchText = ""
    var isSending = false
    var errorMessage: String?
    var deliveryResult: AdminNotificationDispatchResult?

    init(
        userService: AdminUserServicing? = nil,
        notificationService: AdminNotificationServicing? = nil
    ) {
        self.userService = userService ?? LiveAdminUserService()
        self.notificationService = notificationService ?? LiveAdminNotificationService()
    }

    var users: [User] {
        usersState.value ?? []
    }

    var selectedUser: User? {
        guard !draft.sendToAll else { return nil }
        guard let selectedUserId = draft.userId else { return nil }
        return users.first(where: { $0.id == selectedUserId })
    }

    var filteredUsers: [User] {
        if draft.sendToAll {
            return []
        }
        let query = searchText.trimmed.lowercased()
        let candidates = users
            .filter { $0.id != draft.userId }
            .sorted(by: userSort)

        guard !query.isEmpty else {
            return Array(candidates.prefix(12))
        }

        return Array(
            candidates.filter { user in
                user.displayName.lowercased().contains(query) ||
                (user.phone?.contains(query) ?? false) ||
                (user.email?.lowercased().contains(query) ?? false)
            }
            .prefix(20)
        )
    }

    var canSend: Bool {
        draft.isValid && !isSending && !usersState.isLoading
    }

    func loadIfNeeded() async {
        guard !hasLoaded else { return }
        hasLoaded = true
        await reload()
    }

    func reload() async {
        usersState = .loading
        do {
            let loadedUsers = try await userService.fetchAllUsers()
            usersState = .loaded(loadedUsers)
            if !draft.sendToAll,
               let selectedUserId = draft.userId,
               !loadedUsers.contains(where: { $0.id == selectedUserId }) {
                draft.userId = nil
            }
        } catch {
            usersState = .failed(error.localizedDescription)
        }
    }

    func selectUser(_ user: User) {
        draft.sendToAll = false
        draft.userId = user.id
        searchText = user.displayName
        errorMessage = nil
        deliveryResult = nil
    }

    func clearSelectedUser() {
        draft.userId = nil
        searchText = ""
        deliveryResult = nil
    }

    func setSendToAll(_ enabled: Bool) {
        draft.sendToAll = enabled
        if enabled {
            draft.userId = nil
            searchText = ""
        }
        errorMessage = nil
        deliveryResult = nil
    }

    func updateType(_ type: NotificationType) {
        draft.type = type
        if type != .orderUpdate {
            draft.orderId = ""
        }
        if type != .newArrival {
            draft.productId = ""
        }
        errorMessage = nil
        deliveryResult = nil
    }

    @discardableResult
    func send() async -> Bool {
        guard let input = draft.makeInput() else {
            errorMessage = draft.validationMessage
            return false
        }

        isSending = true
        errorMessage = nil
        deliveryResult = nil
        defer { isSending = false }

        do {
            let result = try await notificationService.sendNotification(input)
            deliveryResult = result
            draft.clearMessageFields()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    private func userSort(lhs: User, rhs: User) -> Bool {
        let leftRank = roleRank(lhs.role)
        let rightRank = roleRank(rhs.role)
        if leftRank != rightRank {
            return leftRank < rightRank
        }
        return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
    }

    private func roleRank(_ role: UserRole) -> Int {
        switch role {
        case .customer: return 0
        case .staff: return 1
        case .admin: return 2
        }
    }
}

struct AdminNotificationDraft: Equatable {
    var sendToAll = false
    var userId: String?
    // Promotion by default: it respects each customer's promotions setting.
    var type: NotificationType = .promotion
    var title = ""
    var body = ""
    var orderId = ""
    var productId = ""

    var isValid: Bool {
        validationMessage == nil
    }

    var validationMessage: String? {
        if !sendToAll, userId?.trimmed.isEmpty != false {
            return "Хүлээн авагч хэрэглэгчээ сонгоно уу"
        }
        guard !title.trimmed.isEmpty else {
            return "Гарчиг оруулна уу"
        }
        guard !body.trimmed.isEmpty else {
            return "Мэдэгдлийн агуулга оруулна уу"
        }
        if type == .orderUpdate, orderId.trimmed.isEmpty {
            return "Захиалгын дугаар шаардлагатай"
        }
        if type == .newArrival, productId.trimmed.isEmpty {
            return "Бүтээгдэхүүний ID шаардлагатай"
        }
        return nil
    }

    func makeInput() -> AdminNotificationInput? {
        guard validationMessage == nil else {
            return nil
        }

        let normalizedUserId = userId?.trimmed
        if !sendToAll, normalizedUserId?.isEmpty != false {
            return nil
        }

        return AdminNotificationInput(
            userId: sendToAll ? nil : normalizedUserId,
            sendToAll: sendToAll,
            type: type,
            title: title.trimmed,
            body: body.trimmed,
            payload: resolvedPayload
        )
    }

    mutating func clearMessageFields() {
        title = ""
        body = ""
        orderId = ""
        productId = ""
    }

    private var resolvedPayload: [String: String] {
        var payload: [String: String] = [
            "type": type.backendPayloadValue,
            "notification_type": type.backendPayloadValue,
        ]

        if type == .orderUpdate {
            let normalizedOrderId = orderId.trimmed
            payload["orderId"] = normalizedOrderId
            payload["order_id"] = normalizedOrderId
        }

        if type == .newArrival {
            let normalizedProductId = productId.trimmed
            payload["productId"] = normalizedProductId
            payload["product_id"] = normalizedProductId
        }

        return payload
    }
}

extension NotificationType {
    static let adminComposerTypes: [NotificationType] = [
        .system,
        .promotion,
        .newArrival,
        .orderUpdate,
    ]

    var backendPayloadValue: String {
        switch self {
        case .general:
            return NotificationType.system.rawValue
        default:
            return rawValue
        }
    }
}

extension String {
    fileprivate var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
