import SwiftUI

/// Everything that has happened involving the reader, newest first.
struct NotificationsView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var notifications: NotificationsViewModel

    /// The room a notification asked to open, carried as its own type so `sheet(item:)`
    /// has something identifiable to key on.
    @State private var openingRoom: Room?

    private struct Room: Identifiable, Hashable {
        let externalId: String
        let title: String
        let postId: String?
        var id: String { externalId + (postId ?? "") }
    }

    var body: some View {
        NavigationStack {
            Group {
                if notifications.isEmpty {
                    empty
                } else {
                    list
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppTheme.background)
            .navigationTitle("Notifications")
        }
        .sheet(item: $openingRoom) { room in
            HackathonDiscussionSheet(
                externalId: room.externalId,
                title: room.title,
                jumpToPostId: room.postId
            )
        }
        .task {
            notifications.configure(apiClient: environment.apiClient)
            await notifications.refresh()
            // Opening the tab is what marks things read — there is nothing else to read.
            await notifications.markAllRead()
        }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                if let errorMessage = notifications.errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(AppTheme.signalBad)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                ForEach(notifications.items) { item in
                    if item.opensDiscussion, let externalId = item.externalId {
                        Button {
                            openingRoom = Room(
                                externalId: externalId,
                                title: item.hackathonTitle ?? "Discussion",
                                postId: item.targetId
                            )
                        } label: {
                            row(item)
                        }
                        .buttonStyle(.plain)
                    } else {
                        row(item)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 96)
        }
        .scrollIndicators(.hidden)
        .refreshable { await notifications.refresh() }
    }

    private func row(_ item: AppNotification) -> some View {
        HStack(alignment: .top, spacing: 12) {
            AvatarImageView(avatar: item.avatar, customImage: nil, size: 44)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: item.symbol)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 18, height: 18)
                        .background(tint(for: item), in: Circle())
                        .overlay(Circle().stroke(AppTheme.background, lineWidth: 2))
                }

            VStack(alignment: .leading, spacing: 4) {
                Text(item.headline)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                if let detail = item.detail, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 13))
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let title = item.hackathonTitle, !title.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "trophy.fill").font(.system(size: 9))
                        Text(title).font(.system(size: 11)).lineLimit(1)
                    }
                    .foregroundStyle(AppTheme.textTertiary)
                }

                if let when = item.happenedAt {
                    Text(when.formatted(.relative(presentation: .named)))
                        .font(.system(size: 11))
                        .foregroundStyle(AppTheme.textTertiary)
                }

                if let outcome = item.outcome {
                    HStack(spacing: 5) {
                        Image(systemName: item.resolution == "ACCEPTED" ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .font(.system(size: 11))
                        Text(outcome)
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(item.resolution == "ACCEPTED" ? AppTheme.signalGood : AppTheme.textTertiary)
                    .padding(.top, 2)
                }

                if item.isActionable {
                    HStack(spacing: 8) {
                        Button {
                            Task { await notifications.decline(item) }
                        } label: {
                            Text("Decline")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(AppTheme.textSecondary)
                                .padding(.horizontal, 16)
                                .frame(height: 34)
                                .background(.white.opacity(0.08), in: Capsule())
                        }
                        .buttonStyle(.plain)

                        Button {
                            Task { await notifications.accept(item) }
                        } label: {
                            Text("Accept")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 20)
                                .frame(height: 34)
                                .background(Color.white, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .disabled(notifications.isBusy(item))
                    .opacity(notifications.isBusy(item) ? 0.5 : 1)
                    .padding(.top, 2)
                }
            }

            Spacer(minLength: 0)

            if item.opensDiscussion {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AppTheme.textTertiary)
                    .padding(.top, 4)
            }

            if !item.isRead {
                Circle()
                    .fill(AppTheme.signalLive)
                    .frame(width: 8, height: 8)
                    .padding(.top, 6)
                    .accessibilityLabel("Unread")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
    }

    private func tint(for item: AppNotification) -> Color {
        switch item.category {
        case .connectionRequest: return AppTheme.signalLive
        case .connectionAccepted: return AppTheme.signalGood
        case .discussionReply: return AppTheme.signalGood
        case .discussionReplyToYou: return AppTheme.signalLive
        case .hackathonDeadline: return AppTheme.signalBad
        case .other: return AppTheme.textTertiary
        }
    }

    private var empty: some View {
        VStack(spacing: 10) {
            Image(systemName: "bell")
                .font(.system(size: 40))
                .foregroundStyle(AppTheme.textTertiary)
            Text("Nothing yet")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(AppTheme.textPrimary)
            Text("Team-up requests, new connections, replies in a discussion and closing deadlines all show up here.")
                .font(.subheadline)
                .foregroundStyle(AppTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
