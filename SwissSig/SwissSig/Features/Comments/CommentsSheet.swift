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

    @EnvironmentObject private var environment: AppEnvironment
    @StateObject private var viewModel = CommentsViewModel()
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isComposerFocused: Bool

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
            viewModel.configure(apiClient: environment.apiClient, externalId: externalId)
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
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(viewModel.comments) { comment in
                        row(for: comment)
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

            Text(comment.body)
                .font(.system(size: 15))
                .foregroundStyle(AppTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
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
