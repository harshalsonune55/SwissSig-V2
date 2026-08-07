import AuthenticationServices
import SwiftUI

/// "Continue with Apple" and "Continue with Google", plus the divider above them.
///
/// Apple's own `SignInWithAppleButton` is used rather than a look-alike, because App Review
/// requires the system-provided button. The Google button matches its dimensions so the
/// pair reads as one group.
struct SocialSignInSection: View {
    /// Shown above the buttons, e.g. "or continue with".
    var dividerLabel: String = "or"
    let onApple: (ASAuthorizationAppleIDCredential) -> Void
    let onAppleFailure: (Error) -> Void
    let onGoogle: () -> Void

    private let controlHeight: CGFloat = 54
    private let cornerRadius: CGFloat = 14

    /// A provider whose build is not configured is hidden rather than disabled: a button that
    /// cannot complete is worse than no button. With neither configured the whole section —
    /// divider included — disappears, leaving just the email form.
    private var hasAnyProvider: Bool {
        AppConfiguration.isAppleSignInAvailable || AppConfiguration.isGoogleSignInAvailable
    }

    var body: some View {
        if hasAnyProvider {
            VStack(spacing: 12) {
                divider

                if AppConfiguration.isAppleSignInAvailable {
                    appleButton
                }

                if AppConfiguration.isGoogleSignInAvailable {
                    googleButton
                }
            }
        }
    }

    private var appleButton: some View {
        SignInWithAppleButton(.continue) { request in
            // Apple only ever returns these on the very first authorization.
            request.requestedScopes = [.fullName, .email]
        } onCompletion: { result in
            switch result {
            case .success(let authorization):
                guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
                    onAppleFailure(SocialSignInError.unexpectedCredential)
                    return
                }
                onApple(credential)
            case .failure(let error):
                onAppleFailure(error)
            }
        }
        .signInWithAppleButtonStyle(.white)
        .frame(height: controlHeight)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    private var divider: some View {
        HStack(spacing: 12) {
            line
            Text(dividerLabel)
                .font(.footnote)
                .foregroundStyle(AppTheme.textTertiary)
            line
        }
        .padding(.vertical, 4)
    }

    private var line: some View {
        Rectangle()
            .fill(AppTheme.border)
            .frame(height: 1)
    }

    private var googleButton: some View {
        Button(action: onGoogle) {
            HStack(spacing: 10) {
                Image("GoogleG")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 20, height: 20)
                Text("Continue with Google")
                    .font(.system(size: 17, weight: .semibold))
            }
            .frame(maxWidth: .infinity, minHeight: controlHeight)
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
        .buttonStyle(GoogleButtonStyle(cornerRadius: cornerRadius))
        .accessibilityLabel("Continue with Google")
    }
}

/// White fill with a hairline border, per Google's sign-in branding guidance.
private struct GoogleButtonStyle: ButtonStyle {
    let cornerRadius: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color(hex: 0x1F1F1F))
            .background(Color.white)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color(hex: 0xDADCE0), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

enum SocialSignInError: LocalizedError {
    case unexpectedCredential
    case missingIdentityToken

    var errorDescription: String? {
        switch self {
        case .unexpectedCredential:
            return "Apple sign-in returned something unexpected. Please try again."
        case .missingIdentityToken:
            return "Apple sign-in didn't return the information we need. Please try again."
        }
    }
}
