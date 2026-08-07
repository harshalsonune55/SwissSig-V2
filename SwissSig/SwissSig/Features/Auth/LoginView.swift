import AuthenticationServices
import SwiftUI

struct LoginView: View {
    private enum Field {
        case email, password
    }

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var appState: AppState
    @StateObject private var viewModel = AuthViewModel()
    @State private var showingSignup = false
    @FocusState private var focusedField: Field?

    /// The button stays tappable as long as there is something to submit; the view model
    /// is the one that reports *why* a filled-in form is invalid.
    private var canSubmit: Bool {
        !viewModel.email.isEmpty && !viewModel.password.isEmpty
    }

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                ScrollView {
                    VStack(spacing: 20) {
                        Spacer(minLength: 12)

                        Image("AppLogo")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 56, height: 56)

                        VStack(spacing: 8) {
                            Text("Welcome back")
                                .font(.largeTitle)
                                .fontWeight(.bold)
                                .foregroundStyle(AppTheme.textPrimary)
                                .minimumScaleFactor(0.8)
                                .lineLimit(1)
                            Text("Log in to keep swiping through today's news.")
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.textSecondary)
                                .multilineTextAlignment(.center)
                        }

                        VStack(spacing: 14) {
                            TextField("", text: $viewModel.email, prompt: Text("Email").foregroundStyle(AppTheme.textTertiary))
                                .keyboardType(.emailAddress)
                                .textContentType(.emailAddress)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .submitLabel(.next)
                                .focused($focusedField, equals: .email)
                                .authFieldStyle(isFocused: focusedField == .email)

                            SecureField("", text: $viewModel.password, prompt: Text("Password").foregroundStyle(AppTheme.textTertiary))
                                .textContentType(.password)
                                .submitLabel(.go)
                                .focused($focusedField, equals: .password)
                                .authFieldStyle(isFocused: focusedField == .password)
                        }
                        .padding(.top, 16)
                        .onSubmit {
                            switch focusedField {
                            case .email:
                                focusedField = .password
                            default:
                                submit()
                            }
                        }

                        if let errorMessage = viewModel.errorMessage {
                            Text(errorMessage)
                                .font(.footnote)
                                .foregroundStyle(AppTheme.signalBad)
                                .multilineTextAlignment(.center)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }

                        AuthPrimaryButton(
                            title: "Log In",
                            isLoading: viewModel.isLoading,
                            isEnabled: canSubmit,
                            action: submit
                        )
                        .padding(.top, 4)

                        SocialSignInSection(
                            dividerLabel: "or",
                            onApple: { credential in
                                focusedField = nil
                                Task { await completeApple(credential) }
                            },
                            onAppleFailure: { viewModel.handleAppleFailure($0) },
                            onGoogle: {
                                focusedField = nil
                                Task { await completeGoogle() }
                            }
                        )
                        .padding(.top, 4)

                        AuthSecondaryButton(title: "Don't have an account? Sign up") {
                            focusedField = nil
                            showingSignup = true
                        }

                        Spacer(minLength: 24)
                    }
                    .padding(.horizontal, 32)
                    .padding(.vertical, 24)
                    .frame(maxWidth: 480)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: proxy.size.height)
                    .animation(.easeInOut(duration: 0.2), value: viewModel.errorMessage)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppTheme.background)
            .navigationDestination(isPresented: $showingSignup) {
                SignupView()
            }
        }
    }

    private func submit() {
        focusedField = nil
        Task { await login() }
    }

    private func login() async {
        await activate(await viewModel.login(apiClient: environment.apiClient))
    }

    private func completeApple(_ credential: ASAuthorizationAppleIDCredential) async {
        await activate(await viewModel.completeAppleSignIn(credential: credential, apiClient: environment.apiClient))
    }

    private func completeGoogle() async {
        await activate(await viewModel.signInWithGoogle(apiClient: environment.apiClient))
    }

    /// Every sign-in route ends the same way: bank the token and let AppState switch views.
    private func activate(_ response: AuthResponseDTO?) async {
        guard let response else { return }
        appState.login(
            user: response.user,
            token: AuthToken(accessToken: response.accessToken, expiresIn: response.expiresIn)
        )
    }
}

#Preview {
    let environment = AppEnvironment()
    LoginView()
        .environmentObject(environment)
        .environmentObject(environment.appState)
        .preferredColorScheme(.dark)
}
