import Foundation
import Observation
import REFLEXCore

@MainActor
@Observable
final class AdminAllowlistStore {
    private let service: AdminAllowlistServicing
    private var hasLoaded = false

    var state: LoadState<[AdminAllowlistEntry]> = .idle
    var reloadErrorMessage: String?
    var isMutating = false
    var mutationErrorMessage: String?

    init(service: AdminAllowlistServicing? = nil) {
        self.service = service ?? LiveAdminAllowlistService()
    }

    var entries: [AdminAllowlistEntry] {
        state.value ?? []
    }

    func loadIfNeeded() async {
        guard !hasLoaded else { return }
        hasLoaded = true
        await reload()
    }

    func reload() async {
        let previous = entries
        let hadLoaded = state.hasValue
        reloadErrorMessage = nil
        if !hadLoaded {
            state = .loading
        }
        do {
            state = .loaded(try await service.fetchEntries())
        } catch {
            if hadLoaded {
                state = .loaded(previous)
                reloadErrorMessage = error.localizedDescription
            } else {
                state = .failed(error.localizedDescription)
            }
        }
    }

    @discardableResult
    func add(phone: String, role: AllowlistRole) async -> Bool {
        isMutating = true
        mutationErrorMessage = nil
        defer { isMutating = false }

        do {
            let entry = try await service.upsert(phone: phone, role: role)
            var current = entries.filter { $0.phone != entry.phone }
            current.append(entry)
            current.sort { $0.phone < $1.phone }
            state = .loaded(current)
            return true
        } catch {
            mutationErrorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func revoke(phone: String) async -> Bool {
        isMutating = true
        mutationErrorMessage = nil
        defer { isMutating = false }

        do {
            try await service.revoke(phone: phone)
            state = .loaded(entries.filter { $0.phone != phone })
            return true
        } catch {
            mutationErrorMessage = error.localizedDescription
            return false
        }
    }
}
