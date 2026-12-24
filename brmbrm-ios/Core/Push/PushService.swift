import Foundation
import UIKit
import UserNotifications

/// Push notifications: asks for permission after sign-in, hands the APNs device token to the backend,
/// and takes it back on logout so the phone stops getting the old account's pushes.
@MainActor
final class PushService {
    static let shared = PushService(api: .shared)

    private let api: APIClient
    private let center = UNUserNotificationCenter.current()
    /// The token we last registered with the backend, so logout knows what to remove.
    private(set) var deviceToken: String?

    init(api: APIClient) {
        self.api = api
    }

    /// After sign-in (and on every launch while signed in): asks once, then registers with Apple.
    /// Apple answers in `AppDelegate`, which calls `didRegister(deviceToken:)`.
    func start() async {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined:
            let granted = (try? await center.requestAuthorization(options: [.alert, .badge, .sound])) ?? false
            guard granted else { return }
        case .denied:
            return
        default:
            break
        }
        UIApplication.shared.registerForRemoteNotifications()
    }

    func didRegister(deviceToken data: Data) {
        let token = data.map { String(format: "%02x", $0) }.joined()
        deviceToken = token
        Task {
            // Not worth bothering the user if this fails; it's retried on the next launch.
            try? await api.post("/api/devices", body: RegisterDeviceRequest(token: token, environment: Self.environment))
        }
    }

    /// On logout, while the old session's tokens still work.
    func unregister() async {
        guard let token = deviceToken else { return }
        deviceToken = nil
        try? await api.delete("/api/devices/\(token)")
        try? await center.setBadgeCount(0)
    }

    func setBadge(_ count: Int) {
        Task { try? await center.setBadgeCount(count) }
    }

    /// Builds run from Xcode get sandbox tokens; TestFlight and App Store builds get production ones.
    /// Xcode-signed builds carry a provisioning profile that says "development"; store builds have none.
    nonisolated static var environment: String {
        #if targetEnvironment(simulator)
        return "sandbox"
        #else
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let profile = String(data: data, encoding: .isoLatin1) else { return "production" }
        let compact = profile.replacingOccurrences(of: "\\s", with: "", options: .regularExpression)
        return compact.contains("<key>aps-environment</key><string>development</string>") ? "sandbox" : "production"
        #endif
    }
}

private struct RegisterDeviceRequest: Encodable {
    let token: String
    let environment: String
}
