import SwiftUI

@main
struct BrmBrmApp: App {
    /// Created once and shared with every screen through the environment.
    @State private var session = SessionStore()
    /// Receives the push device token and push taps.
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .preferredColorScheme(.dark)   // the app is designed dark-only for now
                .tint(Theme.accentRed)
        }
    }
}
