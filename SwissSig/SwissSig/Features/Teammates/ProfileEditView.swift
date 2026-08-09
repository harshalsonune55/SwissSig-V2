import SwiftUI

/// The app's first real profile editor.
///
/// Until now a display name and avatar lived only in `UserDefaults` and never reached the
/// server, which was fine while nobody else could see them. A teammate roster makes them
/// public, so this is where they start being shared — and where contact details are entered
/// under an explicit statement of who will see them.
struct ProfileEditView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @StateObject private var viewModel = ProfileEditViewModel()
    @Environment(\.dismiss) private var dismiss

    @State private var newAchievement = ""
    @State private var newSpeciality = ""
    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case name, headline, college, bio, achievement, speciality, email, whatsapp, instagram
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if viewModel.isLoading {
                    ProgressView()
                        .tint(AppTheme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                } else {
                    aboutCard
                    specialitiesCard
                    achievementsCard
                    contactCard
                    discoverabilityNote
                }
            }
            .padding(.horizontal, AppMetrics.gutter)
            .padding(.top, AppMetrics.l)
            .padding(.bottom, AppMetrics.xl)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(AppTheme.background)
        .navigationTitle("Edit profile")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    Task {
                        await viewModel.save()
                        if viewModel.didSave { dismiss() }
                    }
                } label: {
                    if viewModel.isSaving {
                        ProgressView().tint(AppTheme.textPrimary)
                    } else {
                        Text("Save").fontWeight(.semibold)
                    }
                }
                .disabled(!viewModel.canSave)
            }
        }
        .task {
            viewModel.configure(
                apiClient: environment.apiClient,
                store: environment.userDefaultsStore
            )
            await viewModel.loadIfNeeded()
        }
    }

    // MARK: - Cards

    private var aboutCard: some View {
        card {
            VStack(alignment: .leading, spacing: 14) {
                sectionTitle("About you")
                field("Name", text: $viewModel.displayName, focus: .name, key: "displayName")
                field("Headline", text: $viewModel.headline, focus: .headline, key: "headline",
                      placeholder: "3rd year CS · backend")
                field("College", text: $viewModel.college, focus: .college, key: "college")

                VStack(alignment: .leading, spacing: 6) {
                    label("Bio")
                    TextField("What do you like building?", text: $viewModel.bio, axis: .vertical)
                        .lineLimit(3...6)
                        .textFieldStyle(.plain)
                        .font(AppType.body)
                        .foregroundStyle(AppTheme.textPrimary)
                        .focused($focusedField, equals: .bio)
                        .padding(.horizontal, AppMetrics.l)
                        .padding(.vertical, AppMetrics.s)
                        .background(AppTheme.surfaceRaised, in: RoundedRectangle(cornerRadius: AppMetrics.controlRadius))
                    fieldError("bio")
                }
            }
        }
    }

    private var specialitiesCard: some View {
        card {
            VStack(alignment: .leading, spacing: 12) {
                sectionTitle("Specialities")
                Text("What you'd bring to a team. Up to 8.")
                    .font(AppType.subhead)
                    .foregroundStyle(AppTheme.textSecondary)

                tokenField(
                    placeholder: "Backend, ML, design…",
                    text: $newSpeciality,
                    focus: .speciality,
                    isFull: viewModel.specialities.count >= 8
                ) {
                    viewModel.addSpeciality(newSpeciality)
                    newSpeciality = ""
                }

                if !viewModel.specialities.isEmpty {
                    flowChips(viewModel.specialities) { value in
                        viewModel.specialities.removeAll { $0 == value }
                    }
                }
                fieldError("specialities")
            }
        }
    }

    private var achievementsCard: some View {
        card {
            VStack(alignment: .leading, spacing: 12) {
                sectionTitle("Achievements")
                Text("Wins, shipped projects, anything you're proud of.")
                    .font(AppType.subhead)
                    .foregroundStyle(AppTheme.textSecondary)

                tokenField(
                    placeholder: "Won SIH 2025",
                    text: $newAchievement,
                    focus: .achievement,
                    isFull: viewModel.achievements.count >= 8
                ) {
                    viewModel.addAchievement(newAchievement)
                    newAchievement = ""
                }

                VStack(spacing: 0) {
                    ForEach(Array(viewModel.achievements.enumerated()), id: \.element) { position, value in
                        if position > 0 { Divider().overlay(AppTheme.border) }
                        HStack(spacing: 10) {
                            Image(systemName: "rosette")
                                .font(AppType.subhead)
                                .foregroundStyle(AppTheme.signalNeutral)
                            Text(value)
                                .font(AppType.body)
                                .foregroundStyle(AppTheme.textPrimary)
                            Spacer(minLength: 8)
                            Button {
                                viewModel.achievements.removeAll { $0 == value }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(AppType.glyphSmall)
                                    .foregroundStyle(AppTheme.textTertiary)
                                    .frame(width: 28, height: 28)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 6)
                    }
                }
                fieldError("achievements")
            }
        }
    }

    private var contactCard: some View {
        card {
            VStack(alignment: .leading, spacing: 14) {
                sectionTitle("How people reach you")

                // Stated at the point of entry, not buried in a policy. The request-then-
                // accept handshake is the consent for sharing these, so the person typing
                // them in has to be told plainly who ends up seeing them.
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "lock.fill")
                        .font(AppType.caption)
                        .foregroundStyle(AppTheme.signalGood)
                    Text("People you accept can see these. Nobody else can.")
                        .font(AppType.subhead)
                        .foregroundStyle(AppTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                field("Email", text: $viewModel.contactEmail, focus: .email, key: "contactEmail",
                      placeholder: "you@college.edu", keyboard: .emailAddress)
                field("WhatsApp", text: $viewModel.whatsapp, focus: .whatsapp, key: "whatsapp",
                      placeholder: "+91 12345 67890", keyboard: .phonePad)
                field("Instagram", text: $viewModel.instagram, focus: .instagram, key: "instagram",
                      placeholder: "yourhandle")
            }
        }
    }

    @ViewBuilder
    private var discoverabilityNote: some View {
        if !viewModel.willBeDiscoverable {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(AppType.subhead)
                    .foregroundStyle(AppTheme.signalNeutral)
                Text("Add your college or at least one speciality to appear on a hackathon's teammate list.")
                    .font(AppType.subhead)
                    .foregroundStyle(AppTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(AppMetrics.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.signalNeutral.opacity(0.12), in: RoundedRectangle(cornerRadius: AppMetrics.controlRadius))
        }

        if let errorMessage = viewModel.errorMessage {
            Text(errorMessage)
                .font(AppType.subhead)
                .foregroundStyle(AppTheme.signalBad)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Building blocks

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(AppMetrics.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular, in: .rect(cornerRadius: AppMetrics.cardRadius))
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(AppType.heading)
            .foregroundStyle(AppTheme.textPrimary)
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(AppType.label)
            .foregroundStyle(AppTheme.textTertiary)
    }

    private func field(
        _ title: String,
        text: Binding<String>,
        focus: Field,
        key: String,
        placeholder: String = "",
        keyboard: UIKeyboardType = .default
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            label(title)
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(AppType.body)
                .foregroundStyle(AppTheme.textPrimary)
                .keyboardType(keyboard)
                .textInputAutocapitalization(keyboard == .emailAddress ? .never : .sentences)
                .autocorrectionDisabled(keyboard == .emailAddress)
                .focused($focusedField, equals: focus)
                .padding(.horizontal, AppMetrics.l)
                .frame(height: AppMetrics.primaryHeight)
                .background(AppTheme.surfaceRaised, in: RoundedRectangle(cornerRadius: AppMetrics.controlRadius))
            fieldError(key)
        }
    }

    /// Server-side validation is the authority on these, so its message is shown verbatim
    /// against the field it names.
    @ViewBuilder
    private func fieldError(_ key: String) -> some View {
        if let message = viewModel.fieldErrors[key] {
            Text(message)
                .font(AppType.caption)
                .foregroundStyle(AppTheme.signalBad)
        }
    }

    private func tokenField(
        placeholder: String,
        text: Binding<String>,
        focus: Field,
        isFull: Bool,
        onAdd: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(AppType.body)
                .foregroundStyle(AppTheme.textPrimary)
                .focused($focusedField, equals: focus)
                .submitLabel(.done)
                .onSubmit(onAdd)
                .padding(.horizontal, AppMetrics.l)
                .frame(height: AppMetrics.primaryHeight)
                .background(AppTheme.surfaceRaised, in: RoundedRectangle(cornerRadius: AppMetrics.controlRadius))

            Button(action: onAdd) {
                Image(systemName: "plus")
                    .font(AppType.button)
                    .foregroundStyle(canAdd(text.wrappedValue, isFull: isFull) ? .black : AppTheme.textTertiary)
                    // Square, and the same height as the field beside it — they read as one
                    // control, so a 44 button against a 48 field looks like a mistake.
                    .frame(width: AppMetrics.primaryHeight, height: AppMetrics.primaryHeight)
                    .background(
                        canAdd(text.wrappedValue, isFull: isFull) ? Color.white : AppTheme.surfaceRaised,
                        in: RoundedRectangle(cornerRadius: AppMetrics.controlRadius)
                    )
            }
            .buttonStyle(.plain)
            .disabled(!canAdd(text.wrappedValue, isFull: isFull))
        }
    }

    private func canAdd(_ text: String, isFull: Bool) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isFull
    }

    /// Wrapping row of removable chips. `WrappingHStack` doesn't exist in SwiftUI, and a
    /// LazyVGrid can't size columns to their content, so this lays out by measured width.
    private func flowChips(_ values: [String], onRemove: @escaping (String) -> Void) -> some View {
        FlowLayout(spacing: 8) {
            ForEach(values, id: \.self) { value in
                Button { onRemove(value) } label: {
                    HStack(spacing: 6) {
                        Text(value)
                            .font(AppType.label)
                            .foregroundStyle(AppTheme.textPrimary)
                        Image(systemName: "xmark")
                            .font(AppType.badge)
                            .foregroundStyle(AppTheme.textTertiary)
                    }
                    .padding(.horizontal, AppMetrics.m)
                    .frame(height: AppMetrics.chipHeight)
                    .background(.white.opacity(0.08), in: Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.15), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Lays children left to right, wrapping to a new line when the row is full.
///
/// SwiftUI has no wrapping stack, and the alternatives are worse: a `LazyVGrid` forces every
/// column to one width, which looks wrong for chips whose labels vary from "ML" to
/// "Distributed systems".
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var rowWidth: CGFloat = 0
        var rowHeight: CGFloat = 0
        var total = CGSize(width: 0, height: 0)

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if rowWidth > 0, rowWidth + spacing + size.width > maxWidth {
                total.width = max(total.width, rowWidth)
                total.height += rowHeight + spacing
                rowWidth = size.width
                rowHeight = size.height
            } else {
                rowWidth += rowWidth > 0 ? spacing + size.width : size.width
                rowHeight = max(rowHeight, size.height)
            }
        }

        total.width = max(total.width, rowWidth)
        total.height += rowHeight
        return total
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
