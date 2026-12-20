import SwiftUI
import Observation
import REFLEXCore

// "Нүүр удирдлага": edits what customers see on the home screen — the hero
// campaign and the full-screen takeover — with a live preview of each.

@MainActor
@Observable
final class HomeConfigStore {
    private let service: AdminHomeConfigServicing
    private let notificationService: AdminNotificationServicing
    private var hasLoaded = false

    var state: LoadState<AdminHomeConfig> = .idle
    var draft = HomeConfigDraft()
    var isSaving = false
    var saveErrorMessage: String?

    init(
        service: AdminHomeConfigServicing? = nil,
        notificationService: AdminNotificationServicing? = nil
    ) {
        self.service = service ?? LiveAdminHomeConfigService()
        self.notificationService = notificationService ?? LiveAdminNotificationService()
    }

    func loadIfNeeded() async {
        guard !hasLoaded else { return }
        hasLoaded = true
        #if DEBUG
        // Screenshot hook: seed a live-on draft without touching the backend.
        if ProcessInfo.processInfo.environment["REFLEX_ADMIN_FAKE_LIVE"] == "1" {
            let config = AdminHomeConfig(
                live: AdminHomeLiveConfig(
                    active: true,
                    url: "https://www.youtube.com/watch?v=reflex-live",
                    title: "REFLEX LIVE"
                )
            )
            draft = HomeConfigDraft(config: config)
            state = .loaded(config)
            return
        }
        #endif
        await reload()
    }

    func reload() async {
        state = .loading
        do {
            let config = try await service.fetchHomeConfig()
            draft = HomeConfigDraft(config: config)
            state = .loaded(config)
        } catch let error as BackendAPIError {
            // A 404 means the config has never been saved (or the backend
            // route has not shipped yet): start from an empty editable draft.
            if case .server(let statusCode, _) = error, statusCode == 404 {
                draft = HomeConfigDraft()
                state = .loaded(AdminHomeConfig())
            } else {
                state = .failed(error.localizedDescription)
            }
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    @discardableResult
    func save() async -> Bool {
        isSaving = true
        saveErrorMessage = nil
        defer { isSaving = false }

        do {
            let saved = try await service.saveHomeConfig(draft.makeConfig())
            draft = HomeConfigDraft(config: saved)
            state = .loaded(saved)
            return true
        } catch {
            saveErrorMessage = error.localizedDescription
            return false
        }
    }

    // MARK: - Live announcement push

    var isNotifyingLive = false
    var liveNotifyResult: String?
    var liveNotifyError: String?
    /// Set after a successful send; blocks a second push for the rest of
    /// this screen session.
    var hasSentLiveNotice = false

    /// Live as customers see it now (the last saved config).
    var savedLive: AdminHomeLiveConfig? {
        state.value?.live
    }

    /// True when the live switch, link or title differ from the saved config.
    var hasUnsavedLiveChanges: Bool {
        let saved = HomeConfigDraft(config: state.value ?? AdminHomeConfig())
        return saved.liveActive != draft.liveActive
            || saved.liveUrl != draft.liveUrl
            || saved.liveTitle != draft.liveTitle
    }

    /// The push only makes sense once live is saved as on and the form
    /// matches it, so the push always describes what customers will see.
    var canNotifyLive: Bool {
        savedLive?.active == true
            && !hasUnsavedLiveChanges
            && !hasSentLiveNotice
            && !isNotifyingLive
    }

    /// Push to every customer (respects their promotions preference;
    /// tapping just opens the app on Нүүр where the LIVE row sits). Uses the
    /// saved title, and only sends once per screen session.
    func notifyCustomersAboutLive() async {
        guard canNotifyLive, let savedLive else { return }
        isNotifyingLive = true
        liveNotifyResult = nil
        liveNotifyError = nil
        defer { isNotifyingLive = false }

        let savedTitle = savedLive.title?.trimmed ?? ""
        let title = savedTitle.isEmpty ? "REFLEX LIVE" : savedTitle
        do {
            let result = try await notificationService.sendNotification(
                AdminNotificationInput(
                    sendToAll: true,
                    type: .promotion,
                    title: title,
                    body: "Шууд дамжуулалт эхэллээ. Орж үзээрэй",
                    payload: ["type": "promotion", "deepLink": "reflex://home"]
                )
            )
            hasSentLiveNotice = true
            liveNotifyResult = "Илгээсэн: \(result.recipientCount ?? result.successCount) хэрэглэгч"
        } catch {
            liveNotifyError = error.localizedDescription
        }
    }
}

struct HomeConfigDraft: Equatable {
    var liveActive = false
    var liveUrl = ""
    var liveTitle = ""

    var campaignTitle = ""
    var campaignKicker = ""
    var campaignImageUrl = ""
    var campaignVideoUrl = ""
    var campaignDeepLink = ""

    var takeoverActive = false
    var takeoverTitle = ""
    var takeoverSubtitle = ""
    var takeoverImageUrl = ""
    var takeoverVideoUrl = ""
    var takeoverDeepLink = ""
    var takeoverHasEndDate = false
    var takeoverEndsAt = Date()

    init(config: AdminHomeConfig = AdminHomeConfig()) {
        if let live = config.live {
            liveActive = live.active
            liveUrl = live.url
            liveTitle = live.title ?? ""
        }
        if let campaign = config.campaign {
            campaignTitle = campaign.title
            campaignKicker = campaign.kicker ?? ""
            campaignImageUrl = campaign.imageUrl
            campaignVideoUrl = campaign.videoUrl ?? ""
            campaignDeepLink = campaign.deepLink ?? ""
        }
        if let takeover = config.takeover {
            takeoverActive = takeover.active
            takeoverTitle = takeover.title
            takeoverSubtitle = takeover.subtitle ?? ""
            takeoverImageUrl = takeover.imageUrl
            takeoverVideoUrl = takeover.videoUrl ?? ""
            takeoverDeepLink = takeover.deepLink ?? ""
            // Lenient parse (fractional seconds, offsets): a fractional
            // endsAt must not load as "no end date" and get erased on save.
            if let endsAt = takeover.endsAt,
               let date = BackendDateParser.lenientDate(from: endsAt) {
                takeoverHasEndDate = true
                takeoverEndsAt = date
            }
        }
    }

    var hasCampaign: Bool {
        !campaignTitle.trimmed.isEmpty && !campaignImageUrl.trimmed.isEmpty
    }

    var hasTakeoverContent: Bool {
        !takeoverTitle.trimmed.isEmpty && !takeoverImageUrl.trimmed.isEmpty
    }

    // Backend rule: while live is on, the link must be a valid https URL.
    var isLiveUrlValid: Bool {
        let url = liveUrl.trimmed
        return url.hasPrefix("https://") && URL(string: url) != nil
    }

    var hasLiveContent: Bool {
        liveActive || !liveUrl.trimmed.isEmpty || !liveTitle.trimmed.isEmpty
    }

    // The takeover switch needs a title and image; the live switch needs a
    // valid https link.
    var isValid: Bool {
        (!takeoverActive || hasTakeoverContent) && (!liveActive || isLiveUrlValid)
    }

    func makeConfig() -> AdminHomeConfig {
        AdminHomeConfig(
            campaign: hasCampaign
                ? AdminHomeCampaignConfig(
                    title: campaignTitle.trimmed,
                    kicker: campaignKicker.trimmed.isEmpty ? nil : campaignKicker.trimmed,
                    imageUrl: campaignImageUrl.trimmed,
                    videoUrl: campaignVideoUrl.trimmed.isEmpty ? nil : campaignVideoUrl.trimmed,
                    deepLink: campaignDeepLink.trimmed.isEmpty ? nil : campaignDeepLink.trimmed
                )
                : nil,
            takeover: hasTakeoverContent
                ? AdminHomeTakeoverConfig(
                    active: takeoverActive,
                    title: takeoverTitle.trimmed,
                    subtitle: takeoverSubtitle.trimmed.isEmpty ? nil : takeoverSubtitle.trimmed,
                    imageUrl: takeoverImageUrl.trimmed,
                    videoUrl: takeoverVideoUrl.trimmed.isEmpty ? nil : takeoverVideoUrl.trimmed,
                    deepLink: takeoverDeepLink.trimmed.isEmpty ? nil : takeoverDeepLink.trimmed,
                    endsAt: takeoverHasEndDate
                        ? ISO8601DateFormatter().string(from: takeoverEndsAt)
                        : nil
                )
                : nil,
            live: hasLiveContent
                ? AdminHomeLiveConfig(
                    active: liveActive,
                    url: liveUrl.trimmed,
                    title: liveTitle.trimmed.isEmpty ? nil : liveTitle.trimmed
                )
                : nil
        )
    }
}

struct AdminHomeConfigView: View {
    @Environment(AdminAppState.self) private var appState
    @State private var store = HomeConfigStore()
    @State private var isConfirmingLiveNotice = false

    var body: some View {
        ZStack {
            Color.adminBackground
                .ignoresSafeArea()

            // Header stays pinned above the scroll view (same as Захиалга and
            // Бараа), so scrolled content never draws under the status bar.
            VStack(spacing: 0) {
                VStack(spacing: Spacing.sm) {
                    AdminMasthead()
                    AdminScreenTitle(title: "Нүүр удирдлага")
                }
                .padding(.horizontal, Spacing.screenPadding)
                .padding(.vertical, Spacing.sm)

                content
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task {
            await store.loadIfNeeded()
        }
        .refreshable {
            await store.reload()
        }
        .alert("Бүх хэрэглэгчид мэдэгдэх үү?", isPresented: $isConfirmingLiveNotice) {
            Button("Тийм, илгээх") {
                Task { await store.notifyCustomersAboutLive() }
            }
            Button("Болих", role: .cancel) {}
        } message: {
            Text("Live эхэлсэн тухай мэдэгдэл бүх хэрэглэгчид очно. Нэг удаа л илгээнэ.")
        }
    }

    @ViewBuilder
    private var content: some View {
        if store.state.isLoading {
            AdminCenteredLoadingView(title: "Нүүрний тохиргоо ачааллаж байна...")
        } else if let message = store.state.errorMessage {
            AdminErrorStateView(
                title: "Тохиргоо ачаалагдсангүй",
                message: message
            ) {
                Task { await store.reload() }
            }
        } else {
            form
        }
    }

    private var form: some View {
        @Bindable var store = store

        return ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                liveSection(store: store)
                AdminHairline()
                campaignSection(store: store)
                AdminHairline()
                takeoverSection(store: store)
                AdminHairline()

                if let saveError = store.saveErrorMessage {
                    Text(saveError)
                        .font(.reflexBody(16))
                        .foregroundColor(.adminRed)
                }

                AdminPrimaryButton(
                    title: "ХАДГАЛАХ",
                    action: { Task { await save() } },
                    isLoading: store.isSaving,
                    isDisabled: !store.draft.isValid
                )

                if store.draft.takeoverActive && !store.draft.hasTakeoverContent {
                    Text("Зарыг асаахын тулд гарчиг болон зурагны хаяг шаардлагатай.")
                        .font(.reflexBody(16))
                        .foregroundColor(.adminAmber)
                }

                if store.draft.liveActive && !store.draft.isLiveUrlValid {
                    Text("Live асаахын тулд https линк шаардлагатай.")
                        .font(.reflexBody(16))
                        .foregroundColor(.adminAmber)
                }
            }
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.vertical, Spacing.md)
            .padding(.bottom, Spacing.xl)
        }
    }

    // MARK: - Live

    private func liveSection(store: HomeConfigStore) -> some View {
        @Bindable var store = store

        return VStack(alignment: .leading, spacing: Spacing.sm) {
            AdminScreenSectionTitle(title: "Live дамжуулалт")

            Text("Асаалттай үед нүүр хуудсанд Facebook Live рүү очих товч харагдана.")
                .font(.reflexBody(16))
                .foregroundColor(.adminTextSecondary)

            Toggle(isOn: $store.draft.liveActive) {
                Text(store.draft.liveActive ? "Live идэвхтэй" : "Live идэвхгүй")
                    .font(.reflexBody(18, weight: .bold))
                    .foregroundColor(store.draft.liveActive ? .adminRed : .adminTextPrimary)
            }
            .toggleStyle(SwitchToggleStyle(tint: .adminRed))
            .frame(minHeight: 48)

            AdminFormTextField(
                placeholder: "Facebook Live линк (https)",
                text: $store.draft.liveUrl,
                icon: "dot.radiowaves.left.and.right",
                keyboardType: .URL
            )

            AdminFormTextField(
                placeholder: "Гарчиг (заавал биш)",
                text: $store.draft.liveTitle,
                icon: "textformat"
            )

            // Announcement once live is SAVED as on: pushes to every
            // customer who allows promotions, so the home row is already
            // visible when they open the app. Confirmed, and sent once.
            // Admin-only: pushes are not a worker (staff) tool.
            if store.savedLive?.active == true && appState.currentUser?.role.hasFullAdminAccess == true {
                Button {
                    isConfirmingLiveNotice = true
                } label: {
                    HStack {
                        if store.isNotifyingLive {
                            ProgressView()
                                .tint(.white)
                        } else if store.hasSentLiveNotice {
                            Image(systemName: "checkmark")
                            Text("Илгээсэн")
                                .font(.reflexBody(17, weight: .semibold))
                        } else {
                            Image(systemName: "bell.badge.fill")
                            Text("Үзэгчдэд мэдэгдэх")
                                .font(.reflexBody(17, weight: .semibold))
                        }
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(store.canNotifyLive ? Color.adminRed : Color.adminTextSecondary)
                    )
                }
                .buttonStyle(.plain)
                .disabled(!store.canNotifyLive)

                if store.hasUnsavedLiveChanges && !store.hasSentLiveNotice {
                    Text("Мэдэгдэхийн өмнө өөрчлөлтөө хадгална уу.")
                        .font(.reflexBody(15))
                        .foregroundColor(.adminAmber)
                }

                if let sent = store.liveNotifyResult {
                    Text(sent)
                        .font(.reflexBody(15))
                        .foregroundColor(.adminSuccess)
                } else if let error = store.liveNotifyError {
                    Text(error)
                        .font(.reflexBody(15))
                        .foregroundColor(.adminRed)
                }
            }
        }
    }

    // MARK: - Campaign

    private func campaignSection(store: HomeConfigStore) -> some View {
        @Bindable var store = store

        return VStack(alignment: .leading, spacing: Spacing.sm) {
            AdminScreenSectionTitle(title: "Нүүрний кампанит баннер")

            Text("Нүүр хуудасны дээд хэсэгт харагдана.")
                .font(.reflexBody(16))
                .foregroundColor(.adminTextSecondary)

            AdminFormTextField(
                placeholder: "Гарчиг",
                text: $store.draft.campaignTitle,
                icon: "textformat"
            )

            AdminFormTextField(
                placeholder: "Дээд бичвэр (заавал биш)",
                text: $store.draft.campaignKicker,
                icon: "text.line.first.and.arrowtriangle.forward"
            )

            AdminFormTextField(
                placeholder: "Зурагны URL",
                text: $store.draft.campaignImageUrl,
                icon: "photo",
                keyboardType: .URL
            )

            // Optional cover video; the image stays the poster/fallback.
            AdminFormTextField(
                placeholder: "Видео URL (заавал биш)",
                text: $store.draft.campaignVideoUrl,
                icon: "video",
                keyboardType: .URL
            )

            AdminFormTextField(
                placeholder: "Холбоос (заавал биш)",
                text: $store.draft.campaignDeepLink,
                icon: "link",
                keyboardType: .URL
            )

            if store.draft.hasCampaign {
                HomeHeroPreview(
                    kicker: store.draft.campaignKicker,
                    title: store.draft.campaignTitle,
                    subtitle: "",
                    imageUrl: store.draft.campaignImageUrl,
                    heightRatio: 0.55
                )
            }
        }
    }

    // MARK: - Takeover

    private func takeoverSection(store: HomeConfigStore) -> some View {
        @Bindable var store = store

        return VStack(alignment: .leading, spacing: Spacing.sm) {
            AdminScreenSectionTitle(title: "Бүтэн дэлгэцийн зар")

            Text("Асаалттай үед хэрэглэгч аппаа нээхэд бүтэн дэлгэцээр харагдана.")
                .font(.reflexBody(16))
                .foregroundColor(.adminTextSecondary)

            Toggle(isOn: $store.draft.takeoverActive) {
                Text(store.draft.takeoverActive ? "Зар асаалттай" : "Зар унтраалттай")
                    .font(.reflexBody(18, weight: .bold))
                    .foregroundColor(store.draft.takeoverActive ? .adminRed : .adminTextPrimary)
            }
            .toggleStyle(SwitchToggleStyle(tint: .adminRed))
            .frame(minHeight: 48)

            AdminFormTextField(
                placeholder: "Гарчиг",
                text: $store.draft.takeoverTitle,
                icon: "textformat"
            )

            AdminFormTextField(
                placeholder: "Дэд гарчиг (заавал биш)",
                text: $store.draft.takeoverSubtitle,
                icon: "text.alignleft"
            )

            AdminFormTextField(
                placeholder: "Зурагны URL",
                text: $store.draft.takeoverImageUrl,
                icon: "photo",
                keyboardType: .URL
            )

            // Optional cover video; the image stays the poster/fallback.
            AdminFormTextField(
                placeholder: "Видео URL (заавал биш)",
                text: $store.draft.takeoverVideoUrl,
                icon: "video",
                keyboardType: .URL
            )

            AdminFormTextField(
                placeholder: "Холбоос (заавал биш)",
                text: $store.draft.takeoverDeepLink,
                icon: "link",
                keyboardType: .URL
            )

            Toggle(isOn: $store.draft.takeoverHasEndDate) {
                Text("Дуусах хугацаатай")
                    .font(.reflexBody(16))
                    .foregroundColor(.adminTextPrimary)
            }
            .toggleStyle(SwitchToggleStyle(tint: .adminRed))
            .frame(minHeight: 48)

            if store.draft.takeoverHasEndDate {
                DatePicker(
                    "Дуусах огноо",
                    selection: $store.draft.takeoverEndsAt,
                    displayedComponents: [.date, .hourAndMinute]
                )
                .font(.reflexBody(16))
                .foregroundColor(.adminTextPrimary)
                .tint(.adminTextPrimary)
            }

            if store.draft.hasTakeoverContent {
                HomeHeroPreview(
                    kicker: "",
                    title: store.draft.takeoverTitle,
                    subtitle: store.draft.takeoverSubtitle,
                    imageUrl: store.draft.takeoverImageUrl,
                    heightRatio: 1.2
                )
            }
        }
    }

    private func save() async {
        let didSave = await store.save()
        if didSave {
            appState.showToast("Нүүрний тохиргоо хадгалагдлаа", type: .success)
        } else {
            appState.showToast(store.saveErrorMessage ?? "Хадгалахад алдаа гарлаа", type: .error)
        }
    }
}

// A rough render of what customers see: image, bottom scrim, bottom-anchored
// title text. Static; no animation.
private struct HomeHeroPreview: View {
    let kicker: String
    let title: String
    let subtitle: String
    let imageUrl: String
    /// Height relative to the preview width (takeover is taller than the banner).
    let heightRatio: CGFloat

    private let previewWidth: CGFloat = 240

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("Урьдчилан харах")
                .font(.reflexBody(14, weight: .medium))
                .foregroundColor(.adminTextSecondary)

            ZStack(alignment: .bottomLeading) {
                CachedImage(urlString: imageUrl)
                    .frame(width: previewWidth, height: previewWidth * heightRatio)
                    .clipped()

                LinearGradient.reflexFade
                    .frame(width: previewWidth, height: previewWidth * heightRatio)

                VStack(alignment: .leading, spacing: 4) {
                    if !kicker.trimmed.isEmpty {
                        Text(kicker.uppercased())
                            .font(.reflexBody(11, weight: .semibold))
                            .foregroundColor(.white.opacity(0.8))
                            .tracking(1.5)
                    }

                    Text(title)
                        .font(.reflexBody(18, weight: .bold))
                        .foregroundColor(.white)
                        .lineLimit(2)

                    if !subtitle.trimmed.isEmpty {
                        Text(subtitle)
                            .font(.reflexBody(13))
                            .foregroundColor(.white.opacity(0.85))
                            .lineLimit(2)
                    }
                }
                .padding(Spacing.md)
            }
            .frame(width: previewWidth, height: previewWidth * heightRatio)
            .clipShape(RoundedRectangle(cornerRadius: CornerRadius.medium))
            .overlay(
                RoundedRectangle(cornerRadius: CornerRadius.medium)
                    .stroke(Color.adminHairline, lineWidth: 1)
            )
        }
    }
}

private extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

#Preview {
    NavigationStack {
        AdminHomeConfigView()
            .environment(AdminAppState())
    }
}
