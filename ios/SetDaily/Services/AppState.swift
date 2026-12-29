import Foundation
import Observation
import SwiftUI

public enum AppTab: String, CaseIterable, Identifiable, Sendable {
    case puzzle
    case daily
    case practice

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .puzzle: return "Puzzle"
        case .daily: return "Daily Deal"
        case .practice: return "Practice"
        }
    }

    public var systemImage: String {
        systemImage(selected: false)
    }

    public func systemImage(selected: Bool) -> String {
        switch self {
        case .puzzle:
            return selected ? "square.grid.2x2.fill" : "square.grid.2x2"
        case .daily:
            return selected
                ? "rectangle.portrait.on.rectangle.portrait.angled.fill"
                : "rectangle.portrait.on.rectangle.portrait.angled"
        case .practice:
            return selected ? "stopwatch.fill" : "stopwatch"
        }
    }

    public static let archiveSystemImage = "archivebox"
    public static let settingsSystemImage = "gearshape"
}

/// Root shared application state injected into SwiftUI environment.
@Observable
@MainActor
public final class AppState {
    public let api: APIClient
    public let pushManager: PushNotificationManager

    public var selectedTab: AppTab = .puzzle
    public var showingArchiveSheet = false
    public var showingSettingsSheet = false
    public var showingHowToPlay = false
    public var showingFeedbackSheet = false
    public var showingSignInSheet = false
    public var toastMessage: ToastBanner?

    // Player & Account state
    public var playerId: String = ""
    public var signedInEmail: String?
    public var displayName: String {
        didSet {
            let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            UserDefaults.standard.set(trimmed, forKey: DefaultsKey.displayName)
        }
    }

    // Gameplay preferences
    public var twoCardMode: Bool {
        didSet { UserDefaults.standard.set(twoCardMode, forKey: DefaultsKey.twoCardMode) }
    }
    public var soundEnabled: Bool {
        didSet { UserDefaults.standard.set(soundEnabled, forKey: DefaultsKey.soundEnabled) }
    }
    public var hapticsEnabled: Bool {
        didSet { UserDefaults.standard.set(hapticsEnabled, forKey: DefaultsKey.hapticsEnabled) }
    }

    // Push reminder preferences (default 8:00 AM = 480 minutes)
    public var pushEnabled: Bool {
        didSet { UserDefaults.standard.set(pushEnabled, forKey: DefaultsKey.pushEnabled) }
    }
    public var pushReminderMinutes: Int {
        didSet { UserDefaults.standard.set(pushReminderMinutes, forKey: DefaultsKey.pushReminderMinutes) }
    }

    // Email reminder preferences (kept independent of push notifications)
    public var emailReminderEnabled: Bool = false
    public var emailReminderMinutes: Int = 480

    public var isSignedIn: Bool {
        signedInEmail != nil
    }

    public var savedDisplayNameOrNil: String? {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private enum DefaultsKey {
        static let displayName = "setdaily_display_name"
        static let twoCardMode = "setdaily_two_card_mode"
        static let soundEnabled = "setdaily_sound_enabled"
        static let hapticsEnabled = "setdaily_haptics_enabled"
        static let pushEnabled = "setdaily_push_enabled"
        static let pushReminderMinutes = "setdaily_push_reminder_minutes"
    }

    private var toastTask: Task<Void, Never>?

    public init(api: APIClient = APIClient(), pushManager: PushNotificationManager? = nil) {
        self.api = api
        let resolvedPushManager = pushManager ?? .shared
        self.pushManager = resolvedPushManager

        let defaults = UserDefaults.standard
        let storedName = defaults.string(forKey: DefaultsKey.displayName) ?? ""
        self.displayName = storedName

        if defaults.object(forKey: DefaultsKey.twoCardMode) != nil {
            self.twoCardMode = defaults.bool(forKey: DefaultsKey.twoCardMode)
        } else {
            self.twoCardMode = SetRules.defaultTwoCardMode(for: storedName)
        }

        self.soundEnabled = defaults.object(forKey: DefaultsKey.soundEnabled) as? Bool ?? false
        self.hapticsEnabled = defaults.object(forKey: DefaultsKey.hapticsEnabled) as? Bool ?? true
        self.pushEnabled = defaults.bool(forKey: DefaultsKey.pushEnabled)
        let savedPushMin = defaults.object(forKey: DefaultsKey.pushReminderMinutes) as? Int
        self.pushReminderMinutes = savedPushMin ?? 480

        // Support launch arguments for automated screenshot/UI testing navigation
        let args = ProcessInfo.processInfo.arguments
        if let tabFlagIndex = args.firstIndex(of: "-StartTab"),
           tabFlagIndex + 1 < args.count {
            let requested = args[tabFlagIndex + 1].lowercased()
            if let tab = AppTab(rawValue: requested) {
                self.selectedTab = tab
            } else if requested == "archive" {
                self.showingArchiveSheet = true
            } else if requested == "settings" {
                self.showingSettingsSheet = true
            }
        }
        if args.contains("-OpenArchive") {
            self.showingSettingsSheet = false
            self.showingArchiveSheet = true
        } else if args.contains("-OpenSettings") {
            self.showingArchiveSheet = false
            self.showingSettingsSheet = true
        }

        resolvedPushManager.configure()
        resolvedPushManager.onOpenURL = { [weak self] url in
            self?.handleIncomingURL(url)
        }

        Task {
            self.playerId = await api.currentPlayerId()
            await self.refreshAccount()
        }
    }

    public func showToast(_ text: String, style: ToastBanner.Style = .info) {
        toastTask?.cancel()
        withAnimation(.spring(duration: 0.25)) {
            toastMessage = ToastBanner(text: text, style: style)
        }
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                toastMessage = nil
            }
        }
    }

    public func refreshAccount() async {
        self.playerId = await api.currentPlayerId()
        do {
            let me = try await api.fetchMe()
            self.signedInEmail = me.signedIn ? me.email : nil
            if let name = me.displayName, !name.isEmpty, displayName.isEmpty {
                self.displayName = name
            }
            if let twoCard = me.twoCardMode {
                self.twoCardMode = twoCard
            }
            if let reminder = me.reminder {
                self.emailReminderEnabled = reminder.enabled
                self.emailReminderMinutes = reminder.minutes
            }
            if let id = me.playerId, !id.isEmpty {
                self.playerId = id
                await api.adoptPlayer(id: id, key: me.playerKey)
            }
            if me.signedIn && me.reminder == nil {
                if let rem = try? await api.fetchEmailReminder() {
                    self.emailReminderEnabled = rem.enabled
                    self.emailReminderMinutes = rem.minutes
                }
            }
        } catch {
            // /api/me may return 401 when anonymous or 404 before backend ships; keep local state smoothly.
            if await api.currentAuthToken() == nil {
                self.signedInEmail = nil
            }
        }
    }

    public func setTwoCardMode(_ enabled: Bool) async {
        twoCardMode = enabled
        do {
            let res = try await api.saveTwoCardMode(enabled)
            twoCardMode = res.twoCardMode
        } catch {
            showToast("Saved locally; will sync when online.", style: .info)
        }
    }

    public func setPushEnabled(_ enabled: Bool) async {
        if enabled {
            let granted = await pushManager.requestAuthorizationAndRegister()
            if !granted {
                pushEnabled = false
                showToast("Enable notifications in iOS Settings to receive daily reminders.", style: .error)
                return
            }
        }
        pushEnabled = enabled
        await pushManager.syncPushPreference(api: api, pushEnabled: enabled, reminderMinutes: pushReminderMinutes)
    }

    public func updatePushReminderTime(minutes: Int) async {
        pushReminderMinutes = minutes
        if pushEnabled {
            await pushManager.syncPushPreference(api: api, pushEnabled: true, reminderMinutes: minutes)
        }
    }

    public func updateEmailReminder(enabled: Bool, minutes: Int) async {
        let prevEnabled = emailReminderEnabled
        let prevMinutes = emailReminderMinutes
        emailReminderEnabled = enabled
        emailReminderMinutes = minutes
        do {
            let updated = try await api.updateEmailReminder(enabled: enabled, minutes: minutes)
            emailReminderEnabled = updated.enabled
            emailReminderMinutes = updated.minutes
        } catch {
            emailReminderEnabled = prevEnabled
            emailReminderMinutes = prevMinutes
            showToast(error.localizedDescription, style: .error)
        }
    }

    public func redeemSignIn(token: String) async throws {
        let clean = Self.extractToken(from: token)
        let response = try await api.redeemSignInToken(clean)
        applyRedeem(response)
    }

    public func redeemSignIn(email: String, code: String) async throws {
        let response = try await api.redeemSignInCode(
            email: email.trimmingCharacters(in: .whitespacesAndNewlines),
            code: code.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        applyRedeem(response)
    }

    private func applyRedeem(_ response: SignInRedeemResponse) {
        if let email = response.email {
            signedInEmail = email
        }
        if let name = response.displayName, !name.isEmpty {
            displayName = name
        }
        if let twoCard = response.twoCardMode {
            twoCardMode = twoCard
        }
        if let rem = response.reminder {
            emailReminderEnabled = rem.enabled
            emailReminderMinutes = rem.minutes
        }
        if let id = response.playerId, !id.isEmpty {
            playerId = id
        }
        showToast("Signed in and synced!", style: .success)
        Task {
            await refreshAccount()
            if pushEnabled {
                await pushManager.syncPushPreference(api: api, pushEnabled: true, reminderMinutes: pushReminderMinutes)
            }
        }
    }

    public func signOut(everywhere: Bool = false) async {
        await pushManager.unregisterDevice(api: api)
        try? await api.signOut(everywhere: everywhere)
        signedInEmail = nil
        emailReminderEnabled = false
        playerId = await api.currentPlayerId()
        showToast("Signed out", style: .info)
    }

    /// Handles `setdaily://` custom URLs and Universal Links (`https://setdaily.app/...`).
    public func handleIncomingURL(_ url: URL) {
        let scheme = url.scheme?.lowercased()
        if scheme == "setdaily" {
            let host = (url.host ?? url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))).lowercased()
            switch host {
            case "puzzle", "":
                showingArchiveSheet = false
                showingSettingsSheet = false
                selectedTab = .puzzle
            case "daily":
                showingArchiveSheet = false
                showingSettingsSheet = false
                selectedTab = .daily
            case "practice", "solo":
                showingArchiveSheet = false
                showingSettingsSheet = false
                selectedTab = .practice
            case "archive":
                showingSettingsSheet = false
                showingArchiveSheet = true
            case "settings":
                showingArchiveSheet = false
                showingSettingsSheet = true
            case "signin":
                if let token = Self.tokenFromURL(url) {
                    Task {
                        try? await redeemSignIn(token: token)
                    }
                } else {
                    showingArchiveSheet = false
                    showingSettingsSheet = false
                    showingSignInSheet = true
                }
            default:
                showingArchiveSheet = false
                showingSettingsSheet = false
                selectedTab = .puzzle
            }
            return
        }

        // Universal Links: https://setdaily.app/signin/<token> or ?token=...
        let pathComponents = url.pathComponents.filter { $0 != "/" }
        if pathComponents.first?.lowercased() == "signin" {
            if let token = Self.tokenFromURL(url) {
                Task {
                    do {
                        try await redeemSignIn(token: token)
                    } catch {
                        showToast(error.localizedDescription, style: .error)
                    }
                }
            } else {
                showingArchiveSheet = false
                showingSettingsSheet = false
                showingSignInSheet = true
            }
            return
        }

        switch pathComponents.first?.lowercased() {
        case "daily":
            showingArchiveSheet = false
            showingSettingsSheet = false
            selectedTab = .daily
        case "practice", "solo":
            showingArchiveSheet = false
            showingSettingsSheet = false
            selectedTab = .practice
        case "archive":
            showingSettingsSheet = false
            showingArchiveSheet = true
        case "settings":
            showingArchiveSheet = false
            showingSettingsSheet = true
        default:
            showingArchiveSheet = false
            showingSettingsSheet = false
            selectedTab = .puzzle
        }
    }

    public nonisolated static func tokenFromURL(_ url: URL) -> String? {
        if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let queryToken = components.queryItems?.first(where: { $0.name == "token" })?.value,
           !queryToken.isEmpty {
            return queryToken
        }
        let pathParts = url.pathComponents.filter { $0 != "/" }
        if pathParts.count >= 2, pathParts[0].lowercased() == "signin" {
            return pathParts[1]
        }
        if url.scheme?.lowercased() == "setdaily", url.host?.lowercased() == "signin",
           let first = pathParts.first, !first.isEmpty {
            return first
        }
        return nil
    }

    public nonisolated static func extractToken(from input: String) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: trimmed), let extracted = tokenFromURL(url) {
            return extracted
        }
        return trimmed
    }
}

public struct ToastBanner: Equatable, Identifiable, Sendable {
    public enum Style: Equatable, Sendable {
        case info
        case success
        case error
    }

    public let id = UUID()
    public let text: String
    public let style: Style
}
