import SwiftUI

/// Requests waiting on you, requests you've sent, and the people you're connected to.
struct ConnectionsView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @StateObject private var viewModel = ConnectionsViewModel()
    @Environment(\.openURL) private var openURL

    @State private var tab: Tab = .requests

    private enum Tab: String, CaseIterable {
        case requests = "Requests"
        case sent = "Sent"
        case connected = "Connected"
    }

    var body: some View {
        VStack(spacing: 0) {
            picker
            Divider().overlay(AppTheme.border)
            content
        }
        .background(AppTheme.background)
        .navigationTitle("Connections")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            viewModel.configure(apiClient: environment.apiClient)
            await viewModel.loadIfNeeded()
        }
    }

    private var picker: some View {
        Picker("", selection: $tab) {
            ForEach(Tab.allCases, id: \.self) { value in
                if value == .requests && viewModel.pendingCount > 0 {
                    Text("\(value.rawValue) (\(viewModel.pendingCount))").tag(value)
                } else {
                    Text(value.rawValue).tag(value)
                }
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, AppMetrics.gutter)
        .padding(.vertical, AppMetrics.s)
    }

    @ViewBuilder
    private var content: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if let errorMessage = viewModel.errorMessage {
                    Text(errorMessage)
                        .font(AppType.subhead)
                        .foregroundStyle(AppTheme.signalBad)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                switch tab {
                case .requests: requestsList
                case .sent: sentList
                case .connected: connectedList
                }
            }
            .padding(.horizontal, AppMetrics.gutter)
            .padding(.top, AppMetrics.l)
            .padding(.bottom, AppMetrics.xl)
        }
        .scrollIndicators(.hidden)
        .refreshable { await viewModel.refresh() }
    }

    @ViewBuilder
    private var requestsList: some View {
        if viewModel.incoming.isEmpty {
            empty(icon: "tray", title: "No requests", message: "People who want to team up will appear here.")
        } else {
            ForEach(viewModel.incoming) { request in
                requestCard(request) {
                    HStack(spacing: 10) {
                        Button {
                            Task { await viewModel.decline(request) }
                        } label: {
                            Text("Decline")
                                .font(AppType.button)
                                .foregroundStyle(AppTheme.textSecondary)
                                .frame(maxWidth: .infinity)
                                .frame(height: AppMetrics.controlHeight)
                                .background(.white.opacity(0.08), in: Capsule())
                        }
                        .buttonStyle(.plain)

                        Button {
                            Task { await viewModel.accept(request) }
                        } label: {
                            Text("Accept")
                                .font(AppType.button)
                                .foregroundStyle(.black)
                                .frame(maxWidth: .infinity)
                                .frame(height: AppMetrics.controlHeight)
                                .background(Color.white, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .disabled(viewModel.busyRequestIDs.contains(request.id))
                    .opacity(viewModel.busyRequestIDs.contains(request.id) ? 0.5 : 1)
                }
            }
        }
    }

    @ViewBuilder
    private var sentList: some View {
        if viewModel.outgoing.isEmpty {
            empty(icon: "paperplane", title: "Nothing sent", message: "Requests you send will show here until they're answered.")
        } else {
            ForEach(viewModel.outgoing) { request in
                requestCard(request) {
                    HStack(spacing: 10) {
                        Text(request.status == "ACCEPTED" ? "Accepted" : "Waiting")
                            .font(AppType.label)
                            .foregroundStyle(request.status == "ACCEPTED" ? AppTheme.signalGood : AppTheme.textTertiary)
                        Spacer(minLength: 0)
                        if request.status != "ACCEPTED" {
                            Button {
                                Task { await viewModel.withdraw(request) }
                            } label: {
                                Text("Withdraw")
                                    .font(AppType.button)
                                    .foregroundStyle(AppTheme.textSecondary)
                                    .padding(.horizontal, AppMetrics.l)
                                    .frame(height: AppMetrics.controlHeight)
                                    .background(.white.opacity(0.08), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .disabled(viewModel.busyRequestIDs.contains(request.id))
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var connectedList: some View {
        if viewModel.connections.isEmpty {
            empty(icon: "person.2", title: "No connections yet", message: "Accepted requests appear here with their contact details.")
        } else {
            ForEach(viewModel.connections) { connection in
                VStack(alignment: .leading, spacing: 12) {
                    personHeader(connection.person, subtitle: connection.hackathonTitle)

                    if let contact = connection.person.contact, contact.hasAny {
                        VStack(spacing: 8) {
                            if let url = contact.whatsappURL, let number = contact.whatsapp {
                                contactChip("message.fill", AppTheme.signalGood, number, url)
                            }
                            if let url = contact.mailtoURL, let email = contact.email {
                                contactChip("envelope.fill", AppTheme.signalLive, email, url)
                            }
                            if let url = contact.instagramURL, let handle = contact.instagram {
                                contactChip("camera.fill", Color(hex: 0xE1306C), "@\(handle)", url)
                            }
                        }
                    }

                    Menu {
                        Button("Remove connection", role: .destructive) {
                            Task { await viewModel.disconnect(connection) }
                        }
                    } label: {
                        Text("Manage")
                            .font(AppType.label)
                            .foregroundStyle(AppTheme.textTertiary)
                    }
                }
                .padding(AppMetrics.cardPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassEffect(.regular, in: .rect(cornerRadius: AppMetrics.cardRadius))
            }
        }
    }

    // MARK: - Pieces

    private func requestCard<Actions: View>(
        _ request: ConnectionRequestItem,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            personHeader(request.person, subtitle: request.hackathonTitle)

            if let message = request.message, !message.isEmpty {
                Text(message)
                    .font(AppType.body)
                    .foregroundStyle(AppTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            actions()
        }
        .padding(AppMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: AppMetrics.cardRadius))
    }

    private func personHeader(_ person: TeammateProfile, subtitle: String?) -> some View {
        HStack(alignment: .top, spacing: 12) {
            AvatarImageView(avatar: person.avatar, customImage: nil, size: 44)

            VStack(alignment: .leading, spacing: 3) {
                Text(person.displayName)
                    .font(AppType.rowTitle)
                    .foregroundStyle(AppTheme.textPrimary)

                if let headline = person.headline, !headline.isEmpty {
                    Text(headline)
                        .font(AppType.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)
                }

                if let subtitle, !subtitle.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "trophy.fill").font(AppType.glyphSmall)
                        Text(subtitle).font(AppType.caption).lineLimit(1)
                    }
                    .foregroundStyle(AppTheme.textTertiary)
                }
            }

            Spacer(minLength: 0)
        }
    }

    private func contactChip(_ icon: String, _ tint: Color, _ value: String, _ url: URL) -> some View {
        Button {
            openURL(url)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon).font(AppType.subhead).foregroundStyle(tint).frame(width: 20)
                Text(value)
                    .font(AppType.body)
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Image(systemName: "arrow.up.right")
                    .font(AppType.glyphSmall)
                    .foregroundStyle(AppTheme.textTertiary)
            }
            .padding(.horizontal, AppMetrics.m)
            .frame(height: AppMetrics.controlHeight)
            .background(AppTheme.surfaceRaised, in: RoundedRectangle(cornerRadius: AppMetrics.controlRadius))
            .contentShape(RoundedRectangle(cornerRadius: AppMetrics.controlRadius))
        }
        .buttonStyle(.plain)
    }

    private func empty(icon: String, title: String, message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(AppType.glyphHero)
                .foregroundStyle(AppTheme.textTertiary)
            Text(title)
                .font(AppType.heading)
                .foregroundStyle(AppTheme.textPrimary)
            Text(message)
                .font(AppType.body)
                .foregroundStyle(AppTheme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
    }
}
