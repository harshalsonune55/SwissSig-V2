import SwiftUI

/// First onboarding step: the reader's name and the language they want headlines in.
struct OnboardingProfileSetupView: View {
    @Binding var name: String
    @Binding var language: ReadingLanguage

    @FocusState private var nameFocused: Bool

    var body: some View {
        VStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Your name")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                TextField("", text: $name, prompt: Text("e.g. Firoz").foregroundStyle(AppTheme.textTertiary))
                    .textContentType(.givenName)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .focused($nameFocused)
                    .authFieldStyle(isFocused: nameFocused)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Headline language")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                ScrollView(.horizontal, showsIndicators: false) {
                    GlassEffectContainer(spacing: 8) {
                        HStack(spacing: 8) {
                            ForEach(ReadingLanguage.all) { option in
                                languageChip(option)
                            }
                        }
                        .padding(.horizontal, 2)
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .padding(.horizontal, 32)
    }

    private func languageChip(_ option: ReadingLanguage) -> some View {
        let isSelected = option == language
        return Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                language = option
            }
        } label: {
            VStack(spacing: 1) {
                Text(option.nativeLabel)
                    .font(.system(size: 14, weight: .bold))
                Text(option.label)
                    .font(.system(size: 10, weight: .medium))
                    .opacity(0.7)
            }
            .foregroundStyle(isSelected ? .black : AppTheme.textPrimary)
            .padding(.horizontal, 16)
            .frame(height: 52)
            .background {
                if isSelected {
                    Capsule().fill(Color.white)
                }
            }
            .glassEffect(isSelected ? .identity : .regular.interactive(), in: .capsule)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
