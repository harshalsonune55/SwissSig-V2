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
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var content: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if let errorMessage = viewModel.errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(AppTheme.signalBad)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                switch tab {
                case .requests: requestsList
                case .sent: sentList
                case .connected: connectedList
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 40)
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
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(AppTheme.textSecondary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 40)
                                .background(.white.opacity(0.08), in: Capsule())
                        }
                        .buttonStyle(.plain)

                        Button {
                            Task { await viewModel.accept(request) }
                        } label: {
                            Text("Accept")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.black)
                                .frame(maxWidth: .infinity)
                                .frame(height: 40)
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
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(request.status == "ACCEPTED" ? AppTheme.signalGood : AppTheme.textTertiary)
                        Spacer(minLength: 0)
                        if request.status != "ACCEPTED" {
                            Button {
                                Task { await viewModel.withdraw(request) }
                            } label: {
                                Text("Withdraw")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(AppTheme.textSecondary)
                                    .padding(.horizontal, 16)
                                    .frame(height: 34)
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
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(AppTheme.textTertiary)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassEffect(.regular, in: .rect(cornerRadius: 20))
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
                    .font(.system(size: 14))
                    .foregroundStyle(AppTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            actions()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
    }

    private func personHeader(_ person: TeammateProfile, subtitle: String?) -> some View {
        HStack(alignment: .top, spacing: 12) {
            AvatarImageView(avatar: person.avatar, customImage: nil, size: 44)

            VStack(alignment: .leading, spacing: 3) {
                Text(person.displayName)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)

                if let headline = person.headline, !headline.isEmpty {
                    Text(headline)
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)
                }

                if let subtitle, !subtitle.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "trophy.fill").font(.system(size: 9))
                        Text(subtitle).font(.system(size: 11)).lineLimit(1)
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
                Image(systemName: icon).font(.system(size: 13)).foregroundStyle(tint).frame(width: 20)
                Text(value)
                    .font(.system(size: 14))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(AppTheme.textTertiary)
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(AppTheme.surfaceRaised, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    private func empty(icon: String, title: String, message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 36))
                .foregroundStyle(AppTheme.textTertiary)
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(AppTheme.textPrimary)
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(AppTheme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
    }
}
