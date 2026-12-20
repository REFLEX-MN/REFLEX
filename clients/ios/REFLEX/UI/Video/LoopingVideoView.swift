import SwiftUI
import AVFoundation
import REFLEXCore

/// Muted, autoplaying, looping video with a poster image shown while the
/// player loads and as the fallback when the URL is bad or playback fails.
///
/// Battery-sane by construction: playback pauses whenever the view
/// disappears (LazyVStack rows, gallery pages), `isActive` turns false
/// (non-current TabView page), or the app leaves the foreground. No
/// continuously repainting overlays.
struct LoopingVideoView: View {
    let url: URL
    /// Poster/fallback image (usually the item's imageUrl or first photo).
    let posterURL: String?
    /// External play gate, e.g. "this gallery page is the selected one".
    var isActive = true
    /// Gallery pages let a tap toggle the sound; covers keep taps for their
    /// own navigation action.
    var allowsSoundToggle = false
    var gravity: AVLayerVideoGravity = .resizeAspectFill

    @Environment(\.scenePhase) private var scenePhase
    @State private var controller = LoopingVideoController()

    var body: some View {
        ZStack {
            // Poster sits underneath until the first frame is ready, and is
            // all that remains if the item fails.
            if let posterURL, !posterURL.isEmpty, !controller.isReadyToPlay || controller.didFail {
                CachedImage(urlString: posterURL, highResolution: true)
            }

            if !controller.didFail {
                VideoPlayerLayerView(player: controller.player, gravity: gravity)
                    .opacity(controller.isReadyToPlay ? 1 : 0)
            }

            if allowsSoundToggle, controller.isReadyToPlay, !controller.didFail {
                soundBadge
            }
        }
        .clipped()
        .onAppear {
            controller.prepare(url: url)
            updatePlayback(visible: true)
        }
        .onDisappear {
            controller.setPlaying(false)
        }
        .onChange(of: isActive) { _, _ in
            updatePlayback(visible: true)
        }
        .onChange(of: scenePhase) { _, _ in
            updatePlayback(visible: true)
        }
    }

    private var soundBadge: some View {
        Button {
            controller.toggleMuted()
        } label: {
            // The whole page toggles sound; the badge just shows the state.
            // Floating chrome over video: Liquid Glass on iOS 26, black
            // scrim circle as the pre-26 fallback (video overlay, white ink
            // in both themes).
            Color.clear
                .contentShape(Rectangle())
                .overlay(alignment: .bottomTrailing) {
                    Group {
                        if #available(iOS 26.0, *) {
                            Image(systemName: controller.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.white)
                                .padding(8)
                                .glassEffect(.regular, in: .circle)
                        } else {
                            Image(systemName: controller.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.white)
                                .padding(8)
                                .background(Circle().fill(Color.black.opacity(0.45)))
                        }
                    }
                    .padding(Spacing.md)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(controller.isMuted ? "Дуу асаах" : "Дуу хаах")
    }

    private func updatePlayback(visible: Bool) {
        controller.setPlaying(visible && isActive && scenePhase != .background)
    }
}

/// Owns the AVPlayer, loops by seeking back to zero at end, tracks readiness
/// and failure for the poster crossfade.
@MainActor
@Observable
final class LoopingVideoController {
    let player = AVPlayer()
    var isReadyToPlay = false
    var didFail = false
    var isMuted = true

    private var currentURL: URL?
    private var statusObservation: NSKeyValueObservation?
    // Removed from deinit (nonisolated); NotificationCenter removal is
    // thread-safe.
    nonisolated(unsafe) private var endObserver: NSObjectProtocol?
    private var shouldPlay = false

    func prepare(url: URL) {
        guard currentURL != url else { return }
        currentURL = url
        isReadyToPlay = false
        didFail = false

        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        player.isMuted = true
        isMuted = true
        // Looping video never needs to stall the audio session or keep the
        // pipeline hot at full rate ambitions; default policies are fine.
        player.actionAtItemEnd = .none

        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            let status = item.status
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch status {
                case .readyToPlay:
                    self.isReadyToPlay = true
                    if self.shouldPlay { self.player.play() }
                case .failed:
                    self.didFail = true
                    self.player.pause()
                default:
                    break
                }
            }
        }

        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification,
            object: item,
            queue: .main
        ) { [weak player] _ in
            player?.seek(to: .zero)
            player?.play()
        }
    }

    func setPlaying(_ playing: Bool) {
        shouldPlay = playing
        if playing, !didFail {
            player.play()
        } else {
            player.pause()
        }
    }

    func toggleMuted() {
        isMuted.toggle()
        player.isMuted = isMuted
    }

    deinit {
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
    }
}

/// AVPlayerLayer host; plain layer, no AVKit controls chrome.
private struct VideoPlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    let gravity: AVLayerVideoGravity

    final class LayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = gravity
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) {
        view.playerLayer.videoGravity = gravity
        if view.playerLayer.player !== player {
            view.playerLayer.player = player
        }
    }
}
