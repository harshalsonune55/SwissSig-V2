import Foundation
import Combine

struct OnboardingPage: Identifiable {
    let id = UUID()
    let systemImage: String
    let title: String
    let subtitle: String
    /// Pages that collect something take over the primary button.
    let kind: Kind
    /// Replaces the page's symbol with the rotating sphere of newsrooms. A flag rather
    /// than something inferred from `kind`, so the hero can be moved to another page
    /// without untangling it from that page's behaviour.
    let usesBrandSphere: Bool

    enum Kind {
        case informational
        case profileSetup
        case locationPermission
    }

    init(
        systemImage: String,
        title: String,
        subtitle: String,
        kind: Kind = .informational,
        usesBrandSphere: Bool = false
    ) {
        self.systemImage = systemImage
        self.title = title
        self.subtitle = subtitle
        self.kind = kind
        self.usesBrandSphere = usesBrandSphere
    }
}

@MainActor
final class OnboardingViewModel: ObservableObject {
    @Published var currentPage = 0

    // Collected on the first page.
    @Published var name = ""
    @Published var language: ReadingLanguage = .deviceDefault

    /// Set once the location step has been answered either way, so the button stops
    /// asking and moves the reader on.
    @Published private(set) var didAnswerLocation = false
    @Published private(set) var resolvedCountry: String?
    @Published private(set) var isResolvingLocation = false

    let pages: [OnboardingPage] = [
        // The hero has a page to itself: the sphere wants the room, and asking for a name
        // in front of it made the first thing the reader saw a form.
        OnboardingPage(
            systemImage: "globe",
            title: "The world's newsrooms",
            subtitle: "Headlines and video from broadcasters across every region, gathered into one feed.",
            usesBrandSphere: true
        ),
        OnboardingPage(
            systemImage: "person.text.rectangle.fill",
            title: "Let's get you set up",
            subtitle: "Tell us what to call you and which language you'd like your headlines in.",
            kind: .profileSetup
        ),
        OnboardingPage(
            systemImage: "rectangle.stack.fill",
            title: "Swipe to discover",
            subtitle: "Flick through today's headlines as a stack of cards, one story at a time."
        ),
        OnboardingPage(
            systemImage: "bookmark.fill",
            title: "Save what matters",
            subtitle: "Swipe right to save a story, left for less like it, up for the next one. Saved stories are always one tab away."
        ),
        OnboardingPage(
            systemImage: "location.circle.fill",
            title: "News from your country",
            subtitle: "Allow location and your feed switches to headlines from your own country. Only your country is ever used — never your exact position.",
            kind: .locationPermission
        ),
    ]

    var isLastPage: Bool {
        currentPage == pages.count - 1
    }

    var currentPageKind: OnboardingPage.Kind {
        pages[min(currentPage, pages.count - 1)].kind
    }

    var isAwaitingLocationAnswer: Bool {
        currentPageKind == .locationPermission && !didAnswerLocation
    }

    /// The name field is the only thing that gates progress, and only lightly.
    var canAdvanceFromProfileSetup: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var isPrimaryButtonEnabled: Bool {
        if isResolvingLocation { return false }
        if currentPageKind == .profileSetup { return canAdvanceFromProfileSetup }
        return true
    }

    var primaryButtonTitle: String {
        if isAwaitingLocationAnswer {
            return isResolvingLocation ? "Checking…" : "Use My Country"
        }
        return isLastPage ? "Get Started" : "Next"
    }

    /// Confirmation shown under the location page once the reader has answered.
    var locationStatusText: String? {
        guard currentPageKind == .locationPermission, didAnswerLocation else { return nil }
        if let resolvedCountry {
            return "Your feed will show \(countryName(for: resolvedCountry)) headlines."
        }
        return "No problem — you'll see international headlines."
    }

    func advance() {
        guard !isLastPage else { return }
        currentPage += 1
    }

    func requestLocation(using service: LocationService) async {
        isResolvingLocation = true
        resolvedCountry = await service.requestAccess()
        isResolvingLocation = false
        didAnswerLocation = true
    }

    /// Skipping past the location page still counts as answering it, so returning to
    /// the page doesn't re-prompt.
    func markLocationSkipped() {
        didAnswerLocation = true
    }

    /// Persists everything gathered during onboarding.
    func persistPreferences(to store: UserDefaultsStore) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            store.displayName = trimmed
        }
        store.languageCode = language.code
    }

    private func countryName(for code: String) -> String {
        Locale.current.localizedString(forRegionCode: code) ?? code.uppercased()
    }
}
