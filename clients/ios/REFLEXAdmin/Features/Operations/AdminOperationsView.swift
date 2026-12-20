import SwiftUI
import REFLEXCore

// "Цэс": everything else, in plain words. Tracked-caps section labels, plain
// rows separated by hairlines, live hints where the data is already in
// memory (AdminMenuHints), plus the Гадаад төрх (appearance) setting.
// Workers (staff) see only the Каталог rows; the backend refuses the rest.
struct AdminOperationsView: View {
    @Environment(AdminAppState.self) private var appState
    private var hints = AdminMenuHints.shared

    private var isAdmin: Bool {
        appState.currentUser?.role.hasFullAdminAccess == true
    }

    var body: some View {
        ZStack {
            Color.adminBackground
                .ignoresSafeArea()

            // Header stays pinned above the scroll view (same as Захиалга and
            // Бараа), so scrolled rows never draw under the status bar.
            VStack(spacing: 0) {
                VStack(spacing: Spacing.sm) {
                    AdminMasthead()
                    AdminScreenTitle(title: "Цэс")
                }
                .padding(.horizontal, Spacing.screenPadding)
                .padding(.vertical, Spacing.sm)

                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if isAdmin {
                            MenuSectionLabel(title: "Хяналт")
                            MenuRow(title: "Хяналтын самбар", hint: hints.paidRevenueLabel) {
                                AdminDashboardView()
                            }
                            MenuRow(title: "Өөрчлөлтийн түүх") {
                                AdminAuditLogsView()
                            }
                        }

                        MenuSectionLabel(title: "Каталог")
                        MenuRow(title: "Ангилал") {
                            AdminCategoryListView()
                        }
                        MenuRow(title: "Кампанит баннерууд") {
                            AdminCampaignListView()
                        }
                        MenuRow(title: "Нүүрний хэсгүүд") {
                            AdminHomeContentView()
                        }

                        if isAdmin {
                            MenuSectionLabel(title: "Хэрэглэгч")
                            MenuRow(title: "Хэрэглэгчид") {
                                AdminUserListView()
                            }
                            MenuRow(title: "Админ эрх") {
                                AdminAllowlistView()
                            }

                            MenuSectionLabel(title: "Санал хүсэлт")
                            MenuRow(title: "Санал хүсэлтийн хайрцаг") {
                                AdminFeedbackInboxView()
                            }
                            MenuRow(
                                title: "Сэтгэгдэл хянах",
                                hint: hints.pendingReviewCount.map { "\($0) шинэ" }
                            ) {
                                AdminReviewsView()
                            }

                            MenuSectionLabel(title: "Мэдэгдэл ба тохиргоо")
                            MenuRow(title: "Мэдэгдэл илгээх") {
                                AdminNotificationsView()
                            }
                            MenuRow(title: "Шууд мэдэгдэл") {
                                AdminSendNotificationView()
                            }
                            MenuRow(title: "Аппын тохиргоо") {
                                AdminMobileAppConfigView()
                            }
                            MenuRow(title: "Засварын хэрэгслүүд") {
                                MaintenanceToolsPanelView()
                            }
                        }

                        pushStatusSection

                        appearanceSection
                    }
                    .padding(.horizontal, Spacing.screenPadding)
                    .padding(.bottom, Spacing.xl)
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    // MARK: - Push status

    private var pushStatusSection: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            MenuSectionLabel(title: "Захиалгын мэдэгдэл")

            VStack(alignment: .leading, spacing: 2) {
                Text("Мэдэгдлийн төлөв")
                    .font(.reflexBody(15.5, weight: .semibold))
                    .foregroundColor(.adminTextPrimary)

                Text(appState.adminPushRegistrationLabel)
                    .font(.reflexBody(13))
                    .foregroundColor(.adminTextSecondary)
            }
            .padding(.vertical, Spacing.xs)

            HStack(spacing: Spacing.md) {
                AdminBigOutlineButton(title: "Шинэчлэх") {
                    appState.refreshPushRegistration()
                }
                AdminBigOutlineButton(title: "Тест илгээх") {
                    appState.sendTestOrderPushAlert()
                }
            }
        }
    }

    // MARK: - Appearance (Гадаад төрх)

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            MenuSectionLabel(title: "Гадаад төрх")

            HStack(spacing: Spacing.xs) {
                ForEach(AdminAppearance.allCases) { option in
                    Button {
                        appState.appearance = option
                    } label: {
                        Text(option.label)
                            .font(.reflexBody(14, weight: appState.appearance == option ? .bold : .medium))
                            .foregroundColor(appState.appearance == option ? .adminTextPrimary : .adminTextSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 44)
                            .overlay(
                                Rectangle()
                                    .stroke(
                                        appState.appearance == option ? Color.adminTextPrimary : Color.adminHairline,
                                        lineWidth: 1
                                    )
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - Menu building blocks

/// Small tracked-caps section label with the mock's breathing room above.
private struct MenuSectionLabel: View {
    let title: String

    var body: some View {
        Text(title.uppercased())
            .font(.reflexBody(10, weight: .semibold))
            .tracking(2)
            .foregroundColor(.adminTextSecondary)
            .padding(.top, Spacing.lg)
            .padding(.bottom, Spacing.xs)
    }
}

/// Plain menu row: title, optional live hint, quiet chevron; hairline on top.
private struct MenuRow<Destination: View>: View {
    let title: String
    var hint: String? = nil
    @ViewBuilder let destination: () -> Destination

    var body: some View {
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: Spacing.sm) {
                Text(title)
                    .font(.reflexBody(15.5, weight: .semibold))
                    .foregroundColor(.adminTextPrimary)

                Spacer()

                if let hint {
                    Text(hint)
                        .font(.reflexBody(11))
                        .monospacedDigit()
                        .foregroundColor(.adminTextSecondary)
                }

                Image(systemName: "chevron.right")
                    .font(.reflexBody(12, weight: .medium))
                    .foregroundColor(.adminTextSecondary.opacity(0.5))
            }
            .padding(.vertical, Spacing.sm)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
            .overlay(alignment: .top) {
                AdminHairline()
            }
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    NavigationStack {
        AdminOperationsView()
            .environment(AdminAppState())
    }
}
