import SwiftUI
import REFLEXCore

struct NotificationSettingsView: View {
    @Environment(AppState.self) private var appState
    @State private var service = NotificationService.shared
    @State private var isLoading = false

    var body: some View {
        List {
            // Permission Status Section
            Section {
                HStack {
                    Image(systemName: service.isAuthorized ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundColor(service.isAuthorized ? .success : .destructive)
                        .font(.system(size: 20))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(service.isAuthorized ? "Мэдэгдэл идэвхтэй" : "Мэдэгдэл идэвхгүй")
                            .font(.reflexBody(15, weight: .medium))
                            .foregroundColor(.textPrimary)

                        if !service.isAuthorized {
                            Text("Тохиргоо хэсгээс идэвхжүүлнэ үү")
                                .font(.reflexBody(12))
                                .foregroundColor(.textSecondary)
                        }
                    }

                    Spacer()

                    if !service.isAuthorized {
                        Button("Идэвхжүүлэх") {
                            requestPermission()
                        }
                        .font(.reflexBody(14, weight: .medium))
                        .foregroundColor(.accent)
                    }
                }
            }

            // Notification Types Section
            Section("Мэдэгдлийн төрөл") {
                Toggle(isOn: Binding(
                    get: { service.preferences.orderUpdates },
                    set: { newValue in
                        var prefs = service.preferences
                        prefs.orderUpdates = newValue
                        updatePreference(prefs)
                    }
                )) {
                    HStack {
                        Image(systemName: "bag.fill")
                            .foregroundColor(.textPrimary)
                            .frame(width: 24)
                        Text("Захиалгын мэдээлэл")
                    }
                }

                Toggle(isOn: Binding(
                    get: { service.preferences.promotions },
                    set: { newValue in
                        var prefs = service.preferences
                        prefs.promotions = newValue
                        updatePreference(prefs)
                    }
                )) {
                    HStack {
                        Image(systemName: "tag.fill")
                            .foregroundColor(.textSecondary)
                            .frame(width: 24)
                        Text("Урамшуулал")
                    }
                }

                Toggle(isOn: Binding(
                    get: { service.preferences.newArrivals },
                    set: { newValue in
                        var prefs = service.preferences
                        prefs.newArrivals = newValue
                        updatePreference(prefs)
                    }
                )) {
                    HStack {
                        Image(systemName: "sparkles")
                            .foregroundColor(.purple)
                            .frame(width: 24)
                        Text("Шинэ бүтээгдэхүүн")
                    }
                }
            }
            .disabled(!service.isAuthorized)

            // Info Section
            Section {
                HStack {
                    Image(systemName: "info.circle")
                        .foregroundColor(.textSecondary)
                    Text("Мэдэгдэл хүлээн авахын тулд апп-ын тохиргооноос мэдэгдлийг зөвшөөрсөн байх шаардлагатай.")
                        .font(.reflexBody(13))
                        .foregroundColor(.textSecondary)
                }
            }
        }
        .navigationTitle("Мэдэгдэл")
        .navigationBarTitleDisplayMode(.inline)
        .tint(.accent)
        .onAppear {
            loadPreferences()
        }
        .overlay {
            if isLoading {
                ProgressView()
                    .tint(.accent)
            }
        }
    }

    private func requestPermission() {
        Task {
            let granted = await service.requestPermission()
            if granted {
                await MainActor.run {
                    UIApplication.shared.registerForRemoteNotifications()
                }
            } else {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    await MainActor.run {
                        UIApplication.shared.open(url)
                    }
                }
            }
        }
    }

    private func loadPreferences() {
        guard let userId = appState.currentUser?.id else { return }
        Task {
            await service.loadPreferences(userId: userId)
        }
    }

    private func updatePreference(_ preferences: NotificationPreferences) {
        guard let userId = appState.currentUser?.id else { return }
        isLoading = true
        Task {
            try? await service.updatePreferences(preferences, userId: userId)
            await MainActor.run {
                isLoading = false
            }
        }
    }
}
