import Foundation
import UserNotifications

/// Tells you when recording stops, even if the app has died. It's a notification set for
/// 30 seconds from now, which iOS keeps and delivers by itself. Every save pushes it back,
/// so it only goes off when the saves stop.
final class RecordingAlert: NSObject, UNUserNotificationCenterDelegate {
    private static let identifier = "recording-stopped"

    override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    /// iOS shows the question only the first time.
    func askPermission() {
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        }
    }

    /// Whether it can make a sound. Nil until iOS has asked you, at the first ride.
    nonisolated static func canSound() async -> Bool? {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return settings.authorizationStatus == .notDetermined ? nil : settings.soundSetting == .enabled
    }

    /// Replaces the one already set, since it has the same identifier.
    func pushBack() {
        let content = UNMutableNotificationContent()
        content.title = "Recording stopped"
        content.body = "Open BikeLogger to carry on."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 30, repeats: false)
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: Self.identifier, content: content, trigger: trigger)
        )
    }

    /// Also clears one that already went off.
    func cancel() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.identifier])
        center.removeDeliveredNotifications(withIdentifiers: [Self.identifier])
    }

    /// Without this, iOS shows nothing while the app is on screen.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}
