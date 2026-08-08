import SwiftUI

/// The discussion room's typography.
///
/// Kept here rather than in `AppTheme`, which is colours only. Putting the app's first
/// typography constants into the shared theme would open a "we now have a type scale"
/// question that has nothing to do with this feature — every other screen writes its fonts
/// inline, and this is one screen's deliberate exception.
///
/// No font asset is needed: `design: .monospaced` resolves to SF Mono, which ships with the
/// system.
enum TerminalStyle {
    static let body = Font.system(size: 13, weight: .regular, design: .monospaced)
    static let meta = Font.system(size: 11, weight: .semibold, design: .monospaced)
    static let input = Font.system(size: 14, weight: .regular, design: .monospaced)

    /// The prompt green. Reuses the app's existing "good" signal rather than introducing a
    /// terminal-specific colour for one screen.
    static let prompt = AppTheme.signalGood
    static let dim = Color(hex: 0x6F7A6F)

    /// A short, stable handle from a display name: "Ada Lovelace" -> "ada". Purely
    /// decorative — the real name is right next to it.
    static func handle(for name: String) -> String {
        let cleaned = name.lowercased().filter { $0.isLetter || $0.isNumber || $0 == " " }
        let first = cleaned.split(separator: " ").first.map(String.init) ?? "guest"
        return String(first.prefix(12))
    }
}

/// The block cursor that blinks at an empty prompt.
///
/// The one flourish in the room. Deliberately not a typewriter reveal on messages: that
/// would delay reading real content for decoration, and it looks broken on a fast scroll.
struct TerminalCursor: View {
    @State private var on = true

    var body: some View {
        Rectangle()
            .fill(TerminalStyle.prompt)
            .frame(width: 8, height: 15)
            .opacity(on ? 1 : 0)
            .animation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true), value: on)
            .onAppear { on = false }
            // Load-bearing. A bare Rectangle takes touches, and this once sat inside the
            // composer's HStack where it rendered at the far right of the field — so
            // tapping the obvious empty area of the composer hit the cursor instead of the
            // text field, the field never focused, and no second message could be typed.
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
