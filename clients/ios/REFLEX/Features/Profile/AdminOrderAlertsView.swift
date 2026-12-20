import SwiftUI
import UIKit
import REFLEXCore

struct AdminOrderAlertsView: View {
    @State private var service = NotificationService.shared

    private var adminAlerts: [InAppNotificationRecord] {
        service.inAppNotifications.filter(\.isAdminNewOrder)
    }

    var body: some View {
        Group {
            if adminAlerts.isEmpty {
                ContentUnavailableView(
                    "Шинэ захиалга байхгүй",
                    systemImage: "bag",
                    description: Text("Шинэ захиалга ормогц энд харагдана.")
                )
            } else {
                List(adminAlerts) { record in
                    Button {
                        Task {
                            await service.markInAppNotificationRead(notificationId: record.id)
                            if let url = record.adminDeepLink {
                                await MainActor.run {
                                    UIApplication.shared.open(url)
                                }
                            }
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(record.title)
                                    .font(.reflexBody(15, weight: .semibold))
                                    .foregroundColor(.textPrimary)
                                Spacer()
                                if !record.isRead {
                                    Circle()
                                        .fill(Color.reflexRed)
                                        .frame(width: 8, height: 8)
                                }
                            }
                            Text(record.body)
                                .font(.reflexBody(13))
                                .foregroundColor(.textSecondary)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    .buttonStyle(.plain)
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("Шинэ захиалга")
        .navigationBarTitleDisplayMode(.inline)
        .tint(.accent)
        .task {
            await service.refreshInAppNotifications()
        }
        .refreshable {
            await service.refreshInAppNotifications()
        }
    }
}
