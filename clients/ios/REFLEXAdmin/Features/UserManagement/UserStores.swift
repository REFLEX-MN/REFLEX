import Foundation
import Observation
import REFLEXCore

@MainActor
@Observable
final class UserListStore {
    private let userService: AdminUserServicing
    private var hasLoaded = false

    var state: LoadState<[User]> = .idle
    var reloadErrorMessage: String?
    var searchText = ""
    var selectedRole: UserRole?

    init(userService: AdminUserServicing? = nil) {
        self.userService = userService ?? LiveAdminUserService()
    }

    var users: [User] {
        state.value ?? []
    }

    var filteredUsers: [User] {
        var result = users

        if let selectedRole {
            result = result.filter { $0.role == selectedRole }
        }

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            result = result.filter {
                ($0.fullName?.localizedCaseInsensitiveContains(query) ?? false) ||
                ($0.phone?.contains(query) ?? false) ||
                ($0.email?.localizedCaseInsensitiveContains(query) ?? false)
            }
        }

        return result
    }

    func loadIfNeeded() async {
        guard !hasLoaded else { return }
        hasLoaded = true
        await reload()
    }

    func reload() async {
        let previousUsers = users
        let hadLoadedContent = state.hasValue
        reloadErrorMessage = nil
        if !hadLoadedContent {
            state = .loading
        }
        do {
            state = .loaded(try await userService.fetchAllUsers())
        } catch {
            if hadLoadedContent {
                state = .loaded(previousUsers)
                reloadErrorMessage = error.localizedDescription
            } else {
                state = .failed(error.localizedDescription)
            }
        }
    }
}

@MainActor
@Observable
final class UserDetailStore {
    private let userService: AdminUserServicing

    var currentRole: UserRole
    /// Worker switch for the Борлуулалт tab (see setSalesAccess).
    var canRecordSales: Bool
    var isUpdating = false
    var orderSummaryState: LoadState<UserOrderSummary> = .idle
    var errorMessage: String?

    init(user: User, userService: AdminUserServicing? = nil) {
        self.userService = userService ?? LiveAdminUserService()
        self.currentRole = user.role
        self.canRecordSales = user.canRecordSales
    }

    func loadOrderSummary(for user: User) async {
        orderSummaryState = .loading
        do {
            orderSummaryState = .loaded(try await userService.fetchUserOrderSummary(userId: user.id, phone: user.phone))
        } catch {
            orderSummaryState = .failed(error.localizedDescription)
        }
    }

    @discardableResult
    func updateRole(for user: User, to newRole: UserRole) async -> Bool {
        guard newRole != currentRole else { return true }

        isUpdating = true
        errorMessage = nil
        defer { isUpdating = false }

        do {
            try await userService.updateUserRole(userId: user.id, role: newRole)
            currentRole = newRole
            // The backend drops "record sales" on any role change.
            canRecordSales = newRole == .admin
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func setSalesAccess(for user: User, enabled: Bool) async -> Bool {
        isUpdating = true
        errorMessage = nil
        defer { isUpdating = false }

        do {
            try await userService.setSalesAccess(userId: user.id, canRecordSales: enabled)
            canRecordSales = enabled
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
