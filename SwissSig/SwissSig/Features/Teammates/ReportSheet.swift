import SwiftUI

/// Reporting a profile or a message.
///
/// Deliberately short. Someone reporting abuse is not in the mood for a form, and every
/// extra field is a reason to give up and leave the content up instead.
struct ReportSheet: View {
    enum Target {
        case profile(userId: String, name: String)
        case post(postId: String, author: String)

        var wireType: String {
            switch self {
            case .profile: return "PROFILE"
            case .post: return "POST"
            }
        }

        var wireId: String {
            switch self {
            case .profile(let userId, _): return userId
            case .post(let postId, _): return postId
            }
        }

        var subject: String {
            switch self {
            case .profile(_, let name): return "\(name)'s profile"
            case .post(_, let author): return "a message from \(author)"
            }
        }
    }

    let target: Target
    /// Offered alongside reporting, because the two usually want doing together.
    var onBlock: (() -> Void)?

    @EnvironmentObject private var environment: AppEnvironment
    @Environment(\.dismiss) private var dismiss

    @State private var reason: ReportReason = .spam
    @State private var detail = ""
    @State private var isSending = false
    @State private var didSend = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if didSend { sentState } else { form }
            }
            .background(AppTheme.background)
            .navigationTitle("Report")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(didSend ? "Done" : "Cancel") { dismiss() }
                }
                if !didSend {
                    ToolbarItem(placement: .confirmationAction) {
                        Button {
                            Task { await send() }
                        } label: {
                            if isSending {
                                ProgressView().tint(AppTheme.textPrimary)
                            } else {
                                Text("Send").fontWeight(.semibold)
                            }
                        }
                        .disabled(isSending)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }

    private var form: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("What's wrong with \(target.subject)?")
                    .font(AppType.body)
                    .foregroundStyle(AppTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: 0) {
                    ForEach(Array(ReportReason.allCases.enumerated()), id: \.element) { position, value in
                        if position > 0 { Divider().overlay(AppTheme.border) }
                        Button {
                            reason = value
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: reason == value ? "largecircle.fill.circle" : "circle")
                                    .font(AppType.glyph)
                                    .foregroundStyle(reason == value ? AppTheme.signalLive : AppTheme.textTertiary)
                                Text(value.title)
                                    .font(AppType.body)
                                    .foregroundStyle(AppTheme.textPrimary)
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 13)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, AppMetrics.l)
                .glassEffect(.regular, in: .rect(cornerRadius: AppMetrics.cardRadius))

                VStack(alignment: .leading, spacing: 6) {
                    Text("Anything to add? (optional)")
                        .font(AppType.label)
                        .foregroundStyle(AppTheme.textTertiary)
                    TextField("", text: $detail, axis: .vertical)
                        .lineLimit(3...6)
                        .textFieldStyle(.plain)
                        .font(AppType.body)
                        .foregroundStyle(AppTheme.textPrimary)
                        .padding(.horizontal, AppMetrics.l)
                        .padding(.vertical, AppMetrics.s)
                        .background(AppTheme.surfaceRaised, in: RoundedRectangle(cornerRadius: AppMetrics.controlRadius))
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(AppType.subhead)
                        .foregroundStyle(AppTheme.signalBad)
                }
            }
            .padding(.horizontal, AppMetrics.gutter)
            .padding(.top, AppMetrics.l)
            .padding(.bottom, AppMetrics.xl)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var sentState: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(AppType.glyphHero)
                .foregroundStyle(AppTheme.signalGood)
            Text("Thanks — we'll take a look")
                .font(AppType.heading)
                .foregroundStyle(AppTheme.textPrimary)
            Text("Reported content is reviewed, and messages reported by several people are hidden automatically.")
                .font(AppType.body)
                .foregroundStyle(AppTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            if let onBlock {
                Button {
                    onBlock()
                    dismiss()
                } label: {
                    Text("Also block this person")
                        .font(AppType.button)
                        .foregroundStyle(AppTheme.signalBad)
                        .padding(.horizontal, AppMetrics.xl)
                        .frame(height: AppMetrics.primaryHeight)
                        .glassEffect(.regular.interactive(), in: .capsule)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, 6)
            }
            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private func send() async {
        isSending = true
        errorMessage = nil

        do {
            let _: ReportResponseDTO = try await environment.apiClient.send(
                .reportContent,
                body: ReportRequest(
                    targetType: target.wireType,
                    targetId: target.wireId,
                    reason: reason.rawValue,
                    detail: detail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? nil
                        : detail.trimmingCharacters(in: .whitespacesAndNewlines)
                )
            )
            didSend = true
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? "Couldn't send that report."
        }

        isSending = false
    }
}
