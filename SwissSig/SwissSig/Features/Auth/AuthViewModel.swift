import AuthenticationServices
import Combine
import Foundation

@MainActor
final class AuthViewModel: ObservableObject {
    @Published var email = ""
    @Published var password = ""
    @Published var isLoading = false
    @Published var errorMessage: String?

    private let googleSignInService = GoogleSignInService()

    var isFormValid: Bool {
        FormValidator.isValidEmail(email) && FormValidator.isValidPassword(password)
    }

    func login(apiClient: APIClient) async -> AuthResponseDTO? {
        await submit(apiClient: apiClient, endpoint: .login)
    }

    func signup(apiClient: APIClient) async -> AuthResponseDTO? {
        await submit(apiClient: apiClient, endpoint: .signup)
    }

    private func submit(apiClient: APIClient, endpoint: APIEndpoint) async -> AuthResponseDTO? {
        guard isFormValid else {
            errorMessage = "Enter a valid email and a password with at least 8 characters."
            return nil
        }

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let request = CredentialsRequest(email: email, password: password)
            let response: AuthResponseDTO = try await apiClient.send(endpoint, body: request)
            return response
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? "Something went wrong."
            return nil
        }
    }

    // MARK: - Sign in with Apple

    /// Exchanges Apple's credential for a SwissSig session.
    func completeAppleSignIn(
        credential: ASAuthorizationAppleIDCredential,
        apiClient: APIClient
    ) async -> AuthResponseDTO? {
        guard let tokenData = credential.identityToken,
              let identityToken = String(data: tokenData, encoding: .utf8) else {
            errorMessage = SocialSignInError.missingIdentityToken.errorDescription
            return nil
        }

        // Apple supplies the name only on the very first authorization, so it is forwarded
        // now or the account ends up with no name at all.
        let fullName = [credential.fullName?.givenName, credential.fullName?.familyName]
            .compactMap { $0 }
            .joined(separator: " ")

        return await submitSocial(
            endpoint: .appleSignIn,
            request: SocialSignInRequest(
                identityToken: identityToken,
                fullName: fullName.isEmpty ? nil : fullName
            ),
            apiClient: apiClient
        )
    }

    /// Apple reports a user-initiated cancellation as an error; that is not worth surfacing.
    func handleAppleFailure(_ error: Error) {
        if let authError = error as? ASAuthorizationError, authError.code == .canceled {
            return
        }
        errorMessage = error.localizedDescription
    }

    // MARK: - Sign in with Google

    func signInWithGoogle(apiClient: APIClient) async -> AuthResponseDTO? {
        isLoading = true
        errorMessage = nil

        let identityToken: String
        do {
            identityToken = try await googleSignInService.signIn()
        } catch GoogleSignInService.Failure.cancelled {
            // Closing the sheet is a choice, not a failure to report.
            isLoading = false
            return nil
        } catch {
            isLoading = false
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return nil
        }

        isLoading = false
        return await submitSocial(
            endpoint: .googleSignIn,
            request: SocialSignInRequest(identityToken: identityToken),
            apiClient: apiClient
        )
    }

    private func submitSocial(
        endpoint: APIEndpoint,
        request: SocialSignInRequest,
        apiClient: APIClient
    ) async -> AuthResponseDTO? {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let response: AuthResponseDTO = try await apiClient.send(endpoint, body: request)
            return response
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? "Something went wrong."
            return nil
        }
    }
}
