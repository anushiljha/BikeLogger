import Foundation
import UserNotifications

/// Tells you when recording stops, even if the app has died. It's a notification set for
/// 30 seconds from now, which iOS keeps and delivers by itself. Every save pushes it back,
/// so it only goes off when the saves stop. It also says when a ride has ended by itself.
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
        notify(
            Self.identifier, title: "Recording stopped", body: "Open BikeLogger to carry on.",
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 30, repeats: false)
        )
    }

    /// Goes off right away, since it has no trigger to wait for.
    func rideEnded() {
        notify(
            "ride-ended", title: "Ride ended",
            body: "You were stopped for 3 minutes. If you ride on, start a new ride.", trigger: nil
        )
    }

    private func notify(_ identifier: String, title: String, body: String, trigger: UNNotificationTrigger?) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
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
