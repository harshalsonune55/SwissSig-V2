import SwiftUI

/// The red heart that pops when a story is liked. Driven by an id rather than a bool so
/// that liking twice in quick succession restarts the animation instead of ignoring the
/// second like.
struct LikeBurstView: View {
    let trigger: UUID

    @State private var scale: CGFloat = 0.3
    @State private var opacity: Double = 0
    @State private var ringScale: CGFloat = 0.4
    @State private var ringOpacity: Double = 0

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color(hex: 0xFF3B5C).opacity(0.65), lineWidth: 6)
                .frame(width: 150, height: 150)
                .scaleEffect(ringScale)
                .opacity(ringOpacity)

            Image(systemName: "heart.fill")
                .font(.system(size: 116, weight: .bold))
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color(hex: 0xFF5A78), Color(hex: 0xE01236)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .shadow(color: Color(hex: 0xFF1744).opacity(0.7), radius: 26)
                .scaleEffect(scale)
                .opacity(opacity)
        }
        .allowsHitTesting(false)
        .task(id: trigger) {
            await play()
        }
    }

    private func play() async {
        scale = 0.3
        opacity = 0
        ringScale = 0.4
        ringOpacity = 0

        withAnimation(.spring(response: 0.32, dampingFraction: 0.52)) {
            scale = 1.15
            opacity = 1
        }
        withAnimation(.easeOut(duration: 0.55)) {
            ringScale = 1.5
            ringOpacity = 0.9
        }

        try? await Task.sleep(for: .milliseconds(360))

        withAnimation(.easeOut(duration: 0.35)) {
            ringOpacity = 0
        }
        withAnimation(.easeIn(duration: 0.28)) {
            scale = 0.75
            opacity = 0
        }
    }
}

#Preview {
    ZStack {
        Color.black
        LikeBurstView(trigger: UUID())
    }
    .ignoresSafeArea()
}
