import SwiftUI
import PhotosUI

struct ProfileView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var appState: AppState
    @StateObject private var viewModel = ProfileViewModel()
    @State private var showingAvatarPicker = false
    @State private var pendingRequests = 0

    private var activity: ActivityLog { environment.activityLog }
    private var profileImages: ProfileImageStore { environment.profileImageStore }

    private var avatar: Avatar {
        environment.userDefaultsStore.avatarIndex.map(Avatar.init(index:))
            ?? Avatar.forKey(appState.currentUser?.id ?? appState.currentUser?.email)
    }

    private var displayName: String {
        environment.userDefaultsStore.displayName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            ?? appState.currentUser?.email
            ?? "Reader"
    }

    private var rank: UserRank { UserRank.forActivity(activity.total) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    header
                    teammateProfileLink
                    connectionsLink
                    passedStoriesLink
                    blockedAccountsLink
                    rankCard
                    activityCard
                    statsCard
                    logoutButton
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 40)
            }
            .scrollBounceBehavior(.basedOnSize)
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showingAvatarPicker) {
                AvatarPickerView(selected: avatar, imageStore: profileImages) { picked in
                    environment.userDefaultsStore.avatarIndex = picked.index
                    // Choosing an illustrated face is also how you go back to one, so the
                    // photo has to go with it.
                    profileImages.clear()
                    showingAvatarPicker = false
                }
            }
        }
    }

    /// Avatar first and centred, with the name directly underneath it.
    private var header: some View {
        VStack(spacing: 14) {
            Button {
                showingAvatarPicker = true
            } label: {
                AvatarImageView(
                    avatar: avatar,
                    customImage: profileImages.image,
                    size: 116,
                    borderWidth: 2,
                    borderColor: .white.opacity(0.18)
                )
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "pencil")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .frame(width: 32, height: 32)
                        .glassEffect(.regular.interactive(), in: .circle)
                }
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)

            VStack(spacing: 4) {
                Text(displayName)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .multilineTextAlignment(.center)

                if let email = appState.currentUser?.email, email != displayName {
                    Text(email)
                        .font(.footnote)
                        .foregroundStyle(AppTheme.textTertiary)
                }
            }
        }
        .padding(.top, 12)
    }

    /// The way into the teammate profile. Separate from the account identity above it,
    /// because this is the part other people see.
    private var teammateProfileLink: some View {
        NavigationLink {
            ProfileEditView()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "person.text.rectangle.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(AppTheme.signalLive)
                    .frame(width: 22)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Teammate profile")
                        .font(.system(size: 15))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text("College, specialities and how people reach you")
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.textTertiary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.textTertiary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 20))
            .contentShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
    }

    /// Requests and connections, with a count of what's waiting.
    ///
    /// The count comes from one request when this screen appears — not a timer. A polling
    /// badge is the same class of mistake as the paging loop that once exhausted the API's
    /// rate limit.
    private var connectionsLink: some View {
        NavigationLink {
            ConnectionsView()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "person.2.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(AppTheme.signalGood)
                    .frame(width: 22)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Connections")
                        .font(.system(size: 15))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text(pendingRequests > 0
                         ? "^[\(pendingRequests) request](inflect: true) waiting"
                         : "People you've teamed up with")
                        .font(.system(size: 12))
                        .foregroundStyle(pendingRequests > 0 ? AppTheme.signalLive : AppTheme.textTertiary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                if pendingRequests > 0 {
                    Text("\(pendingRequests)")
                        .font(.system(size: 12, weight: .heavy))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .frame(minWidth: 22, minHeight: 22)
                        .background(AppTheme.signalBad, in: Capsule())
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.textTertiary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 20))
            .contentShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .task {
            let response: PendingCountResponseDTO? = try? await environment.apiClient.send(.pendingRequestCount)
            pendingRequests = response?.pending ?? 0
        }
    }

    /// Passed stories, moved off the tab bar to make room for notifications.
    private var passedStoriesLink: some View {
        NavigationLink {
            DislikedView()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "hand.thumbsdown.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(AppTheme.signalNeutral)
                    .frame(width: 22)
                Text("Passed stories")
                    .font(.system(size: 15))
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.textTertiary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 20))
            .contentShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
    }

    private var blockedAccountsLink: some View {
        NavigationLink {
            BlockedAccountsView()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(AppTheme.textSecondary)
                    .frame(width: 22)
                Text("Blocked accounts")
                    .font(.system(size: 15))
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.textTertiary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 20))
            .contentShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
    }

    private var rankCard: some View {
        card {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Image(systemName: rank.symbol)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(rank.tint)
                        .frame(width: 44, height: 44)
                        .background(rank.tint.opacity(0.16), in: Circle())

                    VStack(alignment: .leading, spacing: 2) {
                        Text(rank.title)
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text("\(activity.total) stories swiped")
                            .font(.footnote)
                            .foregroundStyle(AppTheme.textSecondary)
                    }

                    Spacer()
                }

                ProgressView(value: rank.progress(for: activity.total))
                    .tint(rank.tint)

                Text(rank.progressLabel(for: activity.total))
                    .font(.caption)
                    .foregroundStyle(AppTheme.textTertiary)
            }
        }
    }

    private var activityCard: some View {
        card {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Activity")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Spacer()
                    Label("\(activity.currentStreak) day streak", systemImage: "flame.fill")
                        .font(.caption)
                        .foregroundStyle(activity.currentStreak > 0 ? AppTheme.signalNeutral : AppTheme.textTertiary)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    ActivityPixelChart(
                        countsByDay: activity.countsByDay,
                        busiestDay: activity.busiestDay
                    )
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }

    private var statsCard: some View {
        card {
            VStack(spacing: 0) {
                statRow(
                    title: "Liked articles",
                    value: "\(environment.savedArticlesCache.liked.count) / \(SavedArticlesCache.capLiked)",
                    icon: "heart.fill",
                    tint: AppTheme.signalGood
                )
                Divider().overlay(AppTheme.border)
                statRow(
                    title: "Disliked articles",
                    value: "\(environment.savedArticlesCache.disliked.count) / \(SavedArticlesCache.capDisliked)",
                    icon: "hand.thumbsdown.fill",
                    tint: AppTheme.signalBad
                )
                Divider().overlay(AppTheme.border)
                statRow(
                    title: "Reading language",
                    value: ReadingLanguage.named(environment.userDefaultsStore.languageCode).label,
                    icon: "character.bubble.fill",
                    tint: AppTheme.textSecondary
                )
                Divider().overlay(AppTheme.border)
                statRow(
                    title: "Local news",
                    value: countryLabel,
                    icon: "location.fill",
                    tint: AppTheme.textSecondary
                )
            }
        }
    }

    private var countryLabel: String {
        guard let code = environment.userDefaultsStore.countryCode else { return "Off" }
        return Locale.current.localizedString(forRegionCode: code) ?? code.uppercased()
    }

    private func statRow(title: String, value: String, icon: String, tint: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14))
                .foregroundStyle(tint)
                .frame(width: 22)
            Text(title)
                .foregroundStyle(AppTheme.textPrimary)
            Spacer()
            Text(value)
                .foregroundStyle(AppTheme.textSecondary)
        }
        .font(.system(size: 15))
        .padding(.vertical, 14)
    }

    private var logoutButton: some View {
        Button {
            viewModel.logout(
                appState: appState,
                cache: environment.savedArticlesCache,
                activityLog: environment.activityLog
            )
        } label: {
            Text("Log Out")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(AppTheme.signalBad)
                .frame(maxWidth: .infinity, minHeight: 52)
                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 16))
                .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular, in: .rect(cornerRadius: 20))
    }
}

/// Lets the reader swap to any face in the shipped set, or use a photo of their own.
private struct AvatarPickerView: View {
    let selected: Avatar
    @ObservedObject var imageStore: ProfileImageStore
    let onSelect: (Avatar) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var pickedItem: PhotosPickerItem?
    @State private var isImporting = false

    /// Three fixed columns rather than `.adaptive`, which sizes cells to whatever fits and
    /// then leaves the whole row hugging the leading edge — the faces looked pushed to one
    /// side at some widths. Fixed columns with a centred alignment put the grid in the
    /// middle at every size, and each cell centres its own face.
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .center), count: 3)
    private let cellSize: CGFloat = 88

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    customPhotoSection

                    VStack(spacing: 12) {
                        Text("Or pick a face")
                            .font(.footnote)
                            .fontWeight(.semibold)
                            .foregroundStyle(AppTheme.textTertiary)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(Avatar.all) { avatar in
                                Button {
                                    onSelect(avatar)
                                } label: {
                                    AvatarImageView(
                                        avatar: avatar,
                                        customImage: nil,
                                        size: cellSize,
                                        borderWidth: isChosen(avatar) ? 3 : 1,
                                        borderColor: isChosen(avatar) ? AppTheme.signalGood : .white.opacity(0.12)
                                    )
                                }
                                .buttonStyle(.plain)
                                .frame(maxWidth: .infinity)
                            }
                        }
                    }
                }
                .padding(20)
            }
            .background(AppTheme.background)
            .navigationTitle("Choose your avatar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .task(id: pickedItem) {
            guard let pickedItem else { return }
            isImporting = true
            defer { isImporting = false }

            if let data = try? await pickedItem.loadTransferable(type: Data.self),
               let image = UIImage(data: data) {
                imageStore.save(image)
                dismiss()
            }
        }
    }

    /// A photo only counts as "chosen" while there is no custom picture, otherwise both a
    /// face and the photo would read as selected at once.
    private func isChosen(_ avatar: Avatar) -> Bool {
        avatar == selected && !imageStore.hasCustomImage
    }

    private var customPhotoSection: some View {
        VStack(spacing: 12) {
            PhotosPicker(selection: $pickedItem, matching: .images, photoLibrary: .shared()) {
                ZStack {
                    if let image = imageStore.image {
                        AvatarImageView(
                            avatar: selected,
                            customImage: image,
                            size: 116,
                            borderWidth: 3,
                            borderColor: AppTheme.signalGood
                        )
                    } else {
                        Circle()
                            .strokeBorder(
                                .white.opacity(0.25),
                                style: StrokeStyle(lineWidth: 2, dash: [6, 5])
                            )
                            .frame(width: 116, height: 116)
                            .overlay {
                                VStack(spacing: 6) {
                                    Image(systemName: "photo.badge.plus")
                                        .font(.system(size: 26, weight: .light))
                                    Text("Your photo")
                                        .font(.system(size: 12, weight: .semibold))
                                }
                                .foregroundStyle(AppTheme.textSecondary)
                            }
                    }

                    if isImporting {
                        ProgressView().controlSize(.large).tint(.white)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(isImporting)

            if imageStore.hasCustomImage {
                Button("Remove photo") {
                    imageStore.clear()
                }
                .font(.footnote)
                .foregroundStyle(AppTheme.signalBad)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

#Preview {
    let environment = AppEnvironment()
    ProfileView()
        .environmentObject(environment)
        .environmentObject(environment.appState)
        .preferredColorScheme(.dark)
}
