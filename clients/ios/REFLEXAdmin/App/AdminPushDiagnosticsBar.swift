import SwiftUI
import REFLEXCore

struct AdminPushDiagnosticsBar: View {
    @Environment(AdminAppState.self) private var appState

    private var backendLabel: String {
        let config = BackendConfigurationService.shared.configuration
        let host = config.baseURL.host ?? config.baseURL.absoluteString
        return "\(config.environment.rawValue) · \(host)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack {
                Text("Захиалгын мэдэгдэл: \(appState.adminPushRegistrationLabel)")
                    .font(.reflexBody(12, weight: .semibold))
                    .foregroundColor(.adminTextPrimary)

                Spacer()
            }

            #if DEBUG
            // Which backend this build talks to; only useful while developing.
            Text(backendLabel)
                .font(.reflexBody(10))
                .foregroundColor(.adminTextSecondary)
                .lineLimit(1)
            #endif

            if !appState.adminPushRegistrationDiagnostic.isEmpty {
                Text(appState.adminPushRegistrationDiagnostic)
                    .font(.reflexBody(10))
                    .foregroundColor(.adminTextSecondary)
                    .lineLimit(2)
            }

            HStack(spacing: Spacing.md) {
                Button("Шинэчлэх", action: { appState.refreshPushRegistration() })
                Button("Туршиж илгээх", action: { appState.sendTestOrderPushAlert() })
            }
            .font(.reflexBody(12, weight: .semibold))
            .foregroundColor(.adminRed)
        }
        .padding(Spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.adminSurface)
        )
        .onAppear {
            appState.refreshPushRegistration()
        }
    }
}
