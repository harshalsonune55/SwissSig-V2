import Foundation

final class UserDefaultsStore {
    private let hasSeenOnboardingKey = "hasSeenOnboarding"
    private let countryCodeKey = "feedCountryCode"
    private let didRequestLocationKey = "didRequestLocationAccess"
    private let seenArticleIDsKey = "seenArticleIDs"
    private let seenVideoIDsKey = "seenVideoIDs"
    private let likedHackathonIDsKey = "likedHackathonIDs"
    /// Superseded by `likedHackathonIDsKey`. Read once so anything saved under the old
    /// swipe-to-apply model carries over rather than silently disappearing.
    private let legacyAppliedHackathonIDsKey = "appliedHackathonIDs"
    private let displayNameKey = "displayName"
    private let languageCodeKey = "readingLanguageCode"
    private let avatarIndexKey = "avatarIndex"
    private let cachedUserKey = "cachedUser"
    private let likedHackathonsKey = "likedHackathons"

    /// Cap on the remembered "already shown" history. Large enough that a reader will
    /// not see a repeat in normal use, small enough to keep UserDefaults small.
    private let seenArticleIDLimit = 2000
    /// Smaller than the article history because the video catalogue is smaller: remember
    /// too many and the rail runs out of clips it is willing to show.
    private let seenVideoIDLimit = 600

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var hasSeenOnboarding: Bool {
        get { defaults.bool(forKey: hasSeenOnboardingKey) }
        set { defaults.set(newValue, forKey: hasSeenOnboardingKey) }
    }

    /// ISO-3166-1 alpha-2 code resolved from the device's location, or nil if the
    /// reader declined location access.
    var countryCode: String? {
        get { defaults.string(forKey: countryCodeKey) }
        set { defaults.set(newValue, forKey: countryCodeKey) }
    }

    /// Whether the location prompt has already been shown once during onboarding.
    var didRequestLocation: Bool {
        get { defaults.bool(forKey: didRequestLocationKey) }
        set { defaults.set(newValue, forKey: didRequestLocationKey) }
    }

    /// Name the reader gave during onboarding.
    var displayName: String? {
        get { defaults.string(forKey: displayNameKey) }
        set { defaults.set(newValue, forKey: displayNameKey) }
    }

    /// ISO 639-1 code of the language the reader wants headlines in.
    var languageCode: String? {
        get { defaults.string(forKey: languageCodeKey) }
        set { defaults.set(newValue, forKey: languageCodeKey) }
    }

    /// Chosen illustrated avatar. Nil means "derive one from the account".
    var avatarIndex: Int? {
        get {
            let stored = defaults.integer(forKey: avatarIndexKey)
            return stored == 0 ? nil : stored
        }
        set { defaults.set(newValue ?? 0, forKey: avatarIndexKey) }
    }

    /// Last known profile for the signed-in reader, so their name and email are on screen
    /// immediately at launch instead of only after `/me` answers.
    var cachedUser: User? {
        get {
            guard let data = defaults.data(forKey: cachedUserKey) else { return nil }
            return try? JSONDecoder().decode(User.self, from: data)
        }
        set {
            guard let newValue, let data = try? JSONEncoder().encode(newValue) else {
                defaults.removeObject(forKey: cachedUserKey)
                return
            }
            defaults.set(data, forKey: cachedUserKey)
        }
    }

    /// Wipes everything tied to the person who was signed in, leaving device-level choices
    /// (onboarding completion, chosen region and language) in place. Called on logout so a
    /// shared phone does not carry one reader's history into the next reader's session.
    func clearAccountData() {
        for key in [
            cachedUserKey, seenArticleIDsKey, seenVideoIDsKey, displayNameKey, avatarIndexKey,
            likedHackathonIDsKey, legacyAppliedHackathonIDsKey, likedHackathonsKey,
        ] {
            defaults.removeObject(forKey: key)
        }
    }

    /// IDs of every article already put in front of the reader, oldest first, so the
    /// feed never shows the same story twice — including across app launches.
    /// Clips already put in front of the reader, oldest first, so the rail does not replay
    /// the same Short on the next scroll or the next launch.
    /// Hackathons the reader has liked, so the heart survives relaunching.
    /// The liked listings themselves, not just their ids.
    ///
    /// Ids alone were enough while the only screen that showed them was the hackathons tab,
    /// which had the listings in memory anyway. They are not enough for a Liked tab, and
    /// they were quietly lossy even before that: the ids were resolved against listings
    /// seen this session, so after a relaunch a liked hackathon stayed hidden until the
    /// reader happened to scroll past it again.
    var likedHackathons: [Hackathon] {
        get {
            guard let data = defaults.data(forKey: likedHackathonsKey) else { return [] }
            return (try? JSONDecoder().decode([Hackathon].self, from: data)) ?? []
        }
        set {
            guard let data = try? JSONEncoder().encode(newValue) else { return }
            defaults.set(data, forKey: likedHackathonsKey)
            // Kept in step so the id list stays the single source of "is this liked".
            defaults.set(newValue.map(\.id), forKey: likedHackathonIDsKey)
        }
    }

    var likedHackathonIDs: [String] {
        get {
            if let stored = defaults.stringArray(forKey: likedHackathonIDsKey) { return stored }
            // First read after the change from swipe-to-apply: carry the old list across.
            let legacy = defaults.stringArray(forKey: legacyAppliedHackathonIDsKey) ?? []
            if !legacy.isEmpty { defaults.set(legacy, forKey: likedHackathonIDsKey) }
            return legacy
        }
        set { defaults.set(newValue, forKey: likedHackathonIDsKey) }
    }

    var seenVideoIDs: [String] {
        get { defaults.stringArray(forKey: seenVideoIDsKey) ?? [] }
        set {
            let trimmed = newValue.count > seenVideoIDLimit
                ? Array(newValue.suffix(seenVideoIDLimit))
                : newValue
            defaults.set(trimmed, forKey: seenVideoIDsKey)
        }
    }

    var seenArticleIDs: [String] {
        get { defaults.stringArray(forKey: seenArticleIDsKey) ?? [] }
        set {
            let trimmed = newValue.count > seenArticleIDLimit
                ? Array(newValue.suffix(seenArticleIDLimit))
                : newValue
            defaults.set(trimmed, forKey: seenArticleIDsKey)
        }
    }
}
