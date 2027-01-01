import SwiftUI

/// Account sign-in sheet supporting:
/// 1. Requesting an email magic link + 6-digit code (`POST /api/sign_in`)
/// 2. Entering the 6-digit email sign-in code (`POST /api/sign_in/redeem` with `{ email, code }`)
/// 3. Pasting a magic-link token or URL (`POST /api/sign_in/redeem` with `{ token }`)
public struct SignInSheet: View {
    public enum Mode: String, CaseIterable {
        case emailCode = "Email Code"
        case magicLink = "Magic Link"
    }

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var mode: Mode = .emailCode
    @State private var email = ""
    @State private var code = ""
    @State private var pastedToken = ""
    @State private var codeSent = false
    @State private var isBusy = false
    @State private var errorMessage: String?

    public init() {}

    public var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Method", selection: $mode) {
                        ForEach(Mode.allCases, id: \.self) { m in
                            Text(m.rawValue).tag(m)
                        }
                    }
                    .segmentedForCanvas()
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                }

                if mode == .emailCode {
                    Section {
                        TextField("you@example.com", text: $email)
                            .textContentType(.emailAddress)
                            .keyboardType(.emailAddress)
                            .onSubmit {
                                guard PadDevice.isPad, !isBusy, email.contains("@") else { return }
                                Task { await sendEmail() }
                            }
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        Button {
                            Task { await sendEmail() }
                        } label: {
                            HStack {
                                if isBusy && !codeSent {
                                    ProgressView()
                                }
                                Text(codeSent ? "Resend Code & Link" : "Send Sign-In Code")
                                    .fontWeight(.semibold)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .disabled(isBusy || !email.contains("@"))
                    } header: {
                        Text("Step 1 · Email")
                    } footer: {
                        Text("We’ll email a 6-digit sign-in code and a one-tap link. Tapping the link on this \(PadDevice.name) opens Set Daily automatically.")
                    }

                    if codeSent {
                        Section {
                            TextField("6-digit code", text: $code)
                                .keyboardType(.numberPad)
                                .textContentType(.oneTimeCode)
                                .font(.title3.monospacedDigit())
                                .onSubmit {
                                    guard PadDevice.isPad, !isBusy,
                                          code.trimmingCharacters(in: .whitespacesAndNewlines).count >= 6 else { return }
                                    Task { await verifyCode() }
                                }

                            Button {
                                Task { await verifyCode() }
                            } label: {
                                HStack {
                                    if isBusy { ProgressView() }
                                    Text("Verify & Sign In")
                                        .fontWeight(.semibold)
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .disabled(isBusy || code.trimmingCharacters(in: .whitespacesAndNewlines).count < 6)
                        } header: {
                            Text("Step 2 · Enter Code")
                        }
                    }
                } else {
                    Section {
                        TextField("Paste sign-in link or token", text: $pastedToken)
                            .onSubmit {
                                guard PadDevice.isPad, !isBusy,
                                      !pastedToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                                Task { await verifyToken() }
                            }
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        Button {
                            Task { await verifyToken() }
                        } label: {
                            HStack {
                                if isBusy { ProgressView() }
                                Text("Sign In with Token")
                                    .fontWeight(.semibold)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .disabled(isBusy || pastedToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    } header: {
                        Text("Paste Magic Link")
                    } footer: {
                        Text("Paste a full https://setdaily.app/signin/… URL or the raw token from your sign-in email.")
                    }
                }

                Section {
                    Link("Privacy Policy", destination: appState.api.baseURL.appendingPathComponent("privacy"))
                } footer: {
                    Text("New accounts get a daily results email. You can turn it off in Settings.")
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(SetDailyTheme.setRed)
                    }
                }
            }
            .navigationTitle("Sign In")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }.padDismissShortcut()
                }
            }
        }
        .scalesTextToCanvas()
    }

    private func sendEmail() async {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            try await appState.api.requestSignIn(email: email.trimmingCharacters(in: .whitespacesAndNewlines))
            codeSent = true
            appState.showToast("Check your inbox for your code or link", style: .success)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func verifyCode() async {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            try await appState.redeemSignIn(email: email, code: code)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func verifyToken() async {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            try await appState.redeemSignIn(token: pastedToken)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
