import SwiftUI

/// Decides what to show: login, the rider app or the driver app.
struct RootView: View {
    @Environment(SessionStore.self) private var session
    @State private var pushRouter = PushRouter.shared
    /// The tapped push that's open now.
    @State private var openPush: PushRoute?

    var body: some View {
        ZStack {
            switch session.state {
            case .loading:
                SplashView()
            case .signedOut:
                AuthFlowView()
            case let .offline(message):
                OfflineView(message: message) {
                    Task { await session.restore() }
                }
            case let .signedIn(me):
                if me.user.role == .joyDriver {
                    DriverHomeView()
                } else {
                    RiderHomeView()
                }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: session.state)
        // A tapped push opens its ride or chat, once someone is signed in.
        .sheet(item: $openPush) { route in
            PushDestinationView(route: route)
        }
        .task(id: PushKey(tap: pushRouter.tapCount, userID: session.me?.user.id)) { await openTappedPush() }
        .onChange(of: session.me?.user.id) { _, userID in
            if userID != nil { Task { await PushService.shared.start() } }
        }
        // Dates, times and system controls (pickers, relative times) follow the app's language.
        .environment(\.locale, Localizer.shared.locale)
        .task {
            async let warmup: Void = KeyboardWarmup.run()
            await session.restore()
            await warmup
        }
    }

    private struct PushKey: Equatable {
        let tap: Int
        let userID: UUID?
    }

    /// iOS shows one sheet per screen, so whatever is open (the profile, a chat, another push) is closed first;
    /// otherwise the tapped ride would never appear.
    private func openTappedPush() async {
        guard session.me != nil, let route = pushRouter.pending else { return }
        // Except while paying: Stripe's sheet has to finish on its own.
        while RidePaymentFlow.isPresentingSheet {
            try? await Task.sleep(for: .milliseconds(300))
            if Task.isCancelled { return }
        }
        await PresentedScreens.dismissAll()
        openPush = nil
        // A newer tap started its own round.
        guard !Task.isCancelled else { return }
        pushRouter.pending = nil
        // Let SwiftUI notice the closed sheets before asking for a new one.
        try? await Task.sleep(for: .milliseconds(100))
        openPush = route
    }
}

/// Closes everything presented over the root screen: sheets, alerts, menus.
@MainActor
private enum PresentedScreens {
    static func dismissAll() async {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let root = scenes.compactMap({ $0.keyWindow?.rootViewController }).first else { return }
        // Asked again until it's done: a sheet that's still sliding in ignores the first request.
        for _ in 0..<20 where root.presentedViewController != nil {
            if root.presentedViewController?.isBeingDismissed != true { root.dismiss(animated: true) }
            try? await Task.sleep(for: .milliseconds(150))
        }
    }
}

private struct SplashView: View {
    var body: some View {
        ZStack {
            Theme.background
            RacingStripes()
            Text("BRMBRM")
                .font(Theme.display(52))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .padding(.horizontal)
        }
        .ignoresSafeArea()
    }
}

private struct OfflineView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(t("app.offline.title"), systemImage: "wifi.exclamationmark")
        } description: {
            Text(message)
        } actions: {
            Button(t("common.try_again"), action: retry)
                .buttonStyle(.primary)
                .frame(width: 200)
        }
        .background(Theme.background)
    }
}
