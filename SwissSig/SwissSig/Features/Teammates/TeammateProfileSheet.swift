import SwiftUI

/// Somebody's full profile, read before deciding whether to ask to connect.
struct TeammateProfileSheet: View {
    let person: TeammateProfile
    let hackathon: Hackathon

    @EnvironmentObject private var environment: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var loaded: TeammateProfile?
    @State private var isSending = false
    @State private var sendError: String?
    @State private var justRequested = false
    @State private var reporting = false
    @State private var blockError: String?
    /// Set once blocked, so the sheet can close itself rather than sit on a profile the
    /// server will no longer serve.
    @State private var didBlock = false

    /// The freshly fetched copy when it arrives, the roster's copy until then, so the sheet
    /// has something to draw immediately.
    private var shown: TeammateProfile { loaded ?? person }

    private var state: ConnectionState {
        justRequested ? .pendingOutgoing : shown.state
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    if let bio = shown.bio, !bio.isEmpty { bioCard(bio) }
                    if !shown.specialities.isEmpty { specialitiesCard }
                    if !shown.achievements.isEmpty { achievementsCard }
                    contactSection
                    connectButton
                }
                .padding(.horizontal, AppMetrics.gutter)
                .padding(.top, AppMetrics.l)
                .padding(.bottom, AppMetrics.xl)
            }
            .background(AppTheme.background)
            .navigationTitle(shown.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Report profile", systemImage: "flag") { reporting = true }
                        Button("Block \(shown.displayName)", systemImage: "hand.raised", role: .destructive) {
                            Task { await block() }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .foregroundStyle(AppTheme.textPrimary)
                    }
                    .accessibilityLabel("More options")
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $reporting) {
            ReportSheet(
                target: .profile(userId: person.id, name: shown.displayName),
                onBlock: { Task { await block() } }
            )
        }
        .onChange(of: didBlock) { _, blocked in
            if blocked { dismiss() }
        }
        .task {
            // Re-fetched rather than trusted from the roster: the roster row was rendered
            // from a page that may be minutes old, and contact visibility must be decided
            // by the server at the moment of viewing.
            let response: TeammateProfileResponseDTO? = try? await environment.apiClient.send(
                .profile(userId: person.id, hackathon: hackathon.id)
            )
            if let response { loaded = response.profile }
        }
    }

    private var header: some View {
        VStack(spacing: 12) {
            AvatarImageView(avatar: shown.avatar, customImage: nil, size: 96, borderWidth: 2,
                            borderColor: .white.opacity(0.18))

            VStack(spacing: 4) {
                Text(shown.displayName)
                    .font(AppType.cardTitle)
                    .foregroundStyle(AppTheme.textPrimary)
                if let headline = shown.headline, !headline.isEmpty {
                    Text(headline)
                        .font(AppType.body)
                        .foregroundStyle(AppTheme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                if let college = shown.college, !college.isEmpty {
                    HStack(spacing: 5) {
                        Image(systemName: "graduationcap.fill").font(AppType.caption)
                        Text(college).font(AppType.subhead)
                    }
                    .foregroundStyle(AppTheme.textTertiary)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, AppMetrics.l)
    }

    private func bioCard(_ bio: String) -> some View {
        card {
            Text(bio)
                .font(AppType.body)
                .foregroundStyle(AppTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var specialitiesCard: some View {
        card {
            VStack(alignment: .leading, spacing: 10) {
                sectionTitle("Specialities")
                FlowLayout(spacing: 8) {
                    ForEach(shown.specialities, id: \.self) { speciality in
                        Text(speciality)
                            .font(AppType.label)
                            .foregroundStyle(Hackathon.themeTint(for: speciality))
                            .padding(.horizontal, AppMetrics.m)
                            .frame(height: AppMetrics.chipHeight)
                            .background(Hackathon.themeTint(for: speciality).opacity(0.16), in: Capsule())
                    }
                }
            }
        }
    }

    private var achievementsCard: some View {
        card {
            VStack(alignment: .leading, spacing: 10) {
                sectionTitle("Achievements")
                VStack(spacing: 0) {
                    ForEach(Array(shown.achievements.enumerated()), id: \.element) { position, value in
                        if position > 0 { Divider().overlay(AppTheme.border) }
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "rosette")
                                .font(AppType.subhead)
                                .foregroundStyle(AppTheme.signalNeutral)
                            Text(value)
                                .font(AppType.body)
                                .foregroundStyle(AppTheme.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 9)
                    }
                }
            }
        }
    }

    /// Contact details, or an explanation of why there aren't any yet.
    ///
    /// Their absence is the server's decision: it omits the key entirely unless the two
    /// people are connected for this hackathon. The client never has them to leak.
    @ViewBuilder
    private var contactSection: some View {
        if let contact = shown.contact, contact.hasAny {
            card {
                VStack(alignment: .leading, spacing: 12) {
                    sectionTitle("Get in touch")
                    if let url = contact.whatsappURL, let number = contact.whatsapp {
                        contactRow(icon: "message.fill", tint: AppTheme.signalGood,
                                   label: "WhatsApp", value: number, url: url)
                    }
                    if let url = contact.mailtoURL, let email = contact.email {
                        contactRow(icon: "envelope.fill", tint: AppTheme.signalLive,
                                   label: "Email", value: email, url: url)
                    }
                    if let url = contact.instagramURL, let handle = contact.instagram {
                        contactRow(icon: "camera.fill", tint: Color(hex: 0xE1306C),
                                   label: "Instagram", value: "@\(handle)", url: url)
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "lock.fill")
                        .font(AppType.caption)
                        .foregroundStyle(AppTheme.textTertiary)
                    Text("Contact details are shared once you're connected")
                        .font(AppType.label)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                Text("Ask to connect, and if \(shown.displayName) accepts you'll both see each other's WhatsApp, email and Instagram.")
                    .font(AppType.caption)
                    .foregroundStyle(AppTheme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(AppMetrics.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: AppMetrics.cardRadius))
            .overlay(
                RoundedRectangle(cornerRadius: AppMetrics.cardRadius)
                    .strokeBorder(AppTheme.border, lineWidth: 1)
            )
        }
    }

    private func contactRow(icon: String, tint: Color, label: String, value: String, url: URL) -> some View {
        Button {
            openURL(url)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(AppType.body)
                    .foregroundStyle(tint)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(label)
                        .font(AppType.caption)
                        .foregroundStyle(AppTheme.textTertiary)
                    Text(value)
                        .font(AppType.body)
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "arrow.up.right")
                    .font(AppType.glyphSmall)
                    .foregroundStyle(AppTheme.textTertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Asking to connect, and the three states that aren't asking.
    ///
    /// A declined request reports from the server as `pending_outgoing`, so this reads
    /// "Requested" and stays disabled rather than either announcing a rejection or offering
    /// a tap that can only fail.
    @ViewBuilder
    private var connectButton: some View {
        VStack(spacing: 8) {
            switch state {
            case .connected:
                statusPill("You're connected", icon: "checkmark.circle.fill", tint: AppTheme.signalGood)
            case .pendingOutgoing:
                statusPill("Request sent", icon: "clock.fill", tint: AppTheme.textTertiary)
            case .pendingIncoming:
                statusPill("They asked to connect — answer in Connections",
                           icon: "envelope.fill", tint: AppTheme.signalLive)
            case .none:
                Button {
                    Task { await sendRequest() }
                } label: {
                    Group {
                        if isSending {
                            ProgressView().tint(.black)
                        } else {
                            Text("Connect")
                                .font(AppType.button)
                                .foregroundStyle(.black)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: AppMetrics.primaryHeight)
                    .background(Color.white, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isSending)

                Text("They'll see your profile. If they accept, you'll both get each other's contact details.")
                    .font(AppType.caption)
                    .foregroundStyle(AppTheme.textTertiary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let message = sendError ?? blockError {
                Text(message)
                    .font(AppType.subhead)
                    .foregroundStyle(AppTheme.signalBad)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.top, 4)
    }

    private func statusPill(_ text: String, icon: String, tint: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(AppType.subhead)
            Text(text).font(AppType.button)
        }
        .foregroundStyle(tint)
        .frame(maxWidth: .infinity)
        .frame(height: AppMetrics.primaryHeight)
        .background(tint.opacity(0.12), in: Capsule())
    }

    private func sendRequest() async {
        isSending = true
        sendError = nil

        do {
            let response: SendConnectionResponseDTO = try await environment.apiClient.send(
                .sendConnectionRequest,
                body: SendConnectionRequest(recipientId: person.id, externalId: hackathon.id, message: nil)
            )
            // "connected" means they had already asked and this completed the handshake, so
            // the profile is refetched to pick up the contact details that just unlocked.
            if response.status == "connected" {
                let fresh: TeammateProfileResponseDTO? = try? await environment.apiClient.send(
                    .profile(userId: person.id)
                )
                if let fresh { loaded = fresh.profile }
            } else {
                justRequested = true
            }
        } catch {
            sendError = (error as? APIError)?.errorDescription ?? "Couldn't send that request."
        }

        isSending = false
    }

    /// Blocking closes the sheet, because the profile behind it stops being readable the
    /// moment the block lands — the server 404s it, exactly as it does for a stranger.
    private func block() async {
        do {
            let _: BlockResponseDTO = try await environment.apiClient.send(
                .blockUser,
                body: BlockUserRequest(userId: person.id)
            )
            didBlock = true
        } catch {
            blockError = (error as? APIError)?.errorDescription ?? "Couldn't block them."
        }
    }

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
}
