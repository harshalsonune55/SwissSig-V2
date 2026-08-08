import SwiftUI
import UIKit

/// One shared room per hackathon, styled as a terminal session.
///
/// The flat black background is the point: every other surface in this app is glass, so the
/// contrast is what makes the room read as a different kind of place rather than another
/// list. It is the one screen that deliberately refuses the house style.
struct HackathonDiscussionSheet: View {
    /// An id and a title, not a whole `Hackathon`. Those are the only two things the room
    /// ever needed, and asking for the full listing meant the room could only be opened
    /// from a screen that already had one — which the notifications tab does not.
    let externalId: String
    let title: String
    /// A message to scroll to on opening, for arriving from a notification about it.
    var jumpToPostId: String?

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var appState: AppState
    @StateObject private var viewModel = DiscussionViewModel()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var isComposerFocused: Bool
    @State private var reportingPost: HackathonPost?
    /// A quoted message the reader has asked to be taken to.
    @State private var jumpTarget: String?
    /// Briefly marks the message jumped to, so it is obvious which one it was.
    @State private var highlighted: String?
    /// Short-lived note when a quote points at something no longer reachable.
    @State private var notice: String?

    private var room: String { TerminalStyle.handle(for: title) }

    /// The reader's own handle, for the empty room's prompt.
    ///
    /// Prefers the name they set on their profile and falls back to the account address's
    /// local part — the same order `authorNameFor` uses on the server, so the prompt they
    /// see before posting matches the one their first message will carry. It previously
    /// said "guest", which is nobody.
    private var myHandle: String {
        let name = environment.userDefaultsStore.displayName?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let name, !name.isEmpty { return TerminalStyle.handle(for: name) }
        if let preferred = appState.currentUser?.preferredName, !preferred.isEmpty {
            return TerminalStyle.handle(for: preferred)
        }
        return "you"
    }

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
        .sheet(item: $reportingPost) { post in
            ReportSheet(
                target: .post(postId: post.id, author: post.authorName),
                onBlock: { Task { await block(post.authorId) } }
            )
        }
        .task {
            viewModel.configure(apiClient: environment.apiClient, externalId: externalId)
            await viewModel.loadIfNeeded()
            // Arriving from a notification about a particular message: go to it once the
            // room has something in it.
            if let jumpToPostId { jumpTarget = jumpToPostId }
        }
        // Joined while the room is on screen and left when it is not, so the server only
        // broadcasts to people actually reading. A refresh on return covers anything that
        // happened while the socket was down or the app was away.
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await viewModel.refresh()
            environment.realtime.join(externalId)
        }
        .onDisappear { environment.realtime.leave(externalId) }
        .onReceive(environment.realtime.events) { event in
            switch event {
            case .message(let room, let post) where room == externalId:
                viewModel.receive(post, myUserId: appState.currentUser?.id)
            case .messageDeleted(let room, let postId) where room == externalId:
                viewModel.remove(postId: postId)
            default:
                break
            }
        }
    }

    /// The session header, as a shell would print it.
    private var banner: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("swisssig discussion — \(title)")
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
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        olderHeader

                        ForEach(viewModel.posts) { post in
                            SwipeToReply {
                                viewModel.replyingTo = post
                                isComposerFocused = true
                            } content: {
                                line(for: post)
                            }
                            .id(post.id)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                // Opens on the newest line, which is where a terminal leaves you, and stays
                // pinned there as the content grows — which is what keeps the view in place
                // when the keyboard comes up.
                .defaultScrollAnchor(.bottom)
                .defaultScrollAnchor(.bottom, for: .sizeChanges)
                .scrollDismissesKeyboard(.interactively)
                // Keyed on the *last* message's id rather than the count, which matters:
                // loading earlier messages prepends rows and raises the count too, and
                // scrolling to the bottom then would throw the reader out of the history
                // they just asked for. The last id only changes when something arrives at
                // the end.
                .onChange(of: viewModel.posts.last?.id) { _, _ in
                    follow(proxy)
                }
                .onChange(of: isComposerFocused) { _, focused in
                    guard focused else { return }
                    follow(proxy)
                }
                .onChange(of: viewModel.replyingTo?.id) { _, target in
                    guard target != nil else { return }
                    follow(proxy)
                }
                .onChange(of: jumpTarget) { _, target in
                    guard let target else { return }
                    Task { await jump(to: target, using: proxy) }
                }
                // The rows are laid out lazily, so on first open the last id often exists
                // before the view that carries it does and `scrollTo` has nothing to find.
                .onAppear { follow(proxy) }
            }
        }
    }

    /// Takes the reader to a quoted message, fetching older pages if it is not loaded yet.
    private func jump(to postId: String, using proxy: ScrollViewProxy) async {
        defer { jumpTarget = nil }

        guard await viewModel.loadUntilVisible(postId) else {
            show("couldn't find that message")
            return
        }

        withAnimation(.easeInOut(duration: 0.3)) {
            proxy.scrollTo(postId, anchor: .center)
        }
        highlighted = postId
        UIImpactFeedbackGenerator(style: .light).impactOccurred()

        // Long enough to catch the eye after the scroll settles, short enough not to linger
        // as though the message were selected.
        try? await Task.sleep(for: .milliseconds(1600))
        if highlighted == postId { highlighted = nil }
    }

    private func show(_ message: String) {
        notice = message
        Task {
            try? await Task.sleep(for: .seconds(2))
            if notice == message { notice = nil }
        }
    }

    /// Puts the newest line back in view, twice.
    ///
    /// Once immediately, so sending feels instant, and once after the keyboard has finished
    /// animating. The second pass is the one that actually matters on focus: `@FocusState`
    /// flips the moment the field is tapped, but the viewport does not shrink until the
    /// keyboard has finished moving — so a single scroll lands correctly and is then pushed
    /// straight back out of view by the resize.
    ///
    /// It also covers first open, where the lazy rows may not exist yet when the id arrives
    /// and `scrollTo` has nothing to find.
    private func follow(_ proxy: ScrollViewProxy) {
        guard let newest = viewModel.posts.last?.id else { return }

        withAnimation(.easeOut(duration: 0.2)) {
            proxy.scrollTo(newest, anchor: .bottom)
        }

        Task {
            // Comfortably past the system keyboard animation, which runs about 250ms.
            try? await Task.sleep(for: .milliseconds(350))
            guard let settled = viewModel.posts.last?.id else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                proxy.scrollTo(settled, anchor: .bottom)
            }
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
            if let quoted = post.replyToExcerpt {
                Button {
                    // Nil when the quoted message was deleted — the quote survives it, so
                    // there is text to show but nothing to jump to.
                    guard let target = post.replyToId else {
                        show("that message was deleted")
                        return
                    }
                    jumpTarget = target
                } label: {
                    HStack(spacing: 6) {
                        Rectangle()
                            .fill(TerminalStyle.prompt.opacity(0.6))
                            .frame(width: 2)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(post.replyToAuthorName ?? "someone")
                                .font(TerminalStyle.meta)
                                .foregroundStyle(TerminalStyle.prompt.opacity(0.8))
                            Text(quoted)
                                .font(TerminalStyle.meta)
                                .foregroundStyle(TerminalStyle.dim)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.bottom, 2)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Replying to \(post.replyToAuthorName ?? "someone"): \(quoted)")
                .accessibilityHint("Jumps to that message")
                .accessibilityAddTraits(.isButton)
            }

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
                Menu {
                    if post.isMine {
                        Button("Delete", role: .destructive) {
                            Task { await viewModel.delete(post) }
                        }
                    } else {
                        // Every message somebody else wrote is reportable and its author
                        // blockable, from the message itself — a report button you have to
                        // go and find is one nobody uses.
                        Button("Report message", systemImage: "flag") { reportingPost = post }
                        Button("Block \(post.authorName)", systemImage: "hand.raised", role: .destructive) {
                            Task { await block(post.authorId) }
                        }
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
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(
            highlighted == post.id ? TerminalStyle.prompt.opacity(0.14) : .clear,
            in: RoundedRectangle(cornerRadius: 6)
        )
        .animation(.easeInOut(duration: 0.25), value: highlighted)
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
                Text("\(myHandle)@\(room):~$ ")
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
            if let notice {
                Text(notice)
                    .font(TerminalStyle.meta)
                    .foregroundStyle(TerminalStyle.dim)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.opacity)
            }

            if let target = viewModel.replyingTo {
                HStack(spacing: 8) {
                    Image(systemName: "arrowshape.turn.up.left.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(TerminalStyle.prompt)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("replying to \(target.authorName)")
                            .font(TerminalStyle.meta)
                            .foregroundStyle(TerminalStyle.prompt)
                        Text(target.body)
                            .font(TerminalStyle.meta)
                            .foregroundStyle(TerminalStyle.dim)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Button {
                        viewModel.replyingTo = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(TerminalStyle.dim)
                            .frame(width: 30, height: 30)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Cancel reply")
                }
                .padding(.leading, 10)
                .background(TerminalStyle.prompt.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }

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

                    // A real placeholder rather than an empty one with a decorative cursor
                    // beside it. The cursor used to live here, at the trailing edge of the
                    // row, where it both looked detached from the prompt and swallowed taps
                    // meant for the field.
                    TextField("message", text: $viewModel.draft, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(TerminalStyle.input)
                        .foregroundStyle(AppTheme.textPrimary)
                        .tint(TerminalStyle.prompt)
                        .lineLimit(1...5)
                        .focused($isComposerFocused)
                        .accessibilityLabel("Message")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(AppTheme.surfaceRaised, in: RoundedRectangle(cornerRadius: 10))
                // The whole field, including its padding, focuses the input. Without this
                // only the glyphs themselves are a target.
                .contentShape(RoundedRectangle(cornerRadius: 10))
                .onTapGesture { isComposerFocused = true }

                Button {
                    // Focus is deliberately kept. Dismissing the keyboard after each send
                    // is right for a comment you leave once and wrong for a conversation —
                    // it made every follow-up message a tap on the field first.
                    Task { await viewModel.post() }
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

    /// Blocks a poster and refreshes, so their messages leave the room immediately rather
    /// than lingering until the next poll.
    private func block(_ userId: String) async {
        let _: BlockResponseDTO? = try? await environment.apiClient.send(
            .blockUser,
            body: BlockUserRequest(userId: userId)
        )
        await viewModel.refresh()
    }

    private func timestamp(_ date: Date?) -> String {
        guard let date else { return "--:--" }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}
