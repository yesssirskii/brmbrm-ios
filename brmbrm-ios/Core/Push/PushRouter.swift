import Foundation
import Observation

/// Where a tapped push should take the user.
enum PushRoute: Identifiable, Hashable {
    case ride(UUID)
    case conversation(UUID)

    var id: String {
        switch self {
        case let .ride(id): "ride-\(id)"
        case let .conversation(id): "conversation-\(id)"
        }
    }

    /// Reads the data the backend puts next to `aps`: `rideId` for ride updates, `conversationId` for chat.
    init?(userInfo: [AnyHashable: Any]) {
        if let value = userInfo["conversationId"] as? String, let id = UUID(uuidString: value) {
            self = .conversation(id)
        } else if let value = userInfo["rideId"] as? String, let id = UUID(uuidString: value) {
            self = .ride(id)
        } else {
            return nil
        }
    }
}

/// Hands taps on push notifications to the root view, and tells the home screens a push arrived
/// so the bell's count updates straight away.
@MainActor
@Observable
final class PushRouter {
    static let shared = PushRouter()

    /// Set when a push is tapped; the root view opens it once someone is signed in.
    var pending: PushRoute?
    /// Goes up with every tapped push, so a second push about the same ride counts as a new tap.
    private(set) var tapCount = 0
    /// Goes up every time a push arrives while the app is open.
    private(set) var receivedCount = 0

    private let notifications = NotificationsService()

    func received() {
        receivedCount += 1
    }

    func opened(_ userInfo: [AnyHashable: Any]) {
        if let value = userInfo["notificationId"] as? String, let id = UUID(uuidString: value) {
            Task { try? await notifications.markRead(id) }
        }
        if let route = PushRoute(userInfo: userInfo) {
            pending = route
            tapCount += 1
        }
        received()
    }
}
