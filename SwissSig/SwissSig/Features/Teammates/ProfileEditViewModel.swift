import Foundation
import Combine

/// Backs the profile form: loads what the server has, edits it locally, saves it back.
@MainActor
final class ProfileEditViewModel: ObservableObject {
    @Published var displayName = ""
    @Published var headline = ""
    @Published var college = ""
    @Published var bio = ""
    @Published var achievements: [String] = []
    @Published var specialities: [String] = []
    @Published var contactEmail = ""
    @Published var whatsapp = ""
    @Published var instagram = ""
    @Published var avatarIndex: Int?

    @Published private(set) var isLoading = false
    @Published private(set) var isSaving = false
    @Published private(set) var didSave = false
    @Published var errorMessage: String?
    /// Per-field messages from the server's validation, keyed by field name.
    @Published private(set) var fieldErrors: [String: String] = [:]

    private var apiClient: APIClient?
    private var store: UserDefaultsStore?
    private var loaded = false

    var canSave: Bool {
        !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSaving
    }

    /// Mirrors the server's discoverability rule so the form can explain, before saving,
    /// why someone will not appear on a roster. The server remains the authority.
    var willBeDiscoverable: Bool {
        let hasSubstance = !college.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !specialities.isEmpty
        return hasSubstance
    }

    func configure(apiClient: APIClient, store: UserDefaultsStore) {
        self.apiClient = apiClient
        self.store = store
    }

    func loadIfNeeded() async {
        guard !loaded, let apiClient else { return }
        loaded = true
        isLoading = true
        errorMessage = nil

        do {
            let response: MyProfileResponseDTO = try await apiClient.send(.myProfile)
            apply(response.profile)
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? "Couldn't load your profile."
            // A first-run failure shouldn't leave the form permanently empty and unloadable.
            loaded = false
        }

        isLoading = false
    }

    private func apply(_ profile: MyProfile) {
        // The name and avatar have lived only in UserDefaults until now, so a profile the
        // server has never seen is seeded from what the device already knows. Otherwise
        // everyone who set a name during onboarding would find this form blank.
        let localName = store?.displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
        displayName = profile.displayName.isEmpty ? (localName ?? "") : profile.displayName
        if displayName.isEmpty, let localName { displayName = localName }

        headline = profile.headline ?? ""
        college = profile.college ?? ""
        bio = profile.bio ?? ""
        achievements = profile.achievements
        specialities = profile.specialities
        contactEmail = profile.contact.email ?? ""
        whatsapp = profile.contact.whatsapp ?? ""
        instagram = profile.contact.instagram ?? ""
        avatarIndex = profile.avatarIndex ?? store?.avatarIndex
    }

    func addAchievement(_ raw: String) {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, achievements.count < 8, !achievements.contains(value) else { return }
        achievements.append(value)
    }

    func addSpeciality(_ raw: String) {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, specialities.count < 8, !specialities.contains(value) else { return }
        specialities.append(value)
    }

    func save() async {
        guard let apiClient, canSave else { return }

        isSaving = true
        errorMessage = nil
        fieldErrors = [:]

        let request = SaveProfileRequest(
            displayName: displayName.trimmingCharacters(in: .whitespacesAndNewlines),
            headline: headline.nilIfBlank,
            college: college.nilIfBlank,
            bio: bio.nilIfBlank,
            achievements: achievements,
            specialities: specialities,
            contactEmail: contactEmail.nilIfBlank,
            whatsapp: whatsapp.nilIfBlank,
            instagram: instagram.nilIfBlank,
            avatarIndex: avatarIndex
        )

        do {
            let response: MyProfileResponseDTO = try await apiClient.send(.saveProfile, body: request)
            apply(response.profile)
            // Kept in step with the device copy, which ProfileView still reads.
            store?.displayName = response.profile.displayName
            if let index = response.profile.avatarIndex { store?.avatarIndex = index }
            didSave = true
        } catch {
            if case .validation(let message, let fields) = error as? APIError ?? .decoding {
                errorMessage = message
                fieldErrors = fields ?? [:]
            } else {
                errorMessage = (error as? APIError)?.errorDescription ?? "Couldn't save your profile."
            }
        }

        isSaving = false
    }
}

private extension String {
    /// Blank fields are cleared on the server rather than stored as empty strings.
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
