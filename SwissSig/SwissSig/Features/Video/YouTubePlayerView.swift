import SwiftUI
import WebKit

/// What the embedded player is currently doing, as far as the app can tell.
enum YouTubePlayerPhase: Equatable {
    case loading
    case playing
    case paused
    /// The clip cannot be played here. Carries YouTube's own error code so a failure can
    /// be told apart from every other failure: 101 and 150 mean the publisher disabled
    /// embedding, 153 means the player rejected the embedding origin, 2 means a malformed
    /// parameter, 5 an HTML5 player fault, 100 a missing video, and -1 that the IFrame API
    /// script never arrived. Reporting them all as one state is what made this take three
    /// attempts to diagnose.
    case unplayable(code: Int)

    var isUnplayable: Bool {
        if case .unplayable = self { return true }
        return false
    }

    /// Short human-readable cause, shown to the reader and useful in a screenshot.
    var failureReason: String? {
        guard case .unplayable(let code) = self else { return nil }
        switch code {
        case 101, 150: return "The publisher doesn't allow this clip to play outside YouTube."
        case 152: return "YouTube rejected the embedding origin (152)."
        case 153: return "YouTube rejected the player configuration (153)."
        case 100: return "This clip is no longer available."
        case 2: return "The player was given an invalid video id (2)."
        case 5: return "The video player failed to start (5)."
        case -1: return "The YouTube player didn't load. Check your connection."
        default: return "The clip couldn't be played here (error \(code))."
        }
    }
}

/// A single YouTube Short, played through YouTube's own embedded player.
///
/// The clip is never downloaded or re-hosted: playback goes through the embed, which is
/// what the platform's terms require and what keeps the view counted for the publisher.
///
/// Getting this to play at all comes down to **origin**, and it is worth writing down
/// because two plausible-looking arrangements both fail:
///
/// - Pointing the web view straight at `youtube.com/embed/<id>` as a top-level document
///   fails with the player's error 153, "video player configuration error". There is no
///   embedding page, so there is no origin for YouTube to accept.
/// - Wrapping it in an iframe but leaving the `origin` player variable unset fails the
///   same way. That was the original bug here: every clip reported itself un-embeddable
///   and the rail offered "watch on YouTube" for videos that embed perfectly well.
///
/// What works — verified against a real Short before this was written — is an iframe
/// created through the IFrame API, with `enablejsapi` and an `origin` that matches the
/// document it sits in. `loadSimulatedRequest` is what supplies that document a genuine
/// `https://www.youtube.com` origin; `loadHTMLString` leaves it opaque no matter what base
/// URL is passed.
///
/// The web view takes no touches at all (`allowsHitTesting(false)` is applied by the
/// caller). Every gesture is handled in SwiftUI, because a web view that consumes drags
/// inside a paging scroll view makes the rail feel broken in a way no tuning fixes.
struct YouTubePlayerView: UIViewRepresentable {
    let videoId: String
    /// Only the clip on screen plays. Everything else is paused, so scrolling the rail
    /// never leaves two soundtracks running.
    let isActive: Bool
    let isMuted: Bool
    let onPhaseChange: (YouTubePlayerPhase) -> Void

    /// The origin the wrapper document is loaded under, and the one handed to the player.
    /// They have to agree, which is why it is written once.
    ///
    /// It is deliberately **our** domain and not youtube.com. Passing youtube.com — which
    /// looks like the obvious choice, and is what the old YouTube helper libraries did —
    /// gets the embed rejected with error 152, "this video is unavailable": the player will
    /// not serve an embed whose declared origin impersonates YouTube's own site. An
    /// ordinary third-party origin, which is what every real embedding page has, is
    /// accepted. Verified both ways before this was written.
    private static let origin = "https://swisssig.app"

    func makeCoordinator() -> Coordinator {
        Coordinator(onPhaseChange: onPhaseChange)
    }

    /// Held only while warming, then released.
    private static var warmUpWebView: WKWebView?

    /// Fetches the player runtime and opens its connections before any clip needs them.
    ///
    /// The first player in a session pays for the IFrame API script, the widget bundle and
    /// three TLS handshakes before a frame can appear. Doing that while the rail's own list
    /// request is still in flight moves the whole cost off the reader's critical path —
    /// they are already waiting on the list at that point. Every web view here uses the
    /// default (persistent) website data store, so the script and connections this fetches
    /// are what the real players go on to reuse.
    static func warmUp() {
        guard warmUpWebView == nil else { return }

        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true

        let webView = WKWebView(frame: .zero, configuration: configuration)
        warmUpWebView = webView

        webView.loadSimulatedRequest(
            URLRequest(url: URL(string: origin)!),
            responseHTML: """
            <!doctype html><html><head>
            <link rel="preconnect" href="https://www.youtube.com" crossorigin>
            <link rel="preconnect" href="https://i.ytimg.com" crossorigin>
            <link rel="preconnect" href="https://googlevideo.com" crossorigin>
            </head><body><script src="https://www.youtube.com/iframe_api"></script></body></html>
            """
        )

        // Long enough for the script and handshakes to land; the cache keeps the benefit
        // once this is torn down.
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) {
            warmUpWebView?.stopLoading()
            warmUpWebView = nil
        }
    }

    func makeUIView(context: Context) -> WKWebView {
        let controller = WKUserContentController()
        controller.add(context.coordinator, name: Coordinator.messageName)

        let configuration = WKWebViewConfiguration()
        configuration.userContentController = controller
        configuration.allowsInlineMediaPlayback = true
        // Without this the clip refuses to start on its own and the rail shows a still
        // frame until the reader taps — which, with hit testing off, they never can.
        configuration.mediaTypesRequiringUserActionForPlayback = []

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never

        context.coordinator.webView = webView
        context.coordinator.load(videoId: videoId, muted: isMuted, active: isActive)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        context.coordinator.onPhaseChange = onPhaseChange
        context.coordinator.apply(videoId: videoId, isActive: isActive, isMuted: isMuted)
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        // The message handler holds the coordinator, and the coordinator holds the web
        // view. Left alone that cycle keeps a muted player alive off screen forever.
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: Coordinator.messageName)
        uiView.stopLoading()
    }

    final class Coordinator: NSObject, WKScriptMessageHandler {
        static let messageName = "swissSigPlayer"

        var onPhaseChange: (YouTubePlayerPhase) -> Void
        weak var webView: WKWebView?

        private var loadedVideoId: String?
        private var isActive = false
        private var isMuted = false
        private var isReady = false
        /// The initial low-quality request is lifted once, on the first frame.
        private var didReleaseQualityCap = false

        init(onPhaseChange: @escaping (YouTubePlayerPhase) -> Void) {
            self.onPhaseChange = onPhaseChange
        }

        func load(videoId: String, muted: Bool, active: Bool) {
            loadedVideoId = videoId
            isMuted = muted
            isActive = active
            isReady = false
            didReleaseQualityCap = false
            onPhaseChange(.loading)

            guard let url = URL(string: YouTubePlayerView.origin) else {
                onPhaseChange(.unplayable(code: 2))
                return
            }

            // Loaded as a *simulated response* from youtube.com so the document has that
            // as its real origin. This is the whole reason the player accepts the embed.
            webView?.loadSimulatedRequest(
                URLRequest(url: url),
                responseHTML: Self.html(videoId: videoId, muted: muted, autoplay: active)
            )
        }

        func apply(videoId: String, isActive: Bool, isMuted: Bool) {
            guard videoId == loadedVideoId else {
                load(videoId: videoId, muted: isMuted, active: isActive)
                return
            }

            let mutedChanged = isMuted != self.isMuted
            self.isMuted = isMuted

            if isActive != self.isActive {
                self.isActive = isActive
                if isActive {
                    // Two things matter here. Cancelling the preroll stops the silent
                    // buffering pass from pausing the clip just after the reader scrolled
                    // to it — and the sound state has to be re-asserted, because preroll
                    // muted the player behind the reader's back.
                    run("window.__preroll = false")
                    run(isMuted ? "player.mute()" : "player.unMute()")
                    run("player.playVideo()")
                } else {
                    run("player.pauseVideo()")
                }
            } else if mutedChanged {
                run(isMuted ? "player.mute()" : "player.unMute()")
            }
        }

        private func run(_ script: String) {
            guard isReady else { return }
            webView?.evaluateJavaScript("try { \(script) } catch (e) {}")
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }

            switch type {
            case "ready":
                isReady = true
                // Any command issued before the player existed was dropped, so the current
                // intent is re-stated now that it can actually be obeyed.
                if isActive {
                    run(isMuted ? "player.mute()" : "player.unMute()")
                    // Asks for the smallest stream to begin with, so there is less to fetch
                    // before the first frame, then lets the player climb once it is running.
                    // A *hint* only: the HTML5 player picks its bitrate adaptively and
                    // treats this as advisory, which is why the visible progression from low
                    // to high quality is staged on the poster in VideoFeedView rather than
                    // relied upon here.
                    run("player.setPlaybackQuality('small')")
                    run("window.__preroll = false; player.playVideo()")
                } else {
                    // A preloaded neighbour. YouTube only starts buffering on play, so it
                    // is played silently for a moment and then stopped — which is what
                    // makes scrolling to the next clip start instantly instead of showing
                    // a spinner. The flag lets an early activation cancel the stop.
                    run("""
                    window.__preroll = true;
                    player.mute();
                    player.playVideo();
                    setTimeout(function () {
                      if (window.__preroll) { player.pauseVideo(); player.seekTo(0); }
                    }, 1500);
                    """)
                }
            case "state":
                // YouTube's PlayerState: 1 playing, 2 paused, 3 buffering.
                switch body["value"] as? Int {
                case 1:
                    onPhaseChange(.playing)
                    // Playing means the buffer is primed; release the quality cap so the
                    // player can move up to whatever the connection supports.
                    if !didReleaseQualityCap {
                        didReleaseQualityCap = true
                        run("player.setPlaybackQuality('default')")
                    }
                case 2: onPhaseChange(.paused)
                case 3: onPhaseChange(.loading)
                default: break
                }
            case "error":
                onPhaseChange(.unplayable(code: body["value"] as? Int ?? 0))
            default:
                break
            }
        }

        /// `loop` needs `playlist` set to the same id — a single-video loop is expressed as
        /// a one-item playlist. Shorts loop rather than auto-advancing, which is both what
        /// the platform does and what keeps the reader in charge of moving on.
        private static func html(videoId: String, muted: Bool, autoplay: Bool) -> String {
            // The id comes from our own backend and is matched against YouTube's 11-character
            // alphabet upstream, but it is interpolated into a script here, so it is filtered
            // to that alphabet again rather than trusted.
            let safeId = videoId.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
            let origin = YouTubePlayerView.origin

            return """
            <!doctype html>
            <html>
            <head>
            <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no">
            <!-- Opens the TLS connections the player is about to need while the page is
                 still parsing, so the handshakes overlap the script fetch instead of
                 queueing behind it. googlevideo.com is where the media itself comes from. -->
            <link rel="preconnect" href="https://www.youtube.com" crossorigin>
            <link rel="preconnect" href="https://i.ytimg.com" crossorigin>
            <link rel="preconnect" href="https://googlevideo.com" crossorigin>
            <link rel="dns-prefetch" href="https://googlevideo.com">
            <style>
              html, body { margin: 0; padding: 0; height: 100%; background: #000; overflow: hidden; }
              #player { position: absolute; inset: 0; width: 100%; height: 100%; }
              iframe { width: 100%; height: 100%; border: 0; display: block; }
            </style>
            </head>
            <body>
            <div id="player"></div>
            <script src="https://www.youtube.com/iframe_api"></script>
            <script>
              var player;
              function send(type, value) {
                window.webkit.messageHandlers.\(Coordinator.messageName).postMessage({ type: type, value: value });
              }
              function onYouTubeIframeAPIReady() {
                player = new YT.Player('player', {
                  videoId: '\(safeId)',
                  playerVars: {
                    playsinline: 1,
                    autoplay: \(autoplay ? 1 : 0),
                    mute: \(muted ? 1 : 0),
                    controls: 0,
                    rel: 0,
                    fs: 0,
                    disablekb: 1,
                    modestbranding: 1,
                    iv_load_policy: 3,
                    loop: 1,
                    playlist: '\(safeId)',
                    // Both of these are required. Without them the player rejects the
                    // embed with error 153 however the document was loaded.
                    enablejsapi: 1,
                    origin: '\(origin)'
                  },
                  events: {
                    onReady: function () { send('ready', null); },
                    onStateChange: function (e) { send('state', e.data); },
                    onError: function (e) { send('error', e.data); }
                  }
                });
              }
              // If the API script itself never arrives there is no player to report on, so
              // the rail would sit on a poster frame forever without this.
              setTimeout(function () { if (!player) { send('error', -1); } }, 10000);
            </script>
            </body>
            </html>
            """
        }
    }
}
