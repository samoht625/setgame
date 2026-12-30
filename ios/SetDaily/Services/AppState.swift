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
    public let cache: LocalCacheStore

    public var selectedTab: AppTab = .puzzle
    public var showingArchiveSheet = false
    public var showingSettingsSheet = false
    public var showingHowToPlay = false
    public var showingFeedbackSheet = false
    public var showingSignInSheet = false
    public var toastMessage: ToastBanner?
    public var accountRevision: Int = 0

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
        didSet {
            UserDefaults.standard.set(hapticsEnabled, forKey: DefaultsKey.hapticsEnabled)
            if hapticsEnabled != oldValue {
                FeedbackEngine.shared.hapticsSettingChanged(enabled: hapticsEnabled)
            }
        }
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

    /// Leaderboard names this device hides, lowercased.
    public private(set) var hiddenNames: Set<String> {
        didSet { UserDefaults.standard.set(Array(hiddenNames), forKey: DefaultsKey.hiddenNames) }
    }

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
        static let hiddenNames = "setdaily_hidden_names"
    }

    private var toastTask: Task<Void, Never>?

    public init(
        api: APIClient = APIClient(),
        pushManager: PushNotificationManager? = nil,
        cache: LocalCacheStore = .shared,
        bootstrapAccount: Bool = true
    ) {
        self.api = api
        let resolvedPushManager = pushManager ?? .shared
        self.pushManager = resolvedPushManager
        self.cache = cache

        let defaults = UserDefaults.standard
        let cachedProfile = cache.load(CachedAccountProfile.self, forKey: CacheKey.accountProfile)
        let storedName = defaults.string(forKey: DefaultsKey.displayName) ?? cachedProfile?.displayName ?? ""
        self.displayName = storedName

        if defaults.object(forKey: DefaultsKey.twoCardMode) != nil {
            self.twoCardMode = defaults.bool(forKey: DefaultsKey.twoCardMode)
        } else if let cachedTwoCard = cachedProfile?.twoCardMode {
            self.twoCardMode = cachedTwoCard
        } else {
            self.twoCardMode = SetRules.defaultTwoCardMode(for: storedName)
        }

        self.soundEnabled = defaults.object(forKey: DefaultsKey.soundEnabled) as? Bool ?? false
        self.hapticsEnabled = defaults.object(forKey: DefaultsKey.hapticsEnabled) as? Bool ?? true
        self.pushEnabled = defaults.bool(forKey: DefaultsKey.pushEnabled)
        let savedPushMin = defaults.object(forKey: DefaultsKey.pushReminderMinutes) as? Int
        self.pushReminderMinutes = savedPushMin ?? 480
        self.hiddenNames = Set(defaults.stringArray(forKey: DefaultsKey.hiddenNames) ?? [])

        // Synchronous frame-0 hydration of player identity & cached account summary
        self.playerId = APIClient.resolvePlayerIdSynchronously()
        if let cachedProfile {
            self.signedInEmail = cachedProfile.signedInEmail
            self.emailReminderEnabled = cachedProfile.emailReminderEnabled
            self.emailReminderMinutes = cachedProfile.emailReminderMinutes
        }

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

        if bootstrapAccount {
            Task {
                await self.refreshAccount()
            }
        }
    }

    private func persistAccountProfile() {
        let profile = CachedAccountProfile(
            playerId: playerId,
            signedInEmail: signedInEmail,
            displayName: displayName,
            twoCardMode: twoCardMode,
            emailReminderEnabled: emailReminderEnabled,
            emailReminderMinutes: emailReminderMinutes
        )
        cache.save(profile, forKey: CacheKey.accountProfile)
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
        let resolvedId = await api.currentPlayerId()
        if self.playerId != resolvedId {
            self.playerId = resolvedId
        }
        let hasAuthToken = await api.currentAuthToken() != nil

        do {
            // Avoid /api/me -> /api/reminder waterfall when already signed in.
            async let meTask = api.fetchMe()
            async let reminderTask: ReminderPreference? = hasAuthToken ? (try? api.fetchEmailReminder()) : nil

            let me = try await meTask
            let fetchedReminder = await reminderTask

            let nextEmail = me.signedIn ? me.email : nil
            if self.signedInEmail != nextEmail {
                self.signedInEmail = nextEmail
            }
            if let name = me.displayName, !name.isEmpty, displayName.isEmpty {
                self.displayName = name
            }
            if let twoCard = me.twoCardMode, self.twoCardMode != twoCard {
                self.twoCardMode = twoCard
            }
            if let rem = fetchedReminder ?? me.reminder {
                if self.emailReminderEnabled != rem.enabled {
                    self.emailReminderEnabled = rem.enabled
                }
                if self.emailReminderMinutes != rem.minutes {
                    self.emailReminderMinutes = rem.minutes
                }
            }
            if let id = me.playerId, !id.isEmpty {
                if self.playerId != id {
                    self.playerId = id
                }
                await api.adoptPlayer(id: id, key: me.playerKey)
            }
            persistAccountProfile()
        } catch {
            // /api/me may return 401 when anonymous or fail when offline; keep cached state smoothly.
            if !hasAuthToken, self.signedInEmail != nil {
                self.signedInEmail = nil
                persistAccountProfile()
            }
        }
    }

    public func setTwoCardMode(_ enabled: Bool) async {
        twoCardMode = enabled
        persistAccountProfile()
        do {
            let res = try await api.saveTwoCardMode(enabled)
            if twoCardMode != res.twoCardMode {
                twoCardMode = res.twoCardMode
                persistAccountProfile()
            }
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
        persistAccountProfile()
        do {
            let updated = try await api.updateEmailReminder(enabled: enabled, minutes: minutes)
            emailReminderEnabled = updated.enabled
            emailReminderMinutes = updated.minutes
            persistAccountProfile()
        } catch {
            emailReminderEnabled = prevEnabled
            emailReminderMinutes = prevMinutes
            persistAccountProfile()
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
        let previousPlayerId = playerId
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
        if playerId != previousPlayerId {
            cache.clearUserScopedCaches()
            accountRevision += 1
        }
        persistAccountProfile()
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
        cache.clearUserScopedCaches()
        persistAccountProfile()
        accountRevision += 1
        showToast("Signed out", style: .info)
    }

    /// Deletes the account on the server, then starts this device over as a new anonymous player.
    public func deleteAccount() async throws {
        try await api.deleteAccount()
        pushManager.forgetDevice()
        pushEnabled = false
        signedInEmail = nil
        emailReminderEnabled = false
        displayName = ""
        playerId = await api.currentPlayerId()
        cache.clearUserScopedCaches()
        persistAccountProfile()
        accountRevision += 1
    }

    // MARK: - Leaderboard names

    public func isNameHidden(_ name: String) -> Bool {
        hiddenNames.contains(name.lowercased())
    }

    public func hideName(_ name: String) {
        hiddenNames.insert(name.lowercased())
    }

    public func showHiddenNames() {
        hiddenNames.removeAll()
    }

    /// Sends a report of a leaderboard name to Set Daily and hides that name on this device.
    public func reportName(_ name: String, playerId reportedId: String) async {
        hideName(name)
        let payload = FeedbackRequest(
            message: "Reported leaderboard name: \(name) (\(reportedId.hasPrefix("archive ") ? reportedId : "player \(reportedId)"))",
            contact: "",
            path: "/ios/report-name",
            mode: selectedTab.rawValue
        )
        do {
            _ = try await api.submitFeedback(payload)
            showToast("Thanks. We’ll review that name.", style: .success)
        } catch {
            showToast("Name hidden. Report it to \(Self.supportEmail).", style: .error)
        }
    }

    public static let supportEmail = "deal@setdaily.app"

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
