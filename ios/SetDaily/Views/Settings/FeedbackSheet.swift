import SwiftUI

/// In-App Feedback sheet (`POST /api/feedback`).
public struct FeedbackSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var message = ""
    @State private var contact = ""
    @State private var isSending = false
    @State private var errorMessage: String?

    private let minLength = 3
    private let maxLength = 2000

    public init() {}

    public var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $message)
                        .frame(minHeight: 130)
                        .accessibilityLabel("Feedback message")
                } header: {
                    Text("Your Note")
                } footer: {
                    HStack {
                        Text("Bug reports, ideas, or anything on your mind.")
                        Spacer()
                        Text("\(message.count)/\(maxLength)")
                            .monospacedDigit()
                            .foregroundStyle(message.count > maxLength ? SetDailyTheme.setRed : SetDailyTheme.secondaryText)
                    }
                }

                Section {
                    TextField("Email (optional)", text: $contact)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Reply Contact")
                } footer: {
                    Text("Optional — only used if you’d like a reply.")
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(SetDailyTheme.setRed)
                    }
                }
            }
            .navigationTitle("Send Feedback")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }.padDismissShortcut()
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await send() }
                    } label: {
                        if isSending {
                            ProgressView()
                        } else {
                            Text("Send").fontWeight(.semibold)
                        }
                    }
                    .padShortcut(.return, modifiers: .command, inSheet: true)
                    .disabled(isSending || trimmedMessage.count < minLength || trimmedMessage.count > maxLength)
                }
            }
            .onAppear {
                if contact.isEmpty, let email = appState.signedInEmail {
                    contact = email
                }
            }
        }
        .scalesTextToCanvas()
    }

    private var trimmedMessage: String {
        message.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func send() async {
        isSending = true
        errorMessage = nil
        defer { isSending = false }

        let payload = FeedbackRequest(
            message: trimmedMessage,
            contact: contact.trimmingCharacters(in: .whitespacesAndNewlines),
            path: "/ios/\(appState.selectedTab.rawValue)",
            mode: appState.selectedTab.rawValue
        )
        do {
            _ = try await appState.api.submitFeedback(payload)
            appState.showToast("Thanks for the feedback!", style: .success)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
