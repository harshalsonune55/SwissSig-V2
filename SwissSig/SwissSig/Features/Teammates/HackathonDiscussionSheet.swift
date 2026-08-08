import SwiftUI

/// One shared room per hackathon, styled as a terminal session.
///
/// The flat black background is the point: every other surface in this app is glass, so the
/// contrast is what makes the room read as a different kind of place rather than another
/// list. It is the one screen that deliberately refuses the house style.
struct HackathonDiscussionSheet: View {
    let hackathon: Hackathon

    @EnvironmentObject private var environment: AppEnvironment
    @StateObject private var viewModel = DiscussionViewModel()
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isComposerFocused: Bool

    private var room: String { TerminalStyle.handle(for: hackathon.title) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                banner
                Divider().overlay(AppTheme.border)
                transcript
                composer
            }
            .background(AppTheme.background)
            .navigationTitle("Discussion")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
        .task {
            viewModel.configure(apiClient: environment.apiClient, externalId: hackathon.id)
            await viewModel.loadIfNeeded()
        }
    }

    /// The session header, as a shell would print it.
    private var banner: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("swisssig discussion — \(hackathon.title)")
                .font(TerminalStyle.meta)
                .foregroundStyle(TerminalStyle.dim)
                .lineLimit(1)
            Text("\(viewModel.posts.count) message\(viewModel.posts.count == 1 ? "" : "s") · everyone here can read this")
                .font(TerminalStyle.meta)
                .foregroundStyle(TerminalStyle.dim.opacity(0.75))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var transcript: some View {
        if viewModel.isEmpty {
            emptyState
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    olderHeader

                    ForEach(viewModel.posts) { post in
                        line(for: post)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // Opens on the newest line, which is where a terminal leaves you.
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
        }
    }

    /// Pulling older messages is a button, not an automatic fetch on scroll.
    ///
    /// Deliberate: this room is the fifth paged list in the feature, and an automatic
    /// top-of-scroll fetch is exactly the shape of the sentinel that once looped 1,396
    /// times. Here the reader asks.
    @ViewBuilder
    private var olderHeader: some View {
        if viewModel.isLoading {
            Text("loading…")
                .font(TerminalStyle.meta)
                .foregroundStyle(TerminalStyle.dim)
                .frame(maxWidth: .infinity)
        } else if viewModel.canLoadMore {
            Button {
                Task { await viewModel.retryPaging() }
            } label: {
                Text(viewModel.errorMessage == nil ? "── load earlier messages ──" : "── try again ──")
                    .font(TerminalStyle.meta)
                    .foregroundStyle(TerminalStyle.dim)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    /// One message as a single wrapping paragraph.
    ///
    /// Built by concatenating `Text` rather than stacking views so the prompt and the body
    /// wrap as one block — an HStack would leave the body in its own narrow column and stop
    /// it reading like a terminal at all.
    private func line(for post: HackathonPost) -> some View {
        let prompt = Text("\(post.handle)@\(room):~$ ")
            .foregroundStyle(post.isMine ? TerminalStyle.prompt : AppTheme.signalLive)
        let body = Text(post.body).foregroundStyle(AppTheme.textPrimary)

        return VStack(alignment: .leading, spacing: 2) {
            (prompt + body)
                .font(TerminalStyle.body)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                Text("[\(timestamp(post.postedAt))]")
                    .font(TerminalStyle.meta)
                    .foregroundStyle(TerminalStyle.dim)
                Text(post.authorName)
                    .font(TerminalStyle.meta)
                    .foregroundStyle(TerminalStyle.dim)
                Spacer(minLength: 0)
                if post.isMine {
                    Menu {
                        Button("Delete", role: .destructive) {
                            Task { await viewModel.delete(post) }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(TerminalStyle.dim)
                            .frame(width: 30, height: 20)
                            .contentShape(Rectangle())
                    }
                }
            }
        }
        // The prompt glyphs are decoration; VoiceOver gets the sentence a person would say.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(post.authorName), \(timestamp(post.postedAt)). \(post.body)")
        .accessibilityActions {
            if post.isMine {
                Button("Delete") { Task { await viewModel.delete(post) } }
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("swisssig discussion — \(room)")
                .foregroundStyle(TerminalStyle.dim)
            Text("no messages yet.")
                .foregroundStyle(TerminalStyle.dim)
            HStack(spacing: 0) {
                Text("guest@\(room):~$ ")
                    .foregroundStyle(TerminalStyle.prompt)
                TerminalCursor()
            }
        }
        .font(TerminalStyle.body)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("No messages yet. Be the first to post.")
    }

    /// Last child of the root VStack, not a safeAreaInset — SwiftUI then lifts the whole
    /// stack above the keyboard on its own, which is how CommentsSheet does it.
    private var composer: some View {
        VStack(spacing: 8) {
            if let errorMessage = viewModel.errorMessage {
                Text(errorMessage)
                    .font(TerminalStyle.meta)
                    .foregroundStyle(AppTheme.signalBad)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(alignment: .bottom, spacing: 10) {
                HStack(alignment: .bottom, spacing: 6) {
                    Text("$")
                        .font(TerminalStyle.input)
                        .foregroundStyle(TerminalStyle.prompt)
                        .padding(.bottom, 1)
                        .accessibilityHidden(true)

                    TextField("", text: $viewModel.draft, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(TerminalStyle.input)
                        .foregroundStyle(AppTheme.textPrimary)
                        .tint(TerminalStyle.prompt)
                        .lineLimit(1...5)
                        .focused($isComposerFocused)
                        .accessibilityLabel("Message")

                    if viewModel.draft.isEmpty && !isComposerFocused {
                        TerminalCursor()
                            .padding(.bottom, 1)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(AppTheme.surfaceRaised, in: RoundedRectangle(cornerRadius: 10))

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
                .accessibilityLabel("Send")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(AppTheme.background)
        .overlay(alignment: .top) { Divider().overlay(AppTheme.border) }
    }

    private func timestamp(_ date: Date?) -> String {
        guard let date else { return "--:--" }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}
