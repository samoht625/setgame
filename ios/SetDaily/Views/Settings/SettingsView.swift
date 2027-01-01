import SafariServices
import SwiftUI

/// Settings, Notifications, Email Reminders, Account Sign-In, and Feedback screen.
public struct SettingsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var showingSignOutConfirm = false
    @State private var showingSignIn = false
    @State private var showingHowToPlay = false
    @State private var showingFeedback = false
    @State private var showingDeleteConfirm = false
    @State private var isDeletingAccount = false
    @State private var deleteResult: DeleteResult?
    @State private var showingStats = false

    private enum DeleteResult {
        case deleted
        case failed(String)

        var title: String {
            switch self {
            case .deleted: return "Account Deleted"
            case .failed: return "Couldn’t Delete Account"
            }
        }

        var message: String {
            switch self {
            case .deleted: return "Your account and play history have been removed."
            case .failed(let message): return message
            }
        }
    }

    private static let halfHourOptions: [Int] = Array(stride(from: 0, to: 1440, by: 30))
    private static let shareURL = URL(string: "https://setdaily.app")!

    public init() {}

    public var body: some View {
        @Bindable var state = appState

        NavigationStack {
            Form {
                Section("Game") {
                    HStack {
                        Text("Name")
                        Spacer()
                        TextField("Anonymous", text: $state.displayName)
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.words)
                            .autocorrectionDisabled()
                            .frame(maxWidth: 220)
                    }

                    Toggle(isOn: Binding(
                        get: { appState.twoCardMode },
                        set: { enabled in Task { await appState.setTwoCardMode(enabled) } }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Two-Card Mode")
                            Text("Pick two cards and the game fills in the third")
                                .font(.footnote)
                                .foregroundStyle(SetDailyTheme.secondaryText)
                        }
                    }

                    Toggle("Sound", isOn: $state.soundEnabled)
                    if PadDevice.offersHaptics(isPad: PadDevice.isPad, supportsHaptics: HapticPlayer.hardwareSupportsHaptics) {
                        Toggle("Haptics", isOn: $state.hapticsEnabled)
                    }

                    if !appState.hiddenNames.isEmpty {
                        Button("Show Hidden Player Names") {
                            appState.showHiddenNames()
                        }
                    }
                }

                Section {
                    Toggle("Daily Push Reminder", isOn: Binding(
                        get: { appState.pushEnabled },
                        set: { enabled in Task { await appState.setPushEnabled(enabled) } }
                    ))

                    if appState.pushEnabled {
                        DatePicker(
                            "Push Time",
                            selection: Binding(
                                get: { Self.date(fromMinutes: appState.pushReminderMinutes) },
                                set: { date in
                                    let mins = Self.minutes(from: date)
                                    Task { await appState.updatePushReminderTime(minutes: mins) }
                                }
                            ),
                            displayedComponents: .hourAndMinute
                        )
                    }

                    if appState.isSignedIn {
                        Toggle("Daily Results Email", isOn: Binding(
                            get: { appState.emailReminderEnabled },
                            set: { enabled in
                                Task { await appState.updateEmailReminder(enabled: enabled, minutes: appState.emailReminderMinutes) }
                            }
                        ))

                        if appState.emailReminderEnabled {
                            Picker("Email Time", selection: Binding(
                                get: { appState.emailReminderMinutes },
                                set: { mins in
                                    Task { await appState.updateEmailReminder(enabled: true, minutes: mins) }
                                }
                            )) {
                                ForEach(Self.halfHourOptions, id: \.self) { mins in
                                    Text(TimeFormatting.formatMinutesOfDay(mins)).tag(mins)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Reminders")
                } footer: {
                    Text(
                        appState.isSignedIn
                            ? "Push and email reminders are set separately."
                            : "Sign in to also get a daily results email."
                    )
                }

                Section {
                    if let email = appState.signedInEmail {
                        HStack {
                            Text("Signed In")
                            Spacer()
                            Text(email)
                                .foregroundStyle(SetDailyTheme.secondaryText)
                                .lineLimit(1)
                        }

                        Button("Sign Out", role: .destructive) {
                            showingSignOutConfirm = true
                        }
                        .disabled(isDeletingAccount)
                        // iPad draws the confirmation as a popover pointing at this row.
                        .modifier(SignOutConfirmation(isPresented: $showingSignOutConfirm, isAttached: PadDevice.isPad, appState: appState))

                        Button(role: .destructive) {
                            showingDeleteConfirm = true
                        } label: {
                            HStack {
                                Text("Delete Account")
                                if isDeletingAccount {
                                    Spacer()
                                    ProgressView()
                                }
                            }
                        }
                        .disabled(isDeletingAccount)
                    } else {
                        Button("Sign In") {
                            showingSignIn = true
                        }
                    }
                } header: {
                    Text("Account")
                } footer: {
                    Text("Keeps your streaks, results, and settings in sync with setdaily.app.")
                }

                Section {
                    Button("How to Play") {
                        showingHowToPlay = true
                    }
                    Button("Send Feedback") {
                        showingFeedback = true
                    }
                    ShareLink("Share Set Daily", item: Self.shareURL)
                    Link("Privacy Policy", destination: appState.api.baseURL.appendingPathComponent("privacy"))
                    Link("Support", destination: appState.api.baseURL.appendingPathComponent("support"))
                } footer: {
                    // Hidden door to the setdaily.app/stats leaderboard: press and hold the version.
                    Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")")
                        .contentShape(Rectangle())
                        .onLongPressGesture(minimumDuration: 0.6) {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            showingStats = true
                        }
                        .accessibilityAction(named: "Open Stats") { showingStats = true }
                }
            }
            .tint(SetDailyTheme.setPurple)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.padDismissShortcut()
                }
            }
            .sheet(isPresented: $showingSignIn) {
                SignInSheet()
            }
            .sheet(isPresented: $showingHowToPlay) {
                HowToPlaySheet()
            }
            .sheet(isPresented: $showingFeedback) {
                FeedbackSheet()
            }
            .fullScreenCover(isPresented: $showingStats) {
                StatsSafariView(url: appState.api.baseURL.appendingPathComponent("stats"))
                    .ignoresSafeArea()
            }
            .modifier(SignOutConfirmation(isPresented: $showingSignOutConfirm, isAttached: !PadDevice.isPad, appState: appState))
            .alert("Delete Account?", isPresented: $showingDeleteConfirm) {
                Button("Delete Account", role: .destructive) {
                    Task { await deleteAccount() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This permanently deletes your account, email address, streaks, and all of your results on every device. It can’t be undone.")
            }
            .alert(
                deleteResult?.title ?? "",
                isPresented: Binding(get: { deleteResult != nil }, set: { if !$0 { deleteResult = nil } }),
                presenting: deleteResult
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { result in
                Text(result.message)
            }
        }
        .scalesTextToCanvas()
    }

    private func deleteAccount() async {
        isDeletingAccount = true
        defer { isDeletingAccount = false }
        do {
            try await appState.deleteAccount()
            deleteResult = .deleted
        } catch {
            deleteResult = .failed(error.localizedDescription)
        }
    }

    private static func date(fromMinutes minutes: Int) -> Date {
        let clamped = ((minutes % 1440) + 1440) % 1440
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        comps.hour = clamped / 60
        comps.minute = clamped % 60
        return Calendar.current.date(from: comps) ?? Date()
    }

    private static func minutes(from date: Date) -> Int {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (comps.hour ?? 8) * 60 + (comps.minute ?? 0)
    }
}

private struct SignOutConfirmation: ViewModifier {
    @Binding var isPresented: Bool
    let isAttached: Bool
    let appState: AppState

    func body(content: Content) -> some View {
        if isAttached {
            content
                .confirmationDialog("Sign Out", isPresented: $isPresented, titleVisibility: .visible) {
                    Button("Sign Out This Device", role: .destructive) {
                        Task { await appState.signOut(everywhere: false) }
                    }
                    Button("Sign Out Everywhere", role: .destructive) {
                        Task { await appState.signOut(everywhere: true) }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Your scores remain saved to your account. This device will start fresh as an anonymous player.")
                }
        } else {
            content
        }
    }
}

/// The web /stats leaderboard in an in-app Safari view, with Safari's own Done button to come back.
private struct StatsSafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let config = SFSafariViewController.Configuration()
        config.barCollapsingEnabled = true
        let controller = SFSafariViewController(url: url, configuration: config)
        controller.dismissButtonStyle = .done
        controller.preferredControlTintColor = UIColor(SetDailyTheme.setPurple)
        return controller
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
