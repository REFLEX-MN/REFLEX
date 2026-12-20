import SwiftUI
import REFLEXCore

/// Full-screen blocking gate shown when the installed version is below the
/// Remote Config minimum and forceUpdate is enabled. No dismissal on purpose.
struct UpdateRequiredView: View {
    private var remoteConfig = RemoteConfigService.shared

    var body: some View {
        UpdateRequiredScreen(
            message: "Аппын энэ хувилбар хуучирсан тул үргэлжлүүлэн ашиглахын тулд шинэчлэнэ үү.",
            fallbackMessage: "App Store-оос REFLEX аппыг шинэчилнэ үү.",
            updateUrlString: remoteConfig.appStoreUrl
        )
    }
}

#Preview {
    UpdateRequiredView()
}
