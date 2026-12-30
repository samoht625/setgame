import Foundation
import UIKit
import UserNotifications

/// Manages APNs registration, push preference sync with `/api/devices`, and notification tap routing.
@MainActor
public final class PushNotificationManager: NSObject, UNUserNotificationCenterDelegate {
    public static let shared = PushNotificationManager()

    public var onOpenURL: ((URL) -> Void)?

    private let keychain = KeychainStore.shared
    private let localReminderIdentifier = "app.setdaily.ios.daily-reminder"

    public var apnsEnvironment: String {
        #if DEBUG
        return "sandbox"
        #else
        return "production"
        #endif
    }

    public func configure() {
        UNUserNotificationCenter.current().delegate = self
    }

    public func requestAuthorizationAndRegister() async -> Bool {
        let center = UNUserNotificationCenter.current()
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            if granted {
                UIApplication.shared.registerForRemoteNotifications()
            }
            return granted
        } catch {
            return false
        }
    }

    public func didRegisterForRemoteNotifications(deviceToken: Data, api: APIClient, pushEnabled: Bool, reminderMinutes: Int) async {
        let hexToken = deviceToken.map { String(format: "%02x", $0) }.joined()
        keychain.set(hexToken, for: .apnsToken)
        await syncPushPreference(api: api, pushEnabled: pushEnabled, reminderMinutes: reminderMinutes)
    }

    public func syncPushPreference(api: APIClient, pushEnabled: Bool, reminderMinutes: Int) async {
        let timeZone = TimeZone.current.identifier

        if pushEnabled {
            await scheduleLocalFallbackIfNeeded(minutes: reminderMinutes)
        } else {
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [localReminderIdentifier])
        }

        let storedToken = keychain.string(for: .apnsToken)
        let storedDeviceId = keychain.string(for: .deviceId)

        if let deviceId = storedDeviceId, !deviceId.isEmpty {
            let payload = DeviceUpdateRequest(
                token: storedToken,
                platform: "ios",
                environment: apnsEnvironment,
                pushEnabled: pushEnabled,
                reminderMinutes: reminderMinutes,
                timeZone: timeZone
            )
            if let updated = try? await api.updateDevice(id: deviceId, payload: payload), !updated.id.isEmpty {
                keychain.set(updated.id, for: .deviceId)
                return
            }
        }

        guard let token = storedToken, !token.isEmpty else { return }
        let registration = DeviceRegistrationRequest(
            token: token,
            platform: "ios",
            environment: apnsEnvironment,
            pushEnabled: pushEnabled,
            reminderMinutes: reminderMinutes,
            timeZone: timeZone
        )
        if let created = try? await api.registerDevice(registration), !created.id.isEmpty {
            keychain.set(created.id, for: .deviceId)
        }
    }

    public func unregisterDevice(api: APIClient) async {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [localReminderIdentifier])
        guard let deviceId = keychain.string(for: .deviceId), !deviceId.isEmpty else { return }
        try? await api.deleteDevice(id: deviceId)
        keychain.delete(.deviceId)
    }

    /// Drops this device's registration locally once the server has already deleted it.
    public func forgetDevice() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [localReminderIdentifier])
        keychain.delete(.deviceId)
    }

    private func scheduleLocalFallbackIfNeeded(minutes: Int) async {
        // Only schedule a local notification fallback when APNs has not yet issued a remote token
        // (for example on iOS Simulator or before push registration completes).
        guard keychain.string(for: .apnsToken) == nil else {
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [localReminderIdentifier])
            return
        }

        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
            return
        }

        let content = UNMutableNotificationContent()
        content.title = "Today’s Set Daily is ready"
        content.body = "12 cards, 6 sets. See where you land on today’s leaderboard."
        content.sound = .default
        content.userInfo = ["url": "setdaily://puzzle"]

        var dateComponents = DateComponents()
        dateComponents.hour = (minutes / 60) % 24
        dateComponents.minute = minutes % 60

        let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)
        let request = UNNotificationRequest(identifier: localReminderIdentifier, content: content, trigger: trigger)
        center.removePendingNotificationRequests(withIdentifiers: [localReminderIdentifier])
        try? await center.add(request)
    }

    // MARK: - UNUserNotificationCenterDelegate

    public nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    public nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let userInfo = response.notification.request.content.userInfo
        let urlString = (userInfo["url"] as? String)
            ?? (userInfo["deep_link"] as? String)
            ?? "setdaily://puzzle"
        let targetURL = URL(string: urlString) ?? URL(string: "setdaily://puzzle")!
        await MainActor.run {
            self.onOpenURL?(targetURL)
        }
    }
}
