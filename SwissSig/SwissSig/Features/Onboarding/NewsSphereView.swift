import SwiftUI

/// A rotating sphere of newsroom marks.
///
/// The reference for this was a React component built on CSS 3D transforms; this is the
/// same idea rebuilt natively, because the app is SwiftUI and a web view for a decorative
/// hero would cost far more than the effect is worth.
///
/// Points are placed with a Fibonacci spiral rather than a latitude/longitude grid, which
/// is what keeps them evenly spread instead of bunching at the poles. Each is rotated,
/// projected with perspective, and drawn smaller, dimmer and behind its neighbours the
/// further away it is — depth is entirely a function of the projected z.
struct NewsSphereView: View {
    var newsrooms: [Newsroom] = Newsroom.builtIn
    var diameter: CGFloat = 260
    /// Whether the reader can turn the sphere by dragging it.
    ///
    /// Off by default, and off in onboarding, because the sphere fills the middle of a
    /// *paging* screen: its drag gesture swallowed the page swipe, so anyone who started
    /// their swipe on the globe — which is most of the screen — spun it instead of moving
    /// to the next page and the rest of onboarding was unreachable. Auto-rotation still
    /// runs; only the gesture is withheld.
    var isInteractive: Bool = false
    /// Radians per second when nobody is touching it.
    var autoRotateSpeed: Double = 0.22
    /// How far a drag turns the sphere, in radians per point.
    var dragSensitivity: Double = 0.008
    /// Per-second retention of flick momentum. Lower stops sooner.
    var momentumDecay: Double = 0.12

    @State private var yaw: Double = 0
    @State private var pitch: Double = -0.15
    @State private var velocity = CGSize.zero
    @State private var lastTranslation = CGSize.zero
    @State private var isDragging = false
    @State private var lastFrame: TimeInterval?

    /// Distance of the virtual camera, in units of the radius. Larger is flatter.
    private let perspective: Double = 2.6
    private let tileSize: CGFloat = 48

    /// Comfortably less than half the frame, because perspective pushes tiles *outside* the
    /// sphere's nominal radius: the widest projected point sits at about 1.08 radii, and a
    /// tile is drawn around it. At radius = diameter/2 the outermost marks were clipped off
    /// by the page above; this leaves room for the projection and the tile both.
    private var radius: CGFloat {
        (diameter / 2 - tileSize * 0.62) / 1.09
    }

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { _, _ in
                // Drawing is done with real views below; Canvas is only here to give the
                // timeline something to tick. See `tiles`.
            }
            .frame(width: 0, height: 0)
            .overlay { tiles }
            .onChange(of: timeline.date) { _, date in
                advance(to: date.timeIntervalSinceReferenceDate)
            }
        }
        .frame(width: diameter, height: diameter)
        .contentShape(Rectangle())
        .gesture(isInteractive ? dragGesture : nil)
        // Nothing to hit when it is decorative, so the paging scroll view gets every touch.
        .allowsHitTesting(isInteractive)
        .accessibilityLabel("Newsrooms SwissSig follows")
        .accessibilityHidden(true)
    }

    private var tiles: some View {
        ZStack {
            ForEach(Array(newsrooms.enumerated()), id: \.element.id) { index, newsroom in
                let point = projected(index: index)

                tile(for: newsroom, depth: point.depth)
                    .scaleEffect(point.scale)
                    .offset(x: point.x, y: point.y)
                    // Painter's order: what is further away is drawn first.
                    .zIndex(point.depth)
            }
        }
        .frame(width: diameter, height: diameter)
    }

    /// A newsroom's own logo, with its typographic mark standing in until the image
    /// arrives — and permanently, for any channel whose picture could not be read.
    private func tile(for newsroom: Newsroom, depth: Double) -> some View {
        // Fades and softens towards the back so the sphere reads as a volume rather than
        // a flat scatter of chips.
        let front = (depth + 1) / 2

        return AsyncImage(url: newsroom.logoURL, transaction: Transaction(animation: .easeIn(duration: 0.25))) { phase in
            switch phase {
            case .success(let image):
                image
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            default:
                markPlaceholder(newsroom.mark)
            }
        }
        .frame(width: tileSize, height: tileSize)
        .clipShape(Circle())
        // Logos are supplied on white or transparent backgrounds of every shape, so each
        // sits on its own disc — without it the marks dissolve into the black page.
        .background(Circle().fill(.white))
        .overlay(Circle().stroke(.white.opacity(0.35), lineWidth: 1))
        .opacity(0.35 + 0.65 * front)
        .blur(radius: (1 - front) * 1.4)
    }

    private func markPlaceholder(_ mark: String) -> some View {
        Text(mark)
            .font(.system(size: 11, weight: .heavy, design: .rounded))
            .foregroundStyle(.black.opacity(0.75))
            .minimumScaleFactor(0.5)
            .lineLimit(1)
            .padding(.horizontal, 5)
            .frame(width: tileSize, height: tileSize)
            .background(Circle().fill(Color(hex: 0xE8E8E8)))
    }

    /// Fibonacci sphere point for `index`, rotated by the current yaw and pitch and
    /// projected onto the screen.
    private func projected(index: Int) -> (x: CGFloat, y: CGFloat, scale: CGFloat, depth: Double) {
        let count = Double(max(newsrooms.count, 2))
        let i = Double(index)

        // Evenly spaced latitudes, with the golden angle spinning each step round.
        let y0 = 1 - (i / (count - 1)) * 2
        let ringRadius = (1 - y0 * y0).squareRoot()
        let goldenAngle = Double.pi * (3 - 5.0.squareRoot())
        let theta = goldenAngle * i

        let x0 = cos(theta) * ringRadius
        let z0 = sin(theta) * ringRadius

        // Yaw about the vertical axis, then pitch about the horizontal one.
        let x1 = x0 * cos(yaw) + z0 * sin(yaw)
        let z1 = -x0 * sin(yaw) + z0 * cos(yaw)
        let y2 = y0 * cos(pitch) - z1 * sin(pitch)
        let z2 = y0 * sin(pitch) + z1 * cos(pitch)

        // Perspective divide: nearer points spread out and grow.
        let scale = perspective / (perspective - z2)

        return (
            x: CGFloat(x1 * scale) * radius,
            y: CGFloat(y2 * scale) * radius,
            scale: CGFloat(0.55 + 0.45 * scale),
            depth: z2
        )
    }

    private func advance(to now: TimeInterval) {
        defer { lastFrame = now }
        guard let last = lastFrame else { return }

        // Elapsed time rather than a fixed step, so the sphere turns at the same rate
        // whatever the display is doing and never jumps after the app was backgrounded.
        let delta = min(now - last, 1.0 / 20)
        guard delta > 0 else { return }

        if isDragging { return }

        if abs(velocity.width) > 0.01 || abs(velocity.height) > 0.01 {
            yaw += Double(velocity.width) * dragSensitivity
            pitch += Double(velocity.height) * dragSensitivity
            // Exponential decay, framed per second so it is frame-rate independent.
            let retained = pow(momentumDecay, delta)
            velocity.width *= retained
            velocity.height *= retained
        } else {
            yaw += autoRotateSpeed * delta
        }

        // Stops the reader tipping the sphere past its poles and seeing it invert.
        pitch = min(max(pitch, -.pi / 3), .pi / 3)
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                isDragging = true
                let deltaX = value.translation.width - lastTranslation.width
                let deltaY = value.translation.height - lastTranslation.height
                lastTranslation = value.translation

                yaw += Double(deltaX) * dragSensitivity
                pitch += Double(deltaY) * dragSensitivity
                pitch = min(max(pitch, -.pi / 3), .pi / 3)

                velocity = CGSize(width: deltaX, height: deltaY)
            }
            .onEnded { _ in
                isDragging = false
                lastTranslation = .zero
            }
    }
}

#Preview {
    NewsSphereView()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppTheme.background)
        .preferredColorScheme(.dark)
}
