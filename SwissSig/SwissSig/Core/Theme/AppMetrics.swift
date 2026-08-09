import SwiftUI

/// Spacing, boundaries and control sizes, named.
///
/// The companion to `AppType`, and it exists for the same reason: this surface had drifted to
/// 26 distinct spacing numbers and 7 corner radii, none of them written down. Cards were
/// rounded at 18, 20 and 22 depending on which file drew them; a card's inner padding was 14
/// in three places and 16 in four others; "the first item's breathing room" was 8, 12 or 14.
///
/// Two groups. The **grid** is for space between things and has no meaning beyond its size.
/// The **boundaries** are named for the job they do, so a page margin is never 20 by
/// coincidence — and changing what a page margin is stays a one-line change.
enum AppMetrics {
    // MARK: - Grid
    //
    // A 4pt grid. The ad-hoc 1, 3, 7, 9, 11, 13 and 22 all round onto these.

    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32

    // MARK: - Boundaries

    /// The page's left and right margin. Everything that runs the width of a screen — a top
    /// bar, a section heading, a scroll view's content — starts here, so the page has one
    /// edge rather than several near-misses.
    static let gutter: CGFloat = 20

    /// Inside any card or grouped panel.
    static let cardPadding: CGFloat = 16

    /// A list row's vertical breathing room. Rows were at 11, which is what made a dense
    /// three-line row read as a wall rather than a list.
    static let rowPaddingV: CGFloat = 14

    /// Between one section of a page and the next.
    static let sectionGap: CGFloat = 28

    /// Clears the floating tab bar at the foot of a scrolling tab.
    ///
    /// Measured rather than guessed: on an iPhone 17 Pro the bar's capsule starts 100pt
    /// above the bottom of the screen, so 96 left the last row of "Closing soon" sitting
    /// underneath it. 128 puts a full section gap between the last content and the bar.
    static let tabBarClearance: CGFloat = 128

    // MARK: - Radii

    /// Every card and grouped panel in the app.
    static let cardRadius: CGFloat = 20

    /// Text fields and inline tinted blocks — anything a card contains rather than is.
    static let controlRadius: CGFloat = 12

    /// A list row's thumbnail. Same value as `controlRadius`, kept separate because the two
    /// answer different questions and will not always agree.
    static let thumbRadius: CGFloat = 12

    /// The feature card's artwork alone. Larger than `cardRadius` on purpose: it is a 300pt
    /// image rather than a text container, and at 20 the corners read as too tight for it.
    static let featureRadius: CGFloat = 22

    // MARK: - Controls

    /// The minimum comfortable touch target. Small chips draw smaller than this and pad out
    /// to it with `.contentShape` — a 30pt chip with a 44pt target, never a 30pt target.
    static let tapTarget: CGFloat = 44

    /// A secondary button: "Load more", "Accept", a filter chip.
    static let controlHeight: CGFloat = 40

    /// A primary call to action that owns its own row.
    static let primaryHeight: CGFloat = 48

    /// A token chip — a speciality, a tag.
    static let chipHeight: CGFloat = 32
}
