import UIKit
import UserNotifications

/// The UIKit hooks SwiftUI doesn't offer: the APNs device token, and showing / tapping pushes.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        PushService.shared.didRegister(deviceToken: deviceToken)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: any Error) {
        // Happens on simulators without push support or without network; nothing for the user to do.
    }

    /// A push while the app is open: still show the banner, and update the bell.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions {
        await PushRouter.shared.received()
        return [.banner, .list, .sound, .badge]
    }

    /// The user tapped a push: open the ride or chat it's about.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let userInfo = response.notification.request.content.userInfo
        await PushRouter.shared.opened(userInfo)
    }
}
