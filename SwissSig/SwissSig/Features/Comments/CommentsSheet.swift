import SwiftUI

/// The comment thread for one story or clip.
///
/// Deliberately one component for both surfaces: a card and a Short share the same
/// `externalId` identity, so the thread on a clip is the thread on the story, and there is
/// no reason for the reader to meet two different comment screens.
struct CommentsSheet: View {
    let externalId: String
    /// Shown above the thread so the reader can see what they are commenting on.
    let subject: String
    /// A comment to scroll to on opening, for arriving from a notification about it.
    var jumpToCommentId: String?

    @EnvironmentObject private var environment: AppEnvironment
    @StateObject private var viewModel = CommentsViewModel()
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isComposerFocused: Bool
    @State private var highlighted: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                subjectHeader

                Divider().overlay(AppTheme.border)

                thread

                composer
            }
            .background(AppTheme.background)
            .navigationTitle("Comments")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
        .task {
            viewModel.configure(apiClient: environment.apiClient, externalId: externalId, subject: subject)
            await viewModel.loadIfNeeded()
        }
    }

    private var subjectHeader: some View {
        Text(subject)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(AppTheme.textSecondary)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
    }

    @ViewBuilder
    private var thread: some View {
        if viewModel.isEmpty {
            emptyState
        } else {
            ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(viewModel.comments) { comment in
                        SwipeToReply {
                            viewModel.replyingTo = comment
                            isComposerFocused = true
                        } content: {
                            row(for: comment)
                        }
                        .id(comment.id)
                        .background(
                            highlighted == comment.id ? AppTheme.signalLive.opacity(0.12) : .clear
                        )
                        .animation(.easeInOut(duration: 0.25), value: highlighted)
                        .task { await viewModel.loadMoreIfNeeded(current: comment) }

                        Divider()
                            .overlay(AppTheme.border)
                            .padding(.leading, 20)
                    }

                    if viewModel.isLoading {
                        ProgressView()
                            .tint(AppTheme.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .task(id: viewModel.comments.count) {
                guard let jumpToCommentId, highlighted == nil,
                      viewModel.comments.contains(where: { $0.id == jumpToCommentId }) else { return }
                withAnimation(.easeInOut(duration: 0.3)) {
                    proxy.scrollTo(jumpToCommentId, anchor: .center)
                }
                highlighted = jumpToCommentId
                try? await Task.sleep(for: .milliseconds(1800))
                highlighted = nil
            }
            }
        }
    }

    private func row(for comment: Comment) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(comment.authorName)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)

                Text(relativeTime(comment.postedAt))
                    .font(.system(size: 12))
                    .foregroundStyle(AppTheme.textTertiary)

                Spacer(minLength: 0)

                if comment.isMine {
                    Menu {
                        Button("Delete", role: .destructive) {
                            Task { await viewModel.delete(comment) }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(AppTheme.textTertiary)
                            .frame(width: 32, height: 24)
                            .contentShape(Rectangle())
                    }
                }
            }

            if let quoted = comment.replyToExcerpt {
                HStack(spacing: 6) {
                    Rectangle()
                        .fill(AppTheme.signalLive.opacity(0.6))
                        .frame(width: 2)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(comment.replyToAuthorName ?? "someone")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(AppTheme.signalLive.opacity(0.9))
                        Text(quoted)
                            .font(.system(size: 12))
                            .foregroundStyle(AppTheme.textTertiary)
                            .lineLimit(2)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Replying to \(comment.replyToAuthorName ?? "someone"): \(quoted)")
            }

            Text(comment.body)
                .font(.system(size: 15))
                .foregroundStyle(AppTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 14) {
                Button {
                    Task { await viewModel.toggleLike(comment) }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: comment.isLiked ? "heart.fill" : "heart")
                            .font(.system(size: 13, weight: .semibold))
                        if comment.likeCount > 0 {
                            Text("\(comment.likeCount)")
                                .font(.system(size: 12, weight: .semibold))
                                .monospacedDigit()
                        }
                    }
                    .foregroundStyle(comment.isLiked ? AppTheme.signalBad : AppTheme.textTertiary)
                    // 30pt of glyph, 44pt of target.
                    .padding(.vertical, 7)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(comment.isLiked ? "Unlike" : "Like")

                Button {
                    viewModel.replyingTo = comment
                    isComposerFocused = true
                } label: {
                    Text("Reply")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppTheme.textTertiary)
                        .padding(.vertical, 7)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "bubble.left.and.bubble.right")
                .font(.system(size: 40))
                .foregroundStyle(AppTheme.textTertiary)
            Text("No comments yet")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(AppTheme.textPrimary)
            Text("Be the first to say something.")
                .font(.subheadline)
                .foregroundStyle(AppTheme.textSecondary)
            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var composer: some View {
        VStack(spacing: 8) {
            if let errorMessage = viewModel.errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(AppTheme.signalBad)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let target = viewModel.replyingTo {
                HStack(spacing: 8) {
                    Image(systemName: "arrowshape.turn.up.left.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(AppTheme.signalLive)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Replying to \(target.authorName)")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(AppTheme.signalLive)
                        Text(target.body)
                            .font(.system(size: 11))
                            .foregroundStyle(AppTheme.textTertiary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Button { viewModel.replyingTo = nil } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(AppTheme.textTertiary)
                            .frame(width: 30, height: 30)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Cancel reply")
                }
                .padding(.leading, 10)
                .background(AppTheme.signalLive.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            }

            HStack(alignment: .bottom, spacing: 10) {
                TextField("Add a comment…", text: $viewModel.draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1...5)
                    .focused($isComposerFocused)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(AppTheme.surfaceRaised, in: RoundedRectangle(cornerRadius: 18))

                Button {
                    Task {
                        await viewModel.post()
                        isComposerFocused = false
                    }
                } label: {
                    Image(systemName: viewModel.isPosting ? "ellipsis" : "arrow.up")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(viewModel.canPost ? .black : AppTheme.textTertiary)
                        .frame(width: 38, height: 38)
                        .background(viewModel.canPost ? Color.white : AppTheme.surfaceRaised, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!viewModel.canPost)
                .animation(.easeInOut(duration: 0.15), value: viewModel.canPost)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(AppTheme.background)
        .overlay(alignment: .top) { Divider().overlay(AppTheme.border) }
    }

    private func relativeTime(_ date: Date?) -> String {
        guard let date else { return "" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
