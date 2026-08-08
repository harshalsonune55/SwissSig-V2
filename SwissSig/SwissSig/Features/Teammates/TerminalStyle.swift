import SwiftUI
import UIKit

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

/// Drag a message to the right to reply to it.
///
/// A hand-rolled gesture because `swipeActions` belongs to `List`, and the room is a
/// `LazyVStack` in a `ScrollView` — the terminal layout depends on messages being plain
/// wrapping text, which a `List` row will not give.
///
/// The gesture only claims a drag that is clearly sideways. Without that test it competes
/// with the room's vertical scrolling and both feel broken.
struct SwipeToReply<Content: View>: View {
    let onReply: () -> Void
    @ViewBuilder var content: Content

    @State private var offset: CGFloat = 0
    @State private var armed = false

    /// How far to pull before letting go replies.
    private let threshold: CGFloat = 56

    var body: some View {
        content
            .offset(x: offset)
            .overlay(alignment: .leading) {
                Image(systemName: "arrowshape.turn.up.left.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(armed ? TerminalStyle.prompt : TerminalStyle.dim)
                    // Trails the message in rather than sitting still, so the pull feels
                    // connected to the thing being pulled.
                    .offset(x: -30 + offset * 0.6)
                    .opacity(Double(min(offset / threshold, 1)))
                    .allowsHitTesting(false)
            }
            .animation(.interactiveSpring(response: 0.3, dampingFraction: 0.8), value: offset)
            .gesture(
                DragGesture(minimumDistance: 18)
                    .onChanged { value in
                        // Sideways only, and rightwards only. A mostly-vertical drag is the
                        // reader scrolling and must be left alone.
                        guard abs(value.translation.width) > abs(value.translation.height) else { return }
                        let pulled = max(0, value.translation.width)
                        // Resists past the threshold so the pull has somewhere to stop.
                        offset = pulled > threshold ? threshold + (pulled - threshold) * 0.25 : pulled

                        if !armed && offset >= threshold {
                            armed = true
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        } else if armed && offset < threshold {
                            armed = false
                        }
                    }
                    .onEnded { _ in
                        if armed { onReply() }
                        armed = false
                        offset = 0
                    }
            )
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
