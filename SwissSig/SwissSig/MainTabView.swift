import SwiftUI

struct MainTabView: View {
    private enum Tab {
        case hackathons, feed, liked, notifications, profile
    }

    @StateObject private var ambient = AmbientController()
    /// Owned here because both the tab bar's badge and the notifications tab read it.
    @StateObject private var notifications = NotificationsViewModel()
    /// Hackathons is what the app is for; the news feed is the companion to it.
    @State private var selectedTab: Tab = .hackathons
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var environment: AppEnvironment
    @Namespace private var navNamespace

    var body: some View {
        Group {
            switch selectedTab {
            case .hackathons:
                HackathonsView(onProfileTapped: { select(.profile) })
            case .feed:
                FeedView(onMenuTapped: { select(.profile) })
            case .liked:
                LikedView()
            case .notifications:
                NotificationsView()
            case .profile:
                ProfileView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // The ambient wash sits behind every tab and behind the glass nav, so the bar
        // picks up and refracts the colour of the story on screen.
        .background(AmbientBackdrop(palette: ambient.palette))
        .environmentObject(ambient)
        .environmentObject(notifications)
        .safeAreaInset(edge: .bottom) { floatingNav }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            notifications.configure(apiClient: environment.apiClient)
            // One catch-up read, then the socket keeps it current. Held only while the app
            // is in front of somebody.
            await notifications.refreshBadge()
            environment.realtime.connect()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { environment.realtime.disconnect() }
        }
        .onReceive(environment.realtime.events) { event in
            if case .notification(let unread) = event { notifications.applyUnread(unread) }
        }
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

    /// A glass capsule that stretches nearly the full width, with a label under each icon.
    ///
    /// Note what is *not* here: `ignoresSafeArea`. An earlier version used it to run the
    /// bar into the home-indicator area, which drew the buttons lower than the region
    /// `safeAreaInset` had reserved for them — so the icons rendered in one place and
    /// their hit targets stayed in another, and tapping a tab did nothing.
    private var floatingNav: some View {
        GlassEffectContainer(spacing: 18) {
            HStack(spacing: 0) {
                navButton(icon: "trophy.fill", label: "Hackathons", tab: .hackathons)
                navButton(icon: "newspaper.fill", label: "News", tab: .feed)
                navButton(icon: "heart.fill", label: "Liked", tab: .liked)
                navButton(icon: "bell.fill", label: "Alerts", tab: .notifications, badge: notifications.unreadCount)
                navButton(icon: "person.fill", label: "Profile", tab: .profile)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .padding(.horizontal, 6)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
        // Inset from the edges rather than flush: the capsule needs somewhere to be a
        // capsule, and the ambient wash reads through the gap.
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
    }

    private func navButton(icon: String, label: String, tab: Tab, badge: Int = 0) -> some View {
        let isSelected = tab == selectedTab
        return Button {
            select(tab)
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .semibold))
                Text(label)
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(isSelected ? AppTheme.signalLive : AppTheme.textPrimary.opacity(0.7))
            // Equal shares of the full width rather than a fixed 50pt, so the row fills
            // the bar instead of huddling in the middle.
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background {
                if isSelected {
                    // The selected pill slides between tabs rather than fading in and out
                    // at each end.
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(.white.opacity(0.14))
                        .matchedGeometryEffect(id: "selectedTab", in: navNamespace)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            // Overlaid rather than placed in the layout, so a count appearing cannot
            // reflow the bar — the comment above about this bar's fragility still holds.
            .overlay(alignment: .topTrailing) {
                if badge > 0 {
                    Text(badge > 99 ? "99+" : "\(badge)")
                        .font(.system(size: 10, weight: .heavy))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .frame(minWidth: 17, minHeight: 17)
                        .background(AppTheme.signalBad, in: Capsule())
                        .overlay(Capsule().stroke(.black.opacity(0.35), lineWidth: 1.5))
                        .offset(x: 10, y: -2)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(NavButtonStyle())
        .accessibilityLabel(label)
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
