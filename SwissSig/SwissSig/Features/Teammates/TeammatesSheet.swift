import SwiftUI

/// Everyone who has said they're ready to team up for one hackathon.
struct TeammatesSheet: View {
    let hackathon: Hackathon
    /// Reports the roster size back so the card that opened this sheet can badge the same
    /// number, rather than the two disagreeing until the page is reloaded.
    var onReadyCountChange: ((Int) -> Void)?

    @EnvironmentObject private var environment: AppEnvironment
    @StateObject private var viewModel = TeammateListViewModel()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @State private var selected: TeammateProfile?
    @State private var editingProfile = false
    @State private var note = ""
    @State private var showingNoteField = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                readyBanner
                Divider().overlay(AppTheme.border)
                roster
            }
            .background(AppTheme.background)
            .navigationTitle("Find teammates")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .navigationDestination(isPresented: $editingProfile) {
                ProfileEditView()
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
        .sheet(item: $selected) { person in
            TeammateProfileSheet(person: person, hackathon: hackathon)
        }
        .task {
            viewModel.configure(apiClient: environment.apiClient, externalId: hackathon.id)
            await viewModel.loadIfNeeded()
        }
        // Cancelled when the sheet closes, and torn down when the app is backgrounded, so
        // the roster is never polled on behalf of something nobody is looking at.
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await viewModel.watchRoster()
        }
        .onChange(of: viewModel.readyTotal) { _, total in
            onReadyCountChange?(total)
        }
    }

    // MARK: - The caller's own presence

    private var readyBanner: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: viewModel.isReady ? "checkmark.circle.fill" : "person.badge.plus")
                    .font(.system(size: 18))
                    .foregroundStyle(viewModel.isReady ? AppTheme.signalGood : AppTheme.signalLive)

                VStack(alignment: .leading, spacing: 2) {
                    Text(viewModel.isReady ? "You're on this list" : "Ready to connect?")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text(viewModel.isReady
                         ? "Others looking for a team can see your profile."
                         : "Let others building for this hackathon find you.")
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                Button {
                    if viewModel.isReady || !showingNoteField {
                        Task { await viewModel.toggleReady(note: note.isEmpty ? nil : note) }
                        showingNoteField = false
                    } else {
                        Task { await viewModel.toggleReady(note: note.isEmpty ? nil : note) }
                    }
                } label: {
                    Group {
                        if viewModel.isTogglingReady {
                            ProgressView().tint(.black)
                        } else {
                            Text(viewModel.isReady ? "Leave" : "I'm ready")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(viewModel.isReady ? AppTheme.textPrimary : .black)
                        }
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 36)
                    .background(viewModel.isReady ? AnyShapeStyle(.white.opacity(0.12)) : AnyShapeStyle(Color.white),
                                in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(viewModel.isTogglingReady)
            }

            if viewModel.needsProfile {
                Button {
                    editingProfile = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(AppTheme.signalNeutral)
                        Text("Add your college or a speciality first")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(AppTheme.textTertiary)
                    }
                    .padding(12)
                    .background(AppTheme.signalNeutral.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    .contentShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            } else if let errorMessage = viewModel.errorMessage, viewModel.teammates.isEmpty == false || viewModel.isReady {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(AppTheme.signalBad)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    // MARK: - Roster

    @ViewBuilder
    private var roster: some View {
        if viewModel.isEmpty {
            emptyState
        } else {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(viewModel.teammates) { person in
                        Button {
                            selected = person
                        } label: {
                            TeammateRowView(person: person)
                        }
                        .buttonStyle(.plain)
                    }

                    footer
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .refreshable { await viewModel.refresh() }
        }
    }

    @ViewBuilder
    private var footer: some View {
        Group {
            if viewModel.isLoading {
                ProgressView().tint(AppTheme.textSecondary)
            } else if viewModel.pagingHalted && viewModel.canLoadMore {
                Button {
                    Task { await viewModel.retryPaging() }
                } label: {
                    Text(viewModel.errorMessage == nil ? "Load more" : "Try again")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .padding(.horizontal, 24)
                        .frame(height: 40)
                        .glassEffect(.regular.interactive(), in: .capsule)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        // Guarded by `pagingHalted`, so a failure ends the sequence instead of restarting it.
        .task(id: viewModel.teammates.count) { await viewModel.loadMore() }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "person.2")
                .font(.system(size: 40))
                .foregroundStyle(AppTheme.textTertiary)
            Text(viewModel.isReady ? "You're first" : "Nobody yet")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(AppTheme.textPrimary)
            Text(viewModel.isReady
                 ? "You'll see people here as they join."
                 : "Be the first to say you're looking for a team.")
                .font(.subheadline)
                .foregroundStyle(AppTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

/// One person on the roster.
struct TeammateRowView: View {
    let person: TeammateProfile

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            AvatarImageView(avatar: person.avatar, customImage: nil, size: 46)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(person.displayName)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(1)

                    Spacer(minLength: 0)

                    connectionBadge
                }

                if let headline = person.headline, !headline.isEmpty {
                    Text(headline)
                        .font(.system(size: 13))
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)
                }

                if let college = person.college, !college.isEmpty {
                    HStack(spacing: 5) {
                        Image(systemName: "graduationcap.fill")
                            .font(.system(size: 10))
                        Text(college)
                            .font(.system(size: 12))
                            .lineLimit(1)
                    }
                    .foregroundStyle(AppTheme.textTertiary)
                }

                if !person.specialities.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(person.specialities.prefix(3), id: \.self) { speciality in
                            Text(speciality)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Hackathon.themeTint(for: speciality))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Hackathon.themeTint(for: speciality).opacity(0.16), in: Capsule())
                        }
                        if person.specialities.count > 3 {
                            Text("+\(person.specialities.count - 3)")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(AppTheme.textTertiary)
                        }
                    }
                }

                if let note = person.readyNote, !note.isEmpty {
                    Text(note)
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 1)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
        .contentShape(RoundedRectangle(cornerRadius: 20))
    }

    @ViewBuilder
    private var connectionBadge: some View {
        switch person.state {
        case .connected:
            badge("Connected", tint: AppTheme.signalGood, icon: "checkmark")
        case .pendingOutgoing:
            badge("Requested", tint: AppTheme.textTertiary, icon: "clock")
        case .pendingIncoming:
            badge("Wants to connect", tint: AppTheme.signalLive, icon: "envelope.fill")
        case .none:
            EmptyView()
        }
    }

    private func badge(_ text: String, tint: Color, icon: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 9, weight: .bold))
            Text(text).font(.system(size: 10, weight: .heavy))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(tint.opacity(0.15), in: Capsule())
    }
}
