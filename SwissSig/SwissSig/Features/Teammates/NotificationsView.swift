import SwiftUI

/// Everything that has happened involving the reader, newest first.
struct NotificationsView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var notifications: NotificationsViewModel

    var body: some View {
        NavigationStack {
            Group {
                if notifications.items.isEmpty && !notifications.isLoading {
                    empty
                } else {
                    list
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppTheme.background)
            .navigationTitle("Notifications")
        }
        .task {
            notifications.configure(apiClient: environment.apiClient)
            await notifications.load()
            // Opening the tab is what clears the badge — there is nothing else to read.
            notifications.markAllRead()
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
                    row(item)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 96)
        }
        .scrollIndicators(.hidden)
        .refreshable { await notifications.load() }
    }

    private func row(_ item: AppNotification) -> some View {
        HStack(alignment: .top, spacing: 12) {
            AvatarImageView(avatar: item.person.avatar, customImage: nil, size: 44)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: item.kind == .connectionRequest ? "person.badge.plus" : "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 18, height: 18)
                        .background(
                            item.kind == .connectionRequest ? AppTheme.signalLive : AppTheme.signalGood,
                            in: Circle()
                        )
                        .overlay(Circle().stroke(AppTheme.background, lineWidth: 2))
                }

            VStack(alignment: .leading, spacing: 4) {
                // One sentence rather than a name label and a separate body, so it reads as
                // a line of prose the way a notification should.
                (
                    Text(item.person.displayName).font(.system(size: 15, weight: .bold))
                        + Text(" \(item.message)").font(.system(size: 15))
                )
                .foregroundStyle(AppTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)

                if let title = item.hackathonTitle, !title.isEmpty {
                    Text(title)
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.textTertiary)
                        .lineLimit(1)
                }

                if let when = item.happenedAt {
                    Text(when.formatted(.relative(presentation: .named)))
                        .font(.system(size: 11))
                        .foregroundStyle(AppTheme.textTertiary)
                }

                if item.kind == .connectionRequest {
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
                    .padding(.top, 2)
                }
            }

            Spacer(minLength: 0)

            if notifications.isUnread(item) {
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

    private var empty: some View {
        VStack(spacing: 10) {
            Image(systemName: "bell")
                .font(.system(size: 40))
                .foregroundStyle(AppTheme.textTertiary)
            Text("Nothing yet")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(AppTheme.textPrimary)
            Text("Requests to team up and new connections show up here.")
                .font(.subheadline)
                .foregroundStyle(AppTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
