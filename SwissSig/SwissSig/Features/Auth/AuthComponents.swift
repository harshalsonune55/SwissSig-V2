import SwiftUI

/// Full-width primary action for the auth screens.
///
/// All of the styling lives *inside* the button label, so the whole pill is the hit
/// target — previously the background and padding were applied outside `Button`, which
/// left only the text itself tappable.
struct AuthPrimaryButton: View {
    let title: String
    var isLoading: Bool = false
    var isEnabled: Bool = true
    let action: () -> Void

    @State private var tapCount = 0

    private var isInteractive: Bool { isEnabled && !isLoading }

    var body: some View {
        Button {
            tapCount += 1
            action()
        } label: {
            ZStack {
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                    .opacity(isLoading ? 0 : 1)

                if isLoading {
                    ProgressView()
                        .tint(.black)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 54)
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(AuthPrimaryButtonStyle(isInteractive: isInteractive))
        .disabled(!isInteractive)
        .sensoryFeedback(.impact(weight: .light), trigger: tapCount)
        .animation(.easeInOut(duration: 0.2), value: isLoading)
        .animation(.easeInOut(duration: 0.2), value: isEnabled)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
    }
}

struct AuthPrimaryButtonStyle: ButtonStyle {
    let isInteractive: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isInteractive ? .black : Color(hex: 0x707070))
            .background(isInteractive ? AppTheme.textPrimary : Color(hex: 0x232323))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Text-only secondary action with a hit target big enough to tap comfortably.
struct AuthSecondaryButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.footnote)
                .foregroundStyle(AppTheme.textSecondary)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(AuthSecondaryButtonStyle())
    }
}

struct AuthSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.55 : 1)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

extension View {
    /// Shared text-field chrome. Pass `isFocused` so the field visibly reacts while typing.
    func authFieldStyle(isFocused: Bool = false) -> some View {
        self
            .foregroundStyle(AppTheme.textPrimary)
            .padding(.horizontal, 14)
            .frame(height: 52)
            .frame(maxWidth: .infinity)
            .background(AppTheme.surface)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isFocused ? AppTheme.textPrimary.opacity(0.75) : AppTheme.border, lineWidth: isFocused ? 1.5 : 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .animation(.easeOut(duration: 0.18), value: isFocused)
    }
}
