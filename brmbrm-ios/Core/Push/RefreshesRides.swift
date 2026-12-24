import SwiftUI

/// Reloads a list of rides when something may have changed without the user touching it: the app comes back
/// to the front, or a push arrives while it's open.
private struct RefreshesRides: ViewModifier {
    let action: () async -> Void
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await action() } }
            }
            .onChange(of: PushRouter.shared.receivedCount) {
                Task { await action() }
            }
    }
}

extension View {
    func refreshesRides(_ action: @escaping () async -> Void) -> some View {
        modifier(RefreshesRides(action: action))
    }
}
