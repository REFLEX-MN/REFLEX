import SwiftUI

/// Гадаад төрх: the customer app is themeable like the admin app. Системийн
/// (follow the user's iOS appearance) is the default — Irmuun's call,
/// 2026-09-13. Persisted in UserDefaults; the setting lives in Профайл.
enum AppAppearance: String, CaseIterable, Identifiable {
    case dark
    case light
    case system

    var id: String { rawValue }

    var label: String {
        switch self {
        case .dark: return "Хар"
        case .light: return "Цагаан"
        case .system: return "Системийн"
        }
    }

    /// nil = follow the system.
    var preferredColorScheme: ColorScheme? {
        switch self {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }

    static let storageKey = "app.appearance"

    static func loadStored() -> AppAppearance {
        UserDefaults.standard.string(forKey: storageKey)
            .flatMap(AppAppearance.init(rawValue:)) ?? .system
    }

    func store() {
        UserDefaults.standard.set(rawValue, forKey: Self.storageKey)
    }
}
