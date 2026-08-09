import SwiftUI

/// The app's type scale, as roles rather than sizes.
///
/// Before this existed, hierarchy was set at ~136 individual call sites and drifted into 17
/// distinct sizes — nine of them between 9pt and 17pt. The same field appeared at three
/// different sizes on three screens, and 22pt bold was simultaneously the screen title, the
/// section heading and the feature card title, so none of the three led.
///
/// A call site asks for `AppType.rowTitle`, never for "16 semibold". That is the whole point:
/// the next person adding a list row gets the same answer as the last one without having to
/// look up what the last one chose.
///
/// **Which colour goes with which role.** Size alone does not carry hierarchy here — the
/// three text tiers in `AppTheme` do the other half of the work, and they mean:
///
/// - `textPrimary` — the thing itself: titles, values, prose the reader came for.
/// - `textSecondary` — supporting copy: subtitles, headlines, explanatory paragraphs.
/// - `textTertiary` — metadata only: timestamps, counts, separators, inactive glyphs.
///
/// Two adjacent lines of the same size must never rely on colour alone to separate them.
/// Change the role, or accept that they read as one block.
///
/// **Dynamic Type.** These are fixed sizes, matching what the app already did. Only a handful
/// of styles honoured Dynamic Type before, and the feature carousel depends on a title
/// occupying exactly two lines. Centralising here is what makes adopting it later a change to
/// this one file — `.system(size:weight:)` becomes `.system(size:weight:design:)` paired with
/// `relativeTo:` — rather than a sweep of every screen.
enum AppType {
    // MARK: - Headings
    //
    // A clear step between each, so a glance is enough to tell which level something is on.

    /// The largest text in the app. The feature card's title, and nothing else — it is the
    /// anchor of the hackathons page and has to win against a 300pt photograph beneath it.
    static let cardTitle = Font.system(size: 22, weight: .bold)

    /// A section heading down a page: "Ending soon", "Open for entries".
    ///
    /// Semibold rather than bold. At bold it was a second shout on a page whose loudest
    /// thing should be the poster; the size alone is enough to rank it.
    static let sectionTitle = Font.system(size: 20, weight: .semibold)

    /// Titles a block rather than a page — a card's section label, an empty state's headline,
    /// a screen label in a top bar.
    ///
    /// Deliberately only 1pt from `rowTitle`: this labels a *group*, that labels an *item*,
    /// and the two never sit on the same line. Every other step in the scale is at least 2pt.
    static let heading = Font.system(size: 17, weight: .semibold)

    // MARK: - Content

    /// The subject of a list row: a hackathon's name, a person's name, a notification's
    /// headline. The most-read size in the app.
    static let rowTitle = Font.system(size: 16, weight: .semibold)

    /// The one fact a card is built around — the prize in the feature card's frosted row.
    /// Same size as `rowTitle`, heavier, because here it is the primary line rather than a
    /// supporting one.
    static let strong = Font.system(size: 16, weight: .bold)

    /// Prose meant to be read at length: a bio, a contact value, an empty state's message.
    static let body = Font.system(size: 15, weight: .regular)

    /// Any button's label, from a capsule CTA to a filter chip.
    static let button = Font.system(size: 15, weight: .semibold)

    /// The line under a title: a deadline, a headline, a subtitle. Pair with `textSecondary`.
    static let subhead = Font.system(size: 13, weight: .regular)

    /// Names a value rather than being one — a field label, a token chip, a small notice.
    static let label = Font.system(size: 13, weight: .semibold)

    /// A number that has to be found quickly inside a dense row — the prize on a compact row.
    static let labelStrong = Font.system(size: 13, weight: .heavy)

    /// Metadata: timestamps, counts, separators. Pair with `textTertiary`.
    static let caption = Font.system(size: 12, weight: .regular)

    /// The all-caps line above a title. Set with `.tracking(0.6)` at the call site — uppercase
    /// needs the extra letter spacing, and reads a size larger than it measures because of it.
    static let eyebrow = Font.system(size: 12, weight: .heavy)

    /// A status pill: "Connected", "Requested".
    static let badge = Font.system(size: 11, weight: .heavy)

    // MARK: - Glyphs
    //
    // SF Symbols were the worst of the drift — chevrons appeared at 15, 11 and 11pt, and the
    // same "open link" arrow at 11 and 10. Three roles cover every icon in the app.

    /// An icon that accompanies text: a chevron, a chip's leading symbol, a metadata marker.
    static let glyphSmall = Font.system(size: 12, weight: .semibold)

    /// An icon that *is* the control: a heart, a terminal, a send arrow.
    static let glyph = Font.system(size: 15, weight: .semibold)

    /// The large symbol above an empty state's title.
    static let glyphHero = Font.system(size: 40, weight: .regular)
}
