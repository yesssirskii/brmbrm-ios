import Foundation
import Observation

/// The unread count on the bell in every home header. Owned by the rider or driver home view and
/// shared through the environment, so every tab shows the same number.
@Observable
final class NotificationBadge {
    private(set) var unreadCount = 0

    private let notifications: NotificationsService

    init(notifications: NotificationsService = NotificationsService()) {
        self.notifications = notifications
    }

    func refresh() async {
        if let count = try? await notifications.unreadCount() {
            unreadCount = count
            await PushService.shared.setBadge(count)
        }
    }

    /// Checks every 2 minutes while the home screen is around, in case pushes are off.
    /// Pushes that arrive while the app is open refresh it straight away (see the home views).
    func keepFresh() async {
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(for: .seconds(120))
        }
    }
}
