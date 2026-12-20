import SwiftUI
import REFLEXCore

/// Full-screen blocking gate for the admin app, shown when this build is
/// below `adminMinimumAppVersion` and `adminForceUpdate` is on. Old admin
/// builds must not keep writing to the live shop.
struct AdminUpdateRequiredView: View {
    private var remoteConfig = RemoteConfigService.shared

    var body: some View {
        UpdateRequiredScreen(
            badge: "ADMIN",
            message: "Админ аппын энэ хувилбар хуучирсан тул үргэлжлүүлэн ашиглахын тулд шинэчлэнэ үү.",
            fallbackMessage: "Шинэ хувилбарыг суулгахын тулд хөгжүүлэгчтэй холбогдоно уу.",
            updateUrlString: remoteConfig.adminUpdateUrl
        )
    }
}

#Preview {
    AdminUpdateRequiredView()
}
