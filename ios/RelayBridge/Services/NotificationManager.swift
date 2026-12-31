import Foundation
import UserNotifications

/// Central manager for Relay Bridge user notifications.
///
/// Presents an immediate system banner for every SMS relayed from the
/// Android host — including while the app is actively in the foreground
/// (via the retained UNUserNotificationCenterDelegate).
final class NotificationManager {

    /// Shared singleton.
    static let shared = NotificationManager()

    /// Retained delegate: the notification center holds only a weak
    /// reference, so it must be kept alive here for foreground banners.
    private let centerDelegate = ForegroundPresentationDelegate()

    private init() {
        UNUserNotificationCenter.current().delegate = centerDelegate
    }

    /// Requests authorization for alerts, badges and sounds.
    /// Safe to call repeatedly — the system only prompts the user once.
    func requestAuthorization() {
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .badge, .sound]) { granted, error in
                if let error = error {
                    print("[RelayNotification] Authorization error: \(error.localizedDescription)")
                } else {
                    print("[RelayNotification] Authorization granted: \(granted)")
                }
            }
    }

    /// Shows an immediate banner for [sms]:
    /// title = sender, body = message text, standard system sound.
    ///
    /// Delivery is best-effort: when notifications are denied or the
    /// device is in a restricted mode, the call completes silently and
    /// the message remains visible in the in-app Messages tab.
    func showSmsNotification(for sms: SMSMessage) {
        let content = UNMutableNotificationContent()
        content.title = sms.sender
        content.body = sms.body
        content.sound = .default
        content.categoryIdentifier = Self.smsCategoryIdentifier
        content.userInfo = [
            "smsId": sms.id,
            "sender": sms.sender,
            "timestamp": sms.timestamp
        ]

        // A nil trigger delivers the notification immediately.
        let request = UNNotificationRequest(
            identifier: "sms-\(sms.id)-\(sms.timestamp)",
            content: content,
            trigger: nil
        )

        UNUserNotificationCenter.current().add(request) { error in
            if let error = error {
                print("[RelayNotification] Failed to present SMS notification: \(error.localizedDescription)")
            }
        }
    }

    private static let smsCategoryIdentifier = "com.relay.bridge.sms"
}

/// Presents incoming notifications as banners even while the app is in
/// the foreground, so relayed OTP messages are always visible.
private final class ForegroundPresentationDelegate: NSObject, UNUserNotificationCenterDelegate {

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }
}