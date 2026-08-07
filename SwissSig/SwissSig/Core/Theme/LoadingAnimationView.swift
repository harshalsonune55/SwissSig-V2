import SwiftUI
import AVFoundation
import UIKit

/// The app's loading indicator: a looping video of the SwissSig spinner.
///
/// The artwork is white on solid black, so it is composited with `.screen` rather than
/// drawn as-is. Under that blend black leaves the backdrop untouched and white shows
/// through, which gives the animation a transparent background it does not actually have —
/// H.264 carries no alpha channel. That matters because the feed sits on the ambient wash
/// rather than on flat black, and an opaque 9:16 rectangle would read as a hole in it.
///
/// The spinner occupies only the middle of a 1080×1920 frame, so `artworkScale` blows the
/// frame up past the requested size and lets the surrounding (now invisible) black fall
/// outside it. Without that the mark renders about a seventh of the size asked for.
struct LoadingAnimationView: View {
    /// Diameter of the visible mark, not of the video frame.
    var size: CGFloat = 64
    /// Diagnostic escape hatch: draws the raw frame, uncropped and unblended.
    var showsRawFrame = false

    /// Ratio of the source frame's width to the mark drawn inside it.
    private let artworkScale: CGFloat = 6.5

    var body: some View {
        LoopingVideoView(resource: "LoadingAnimation", extension: "mp4", screenBlended: !showsRawFrame)
            .frame(
                width: size * (showsRawFrame ? 1 : artworkScale),
                height: size * (showsRawFrame ? 1 : artworkScale) * (1920.0 / 1080.0)
            )
            // Confines it to the space the caller asked for, so it lays out as a `size`
            // square however large the underlying frame is.
            .frame(width: size, height: showsRawFrame ? size * (1920.0 / 1080.0) : size)
            .clipped()
            .allowsHitTesting(false)
            .accessibilityLabel("Loading")
    }
}

/// Plays a bundled video on a loop, muted, with no controls or interaction.
///
/// `VideoPlayer` is not used because it brings transport controls and its own background;
/// this is a decorative layer, not a player.
private struct LoopingVideoView: UIViewRepresentable {
    let resource: String
    let `extension`: String
    /// Composites the layer with screen blending so the artwork's solid black background
    /// falls away. Applied on the `CALayer` rather than with SwiftUI's `.blendMode`, which
    /// has no effect on a UIKit-backed layer — the player is composited separately and the
    /// modifier silently does nothing.
    let screenBlended: Bool

    func makeUIView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.backgroundColor = .clear

        guard let url = Bundle.main.url(forResource: resource, withExtension: `extension`) else {
            return view
        }

        let item = AVPlayerItem(url: url)
        let player = AVQueuePlayer(playerItem: item)
        player.isMuted = true
        // Nothing here should interrupt or duck whatever the reader is already listening
        // to, and a spinner has no audio anyway.
        player.actionAtItemEnd = .none
        player.preventsDisplaySleepDuringVideoPlayback = false

        // Held on the coordinator: AVPlayerLooper stops looping the moment it is released.
        context.coordinator.looper = AVPlayerLooper(player: player, templateItem: item)
        context.coordinator.player = player

        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        if screenBlended {
            view.playerLayer.compositingFilter = "screenBlendMode"
        }
        player.play()

        return view
    }

    func updateUIView(_ uiView: PlayerView, context: Context) {}

    static func dismantleUIView(_ uiView: PlayerView, coordinator: Coordinator) {
        coordinator.player?.pause()
        uiView.playerLayer.player = nil
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var player: AVQueuePlayer?
        var looper: AVPlayerLooper?
    }

    /// A view whose backing layer *is* the player layer, so it resizes with the view
    /// instead of needing its frame kept in sync by hand.
    final class PlayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }

        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

#Preview {
    VStack(spacing: 40) {
        LoadingAnimationView(size: 44)
        LoadingAnimationView(size: 64)
        LoadingAnimationView(size: 96)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(AppTheme.background)
    .preferredColorScheme(.dark)
}
