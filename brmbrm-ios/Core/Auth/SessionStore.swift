import Foundation
import Observation

/// Who's logged in. The root view switches between the login flow and the rider/driver app based on `state`.
@Observable
final class SessionStore {
    enum State: Equatable {
        case loading
        case signedOut
        case signedIn(Me)
        /// We have tokens but couldn't reach the server at launch.
        case offline(String)
    }

    private(set) var state: State = .loading {
        didSet {
            // The next person to log in on this phone starts around their own location.
            if state == .signedOut { SearchPlace.saved = nil }
        }
    }
    /// A message for the login screen to show once, e.g. after the account was deleted.
    var signedOutNotice: String?

    private let api: APIClient
    private let auth: AuthService
    private let tokens: TokenStore

    init(api: APIClient = .shared, tokens: TokenStore = .shared) {
        self.api = api
        self.auth = AuthService(api: api)
        self.tokens = tokens
        api.onSessionExpired = { [weak self] in
            self?.state = .signedOut
        }
    }

    var me: Me? {
        if case let .signedIn(me) = state { return me }
        return nil
    }

    /// On launch: if we have saved tokens, load the user; otherwise show login.
    func restore() async {
        guard tokens.current != nil else {
            state = .signedOut
            await api.ping()
            return
        }
        state = .loading
        do {
            state = .signedIn(try await auth.me())
        } catch APIError.cannotConnect {
            state = .offline(APIError.cannotConnect.localizedDescription)
        } catch {
            tokens.clear()
            state = .signedOut
        }
    }

    func login(email: String, password: String) async throws {
        try await finishSignIn(auth.login(email: email, password: password))
    }

    func register(_ request: RegisterRequest) async throws {
        try await finishSignIn(auth.register(request))
    }

    /// Sets the new password and logs in with it (every other device is logged out).
    func resetPassword(_ request: ResetPasswordRequest) async throws {
        try await finishSignIn(auth.resetPassword(request))
    }

    /// Reloads the user and profile, e.g. after editing them.
    func reloadMe() async {
        if let me = try? await auth.me() {
            state = .signedIn(me)
        }
    }

    /// Shows the login screen straight away, then tells the server to revoke the refresh token.
    /// Waiting for the server first left the app frozen on the old screen for a moment.
    /// After the account was deleted on the server: back to login, with a confirmation there.
    /// The tokens are already revoked, so there's nothing to tell the server.
    func accountDeleted() {
        // The server already removed the account's push tokens.
        PushService.shared.setBadge(0)
        tokens.clear()
        signedOutNotice = t("auth.account_deleted_notice")
        state = .signedOut
    }

    func logout() async {
        let refreshToken = tokens.current?.refreshToken
        state = .signedOut
        // Needs the old session to remove this phone's push token, so it goes before the tokens are cleared.
        await PushService.shared.unregister()
        tokens.clear()
        if let refreshToken {
            await auth.logout(refreshToken: refreshToken)
        }
    }

    private func finishSignIn(_ response: AuthResponse) async throws {
        tokens.save(response)
        state = .signedIn(try await auth.me())
    }
}
