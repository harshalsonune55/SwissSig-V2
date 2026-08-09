import SwiftUI

/// Everyone the reader has blocked, and the way to undo it.
///
/// Exists because a block you cannot review or reverse is its own problem, and because App
/// Store review looks for exactly this screen in any app with user-generated content.
struct BlockedAccountsView: View {
    @EnvironmentObject private var environment: AppEnvironment

    @State private var blocked: [BlockedUser] = []
    @State private var isLoading = true
    @State private var busy: Set<String> = []
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if isLoading {
                ProgressView()
                    .tint(AppTheme.textSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if blocked.isEmpty {
                empty
            } else {
                list
            }
        }
        .background(AppTheme.background)
        .navigationTitle("Blocked accounts")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if let errorMessage {
                    Text(errorMessage)
                        .font(AppType.subhead)
                        .foregroundStyle(AppTheme.signalBad)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Text("Blocked people can't see your profile or messages, and you can't see theirs.")
                    .font(AppType.subhead)
                    .foregroundStyle(AppTheme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 2)

                ForEach(blocked) { person in
                    HStack(spacing: 12) {
                        AvatarImageView(avatar: Avatar.forKey(person.userId), customImage: nil, size: 40)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(person.displayName)
                                .font(AppType.rowTitle)
                                .foregroundStyle(AppTheme.textPrimary)
                            if let date = person.blockedOn {
                                Text("Blocked \(date.formatted(.relative(presentation: .named)))")
                                    .font(AppType.caption)
                                    .foregroundStyle(AppTheme.textTertiary)
                            }
                        }

                        Spacer(minLength: 8)

                        Button {
                            Task { await unblock(person) }
                        } label: {
                            Text("Unblock")
                                .font(AppType.button)
                                .foregroundStyle(AppTheme.textPrimary)
                                .padding(.horizontal, AppMetrics.l)
                                .frame(height: AppMetrics.controlHeight)
                                .background(.white.opacity(0.1), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(busy.contains(person.userId))
                    }
                    .padding(AppMetrics.cardPadding)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassEffect(.regular, in: .rect(cornerRadius: AppMetrics.cardRadius))
                }
            }
            .padding(.horizontal, AppMetrics.gutter)
            .padding(.top, AppMetrics.l)
            .padding(.bottom, AppMetrics.xl)
        }
        .scrollIndicators(.hidden)
    }

    private var empty: some View {
        VStack(spacing: 10) {
            Image(systemName: "hand.raised")
                .font(AppType.glyphHero)
                .foregroundStyle(AppTheme.textTertiary)
            Text("Nobody blocked")
                .font(AppType.heading)
                .foregroundStyle(AppTheme.textPrimary)
            Text("People you block won't be able to see you, and you won't see them.")
                .font(AppType.body)
                .foregroundStyle(AppTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, AppMetrics.xxl + AppMetrics.s)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func load() async {
        do {
            let response: BlockedListResponseDTO = try await environment.apiClient.send(.blockedUsers)
            blocked = response.blocked
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? "Couldn't load your blocked accounts."
        }
        isLoading = false
    }

    private func unblock(_ person: BlockedUser) async {
        busy.insert(person.userId)
        errorMessage = nil

        let index = blocked.firstIndex(of: person)
        withAnimation { blocked.removeAll { $0.userId == person.userId } }

        do {
            try await environment.apiClient.sendNoContent(.unblockUser(userId: person.userId))
        } catch {
            if let index { blocked.insert(person, at: min(index, blocked.count)) }
            errorMessage = (error as? APIError)?.errorDescription ?? "Couldn't unblock them."
        }

        busy.remove(person.userId)
    }
}
