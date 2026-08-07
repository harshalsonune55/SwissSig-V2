import Foundation

/// Languages the news provider can filter by. Chosen during onboarding and sent with
/// every feed request.
struct ReadingLanguage: Identifiable, Hashable {
    let code: String
    let label: String
    let nativeLabel: String

    var id: String { code }

    static let all: [ReadingLanguage] = [
        ReadingLanguage(code: "en", label: "English", nativeLabel: "English"),
        ReadingLanguage(code: "ar", label: "Arabic", nativeLabel: "العربية"),
        ReadingLanguage(code: "de", label: "German", nativeLabel: "Deutsch"),
        ReadingLanguage(code: "fr", label: "French", nativeLabel: "Français"),
        ReadingLanguage(code: "es", label: "Spanish", nativeLabel: "Español"),
        ReadingLanguage(code: "it", label: "Italian", nativeLabel: "Italiano"),
        ReadingLanguage(code: "pt", label: "Portuguese", nativeLabel: "Português"),
        ReadingLanguage(code: "nl", label: "Dutch", nativeLabel: "Nederlands"),
    ]

    static let english = all[0]

    /// Best guess from the device's own settings, used to preselect a sensible option.
    static var deviceDefault: ReadingLanguage {
        let code = Locale.current.language.languageCode?.identifier ?? "en"
        return all.first { $0.code == code } ?? english
    }

    static func named(_ code: String?) -> ReadingLanguage {
        guard let code else { return english }
        return all.first { $0.code == code } ?? english
    }
}
