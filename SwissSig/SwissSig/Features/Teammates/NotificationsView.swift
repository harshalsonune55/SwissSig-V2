import SwiftUI

/// Everything that has happened involving the reader, newest first.
struct NotificationsView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var notifications: NotificationsViewModel

    /// The room a notification asked to open, carried as its own type so `sheet(item:)`
    /// has something identifiable to key on.
    @State private var openingRoom: Room?
    @State private var openingThread: Thread?
    @State private var section: AppNotification.Section = .hackathons

    /// A story's comment thread, opened from a news notification.
    private struct Thread: Identifiable, Hashable {
        let externalId: String
        let subject: String
        let commentId: String?
        var id: String { externalId + (commentId ?? "") }
    }

    private struct Room: Identifiable, Hashable {
        let externalId: String
        let title: String
        let postId: String?
        var id: String { externalId + (postId ?? "") }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $section) {
                    ForEach(AppNotification.Section.allCases, id: \.self) { value in
                        let count = unreadCount(in: value)
                        Text(count > 0 ? "\(value.rawValue) (\(count))" : value.rawValue).tag(value)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)
                .padding(.bottom, 10)

                Divider().overlay(AppTheme.border)

                if shown.isEmpty && !notifications.isLoading {
                    empty
                } else {
                    list
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppTheme.background)
            .navigationTitle("Notifications")
        }
        .sheet(item: $openingThread) { thread in
            CommentsSheet(
                externalId: thread.externalId,
                subject: thread.subject,
                jumpToCommentId: thread.commentId
            )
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
        .onAppear { notifications.isVisible = true }
        .onDisappear { notifications.isVisible = false }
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

                ForEach(shown) { item in
                    if item.opensComments, let externalId = item.externalId {
                        Button {
                            openingThread = Thread(
                                externalId: externalId,
                                subject: item.subjectTitle ?? "Story",
                                commentId: item.targetId
                            )
                        } label: {
                            row(item)
                        }
                        .buttonStyle(.plain)
                    } else if item.opensDiscussion, let externalId = item.externalId {
                        Button {
                            openingRoom = Room(
                                externalId: externalId,
                                title: item.subjectTitle ?? "Discussion",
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

                if let title = item.subjectTitle, !title.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: item.section == .news ? "newspaper.fill" : "trophy.fill")
                            .font(.system(size: 9))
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

            if item.opensDiscussion || item.opensComments {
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
        case .commentLike: return AppTheme.signalBad
        case .commentReply: return AppTheme.signalLive
        case .other: return AppTheme.textTertiary
        }
    }

    /// The notifications for the section on screen.
    private var shown: [AppNotification] {
        notifications.items.filter { $0.section == section }
    }

    private func unreadCount(in section: AppNotification.Section) -> Int {
        notifications.items.filter { $0.section == section && !$0.isRead }.count
    }

    private var empty: some View {
        VStack(spacing: 10) {
            Image(systemName: "bell")
                .font(.system(size: 40))
                .foregroundStyle(AppTheme.textTertiary)
            Text(section == .news ? "Nothing on your comments yet" : "Nothing yet")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(AppTheme.textPrimary)
            Text(section == .news
                 ? "Likes and replies on the comments you leave will show up here."
                 : "Team-up requests, new connections, replies in a discussion and closing deadlines all show up here.")
                .font(.subheadline)
                .foregroundStyle(AppTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
