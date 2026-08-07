import SwiftUI

struct OnboardingPageView<Accessory: View>: View {
    let page: OnboardingPage
    let isActive: Bool
    /// Broadcasters shown on the sphere, with their logos once they have been fetched.
    var newsrooms: [Newsroom] = Newsroom.builtIn
    /// Confirmation shown after a permission on this page has been answered.
    var footnote: String?
    /// Extra controls a page can put under its copy — the name and language fields.
    @ViewBuilder var accessory: () -> Accessory

    @State private var iconAppeared = false
    @State private var textAppeared = false

    /// The sphere shares its page with the name field and the language chips, so it is
    /// sized to leave those room rather than to fill the space a plain icon page has.
    private var sphereDiameter: CGFloat {
        page.kind == .profileSetup ? 230 : 280
    }

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            if page.usesBrandSphere {
                // Only built while the page is on screen: it animates every frame, and
                // leaving three of them ticking inside the paging TabView is wasted work.
                if isActive {
                    NewsSphereView(newsrooms: newsrooms, diameter: sphereDiameter)
                        .scaleEffect(iconAppeared ? 1 : 0.7)
                        .opacity(iconAppeared ? 1 : 0)
                        .transition(.opacity)
                } else {
                    Color.clear.frame(width: sphereDiameter, height: sphereDiameter)
                }
            } else {
                Image(systemName: page.systemImage)
                    .font(.system(size: page.kind == .profileSetup ? 56 : 84, weight: .light))
                    .foregroundStyle(AppTheme.textPrimary)
                    .symbolRenderingMode(.hierarchical)
                    .scaleEffect(iconAppeared ? 1 : 0.55)
                    .opacity(iconAppeared ? 1 : 0)
            }

            VStack(spacing: 12) {
                Text(page.title)
                    .font(.title)
                    .fontWeight(.bold)
                    .foregroundStyle(AppTheme.textPrimary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                Text(page.subtitle)
                    .font(.body)
                    .foregroundStyle(AppTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    // Wraps instead of truncating: the sphere leaves this page less
                    // vertical room, and without it the copy was cut off mid-word.
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 32)
            }
            .opacity(textAppeared ? 1 : 0)
            .offset(y: textAppeared ? 0 : 16)

            accessory()
                .opacity(textAppeared ? 1 : 0)
                .offset(y: textAppeared ? 0 : 16)

            if let footnote {
                Label(footnote, systemImage: "checkmark.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(AppTheme.signalGood)
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 32)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            Spacer()
            Spacer()
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: footnote)
        .onChange(of: isActive, initial: true) { _, active in
            if active {
                iconAppeared = false
                textAppeared = false
                withAnimation(.spring(response: 0.55, dampingFraction: 0.7).delay(0.05)) {
                    iconAppeared = true
                }
                withAnimation(.spring(response: 0.5, dampingFraction: 0.8).delay(0.16)) {
                    textAppeared = true
                }
            } else {
                iconAppeared = false
                textAppeared = false
            }
        }
    }
}

extension OnboardingPageView where Accessory == EmptyView {
    init(
        page: OnboardingPage,
        isActive: Bool,
        newsrooms: [Newsroom] = Newsroom.builtIn,
        footnote: String? = nil
    ) {
        self.init(page: page, isActive: isActive, newsrooms: newsrooms, footnote: footnote) { EmptyView() }
    }
}
