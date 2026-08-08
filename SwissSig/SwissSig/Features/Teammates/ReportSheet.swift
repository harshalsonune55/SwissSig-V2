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
                    .font(.system(size: 15))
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
                                    .font(.system(size: 17))
                                    .foregroundStyle(reason == value ? AppTheme.signalLive : AppTheme.textTertiary)
                                Text(value.title)
                                    .font(.system(size: 15))
                                    .foregroundStyle(AppTheme.textPrimary)
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 13)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .glassEffect(.regular, in: .rect(cornerRadius: 20))

                VStack(alignment: .leading, spacing: 6) {
                    Text("Anything to add? (optional)")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AppTheme.textTertiary)
                    TextField("", text: $detail, axis: .vertical)
                        .lineLimit(3...6)
                        .textFieldStyle(.plain)
                        .font(.system(size: 15))
                        .foregroundStyle(AppTheme.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(AppTheme.surfaceRaised, in: RoundedRectangle(cornerRadius: 12))
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(AppTheme.signalBad)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var sentState: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 44))
                .foregroundStyle(AppTheme.signalGood)
            Text("Thanks — we'll take a look")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(AppTheme.textPrimary)
            Text("Reported content is reviewed, and messages reported by several people are hidden automatically.")
                .font(.system(size: 13))
                .foregroundStyle(AppTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            if let onBlock {
                Button {
                    onBlock()
                    dismiss()
                } label: {
                    Text("Also block this person")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AppTheme.signalBad)
                        .padding(.horizontal, 24)
                        .frame(height: 46)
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
