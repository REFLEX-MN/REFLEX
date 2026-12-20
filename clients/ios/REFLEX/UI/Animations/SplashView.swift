import SwiftUI
import REFLEXCore

struct LaunchCoverView: View {
    var body: some View {
        ZStack {
            Color.backgroundPrimary
                .ignoresSafeArea()

            ReflexWordmark(size: 40)
        }
    }
}

struct SplashView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        LaunchCoverView()
        .onAppear {
            // Launch D, Irmuun's wording: "few seconds reflex is shown then
            // done simple" — hold the wordmark on black, one plain fade out.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                guard appState.isShowingSplash else { return }
                withAnimation(.easeOut(duration: 0.3)) {
                    appState.isShowingSplash = false
                }
            }
        }
    }
}

#Preview {
    SplashView()
        .environment(AppState())
}
