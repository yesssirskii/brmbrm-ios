import SwiftUI

/// What a tapped push opens: the ride's details or the chat. Loads it first, since the push only
/// carries the id.
struct PushDestinationView: View {
    let route: PushRoute
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var loaded: Loaded?

    private enum Loaded {
        case ride(Ride)
        case conversation(Conversation)
        case failed(String)
    }

    var body: some View {
        Group {
            switch loaded {
            case nil:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background { RedGlow().ignoresSafeArea() }
            case let .ride(ride):
                if session.me?.user.role == .joyDriver {
                    DriverRideDetailView(ride: ride)
                } else {
                    RideDetailView(ride: ride)
                }
            case let .conversation(conversation):
                NavigationStack {
                    ConversationView(conversation: conversation)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                CloseButton { dismiss() }
                            }
                        }
                }
            case let .failed(message):
                NavigationStack {
                    ContentUnavailableView(t("push.open_failed"), systemImage: "bell.slash", description: Text(message))
                        .background { RedGlow().ignoresSafeArea() }
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                CloseButton { dismiss() }
                            }
                        }
                }
            }
        }
        .task(id: route) { await load() }
    }

    private func load() async {
        do {
            switch route {
            case let .ride(id):
                loaded = .ride(try await RidesService().ride(id))
            case let .conversation(id):
                loaded = .conversation(try await ChatService().conversation(id))
            }
        } catch {
            if Task.isCancelled { return }
            loaded = .failed(error.localizedDescription)
        }
    }
}
