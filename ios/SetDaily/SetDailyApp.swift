import SwiftUI
import UIKit

public final class SetDailyAppDelegate: NSObject, UIApplicationDelegate {
    weak var appState: AppState?

    public func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        PushNotificationManager.shared.configure()
        return true
    }

    public func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        guard let state = appState else { return }
        Task { @MainActor in
            await PushNotificationManager.shared.didRegisterForRemoteNotifications(
                deviceToken: deviceToken,
                api: state.api,
                pushEnabled: state.pushEnabled,
                reminderMinutes: state.pushReminderMinutes
            )
        }
    }

    public func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        // Simulator and non-push environments fall back to local reminders when enabled.
    }
}

@main
public struct SetDailyApp: App {
    @UIApplicationDelegateAdaptor(SetDailyAppDelegate.self) private var appDelegate
    @State private var appState = AppState()

    public init() {}

    public var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(appState)
                .onAppear {
                    appDelegate.appState = appState
                }
                .onOpenURL { url in
                    appState.handleIncomingURL(url)
                }
                #if DEBUG
                .modifier(ScreenshotFrame())
                #endif
        }
        .commands {
            if PadDevice.isPad {
                PadCommands(appState: appState)
            }
        }
    }
}
