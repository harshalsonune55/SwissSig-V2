import SwiftUI
import UIKit

struct MainTabView: View {
    private enum Tab {
        case feed, hackathons, liked, disliked, profile
    }

    @StateObject private var ambient = AmbientController()
    @State private var selectedTab: Tab = .feed
    @Namespace private var navNamespace

    var body: some View {
        Group {
            switch selectedTab {
            case .feed:
                FeedView(onMenuTapped: { select(.profile) })
            case .hackathons:
                HackathonsView()
            case .liked:
                LikedView()
            case .disliked:
                DislikedView()
            case .profile:
                ProfileView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // The ambient wash sits behind every tab and behind the glass nav, so the bar
        // picks up and refracts the colour of the story on screen.
        .background(AmbientBackdrop(palette: ambient.palette))
        .environmentObject(ambient)
        .safeAreaInset(edge: .bottom) { floatingNav }
        .onAppear {
            NotificationScheduler.requestAuthorization()
            // Fetches YouTube's player runtime and opens its connections now, while the
            // reader is on the card deck. By the time they reach the video tab the whole
            // cold-start cost — script, player bundle, three TLS handshakes — is already
            // paid, which is most of the wait before the first frame.
            YouTubePlayerView.warmUp()
        }
    }

    private func select(_ tab: Tab) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
            selectedTab = tab
        }
    }

    /// Edge to edge rather than a floating capsule: the bar spans the full width and runs
    /// into the home-indicator area, so the buttons sit on one continuous surface instead
    /// of an island with dead space either side.
    private var floatingNav: some View {
        GlassEffectContainer(spacing: 18) {
            HStack(spacing: 0) {
                navButton(icon: "house.fill", tab: .feed)
                navButton(icon: "trophy.fill", tab: .hackathons)
                navButton(icon: "heart.fill", tab: .liked)
                navButton(icon: "hand.thumbsdown.fill", tab: .disliked)
                navButton(icon: "person.fill", tab: .profile)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 8)
            // The bar's own bottom padding is the home indicator's clearance. Reading it
            // from the safe area rather than hard-coding keeps it right on devices that
            // have no indicator at all, where a fixed inset would leave a gap.
            .padding(.bottom, max(bottomSafeInset, 8))
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 0))
        }
        // Only the bottom edge — the sides are already flush, and ignoring the top would
        // let the bar slide up under the content it is supposed to sit below.
        .ignoresSafeArea(edges: .bottom)
    }

    /// The home indicator's height, or zero on devices without one.
    private var bottomSafeInset: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow?.safeAreaInsets.bottom }
            .max() ?? 0
    }

    private func navButton(icon: String, tab: Tab) -> some View {
        let isSelected = tab == selectedTab
        return Button {
            select(tab)
        } label: {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(isSelected ? AppTheme.textPrimary : AppTheme.textPrimary.opacity(0.65))
                // Equal shares of the full width rather than a fixed 50pt, so the row
                // fills the bar instead of huddling in the middle.
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background {
                    if isSelected {
                        // The selected pill is its own piece of glass that slides
                        // between tabs, merging with the bar around it.
                        Capsule()
                            .fill(.white.opacity(0.18))
                            .overlay(Capsule().stroke(.white.opacity(0.25), lineWidth: 1))
                            .matchedGeometryEffect(id: "selectedTab", in: navNamespace)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(NavButtonStyle())
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

private struct NavButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}
