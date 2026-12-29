import SwiftUI

/// Settings, Notifications, Email Reminders, Account Sign-In, and Feedback screen.
public struct SettingsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var showingSignOutConfirm = false
    @State private var showingSignIn = false
    @State private var showingHowToPlay = false
    @State private var showingFeedback = false

    private static let halfHourOptions: [Int] = Array(stride(from: 0, to: 1440, by: 30))

    public init() {}

    public var body: some View {
        @Bindable var state = appState

        NavigationStack {
            Form {
                // Gameplay section
                Section {
                    HStack {
                        Label("Display Name", systemImage: "person.text.rectangle")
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
                                .font(.caption)
                                .foregroundStyle(SetDailyTheme.secondaryText)
                        }
                    }
                    .tint(SetDailyTheme.setPurple)

                    Toggle(isOn: $state.soundEnabled) {
                        Label("Sound Effects", systemImage: "speaker.wave.2")
                    }
                    .tint(SetDailyTheme.setPurple)

                    Toggle(isOn: $state.hapticsEnabled) {
                        Label("Haptics", systemImage: "iphone.radiowaves.left.and.right")
                    }
                    .tint(SetDailyTheme.setPurple)
                } header: {
                    Text("Gameplay")
                }

                // Daily Push Reminders section
                Section {
                    Toggle(isOn: Binding(
                        get: { appState.pushEnabled },
                        set: { enabled in Task { await appState.setPushEnabled(enabled) } }
                    )) {
                        Label("Daily Push Reminder", systemImage: "bell.badge")
                    }
                    .tint(SetDailyTheme.setPurple)

                    if appState.pushEnabled {
                        DatePicker(
                            "Reminder Time",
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
                } header: {
                    Text("Push Notifications")
                } footer: {
                    Text("Sends a local-time daily nudge to play Classic Puzzle (default 8:00 AM). Tapping opens Puzzle directly.")
                }

                // Independent Email Reminders section
                Section {
                    if appState.isSignedIn {
                        Toggle(isOn: Binding(
                            get: { appState.emailReminderEnabled },
                            set: { enabled in
                                Task { await appState.updateEmailReminder(enabled: enabled, minutes: appState.emailReminderMinutes) }
                            }
                        )) {
                            Label("Daily Results & Reminder Email", systemImage: "envelope.badge")
                        }
                        .tint(SetDailyTheme.setPurple)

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
                    } else {
                        HStack {
                            Label("Daily Results & Reminder Email", systemImage: "envelope")
                                .foregroundStyle(SetDailyTheme.secondaryText)
                            Spacer()
                            Button("Sign In") {
                                showingSignIn = true
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(SetDailyTheme.setPurple)
                        }
                    }
                } header: {
                    Text("Email Reminders")
                } footer: {
                    Text("Email reminders are managed separately from push notifications — turning push on or off never changes your email preference.")
                }

                // Account & Sync section
                Section {
                    if let email = appState.signedInEmail {
                        HStack {
                            Label("Signed In", systemImage: "checkmark.seal.fill")
                                .foregroundStyle(SetDailyTheme.setGreen)
                            Spacer()
                            Text(email)
                                .font(.subheadline)
                                .foregroundStyle(SetDailyTheme.secondaryText)
                                .lineLimit(1)
                        }

                        Button(role: .destructive) {
                            showingSignOutConfirm = true
                        } label: {
                            Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                    } else {
                        Button {
                            showingSignIn = true
                        } label: {
                            HStack {
                                Label("Sign In & Sync Account", systemImage: "person.crop.circle.badge.checkmark")
                                    .foregroundStyle(SetDailyTheme.setPurple)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(SetDailyTheme.secondaryText)
                            }
                        }
                    }
                } header: {
                    Text("Account")
                } footer: {
                    Text("Sync streaks, daily results, and settings between iOS and setdaily.app using a 6-digit email code or magic link.")
                }

                // Help, Share & Feedback
                Section {
                    Button {
                        showingHowToPlay = true
                    } label: {
                        Label("How to Play", systemImage: "questionmark.circle")
                            .foregroundStyle(SetDailyTheme.primaryText)
                    }

                    Button {
                        showingFeedback = true
                    } label: {
                        Label("Send Feedback", systemImage: "bubble.left.and.text.bubble.right")
                            .foregroundStyle(SetDailyTheme.primaryText)
                    }

                    ShareLink(item: URL(string: "https://setdaily.app")!) {
                        Label("Share Set Daily", systemImage: "square.and.arrow.up")
                            .foregroundStyle(SetDailyTheme.primaryText)
                    }
                } header: {
                    Text("Support")
                }

                Section {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                            .foregroundStyle(SetDailyTheme.secondaryText)
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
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
            .confirmationDialog("Sign Out", isPresented: $showingSignOutConfirm, titleVisibility: .visible) {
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
