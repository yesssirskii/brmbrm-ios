import Foundation

/// Everything that can go wrong when talking to the backend, with messages you can show to the user.
enum APIError: LocalizedError {
    /// The server answered with an error (4xx/5xx). `code` is the backend's machine-readable code,
    /// e.g. "invalid_credentials" or "slot_unavailable".
    case server(status: Int, message: String, code: String?, fieldErrors: [String: [String]])
    case cannotConnect
    case sessionExpired
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case let .server(status, message, code, fieldErrors):
            Self.serverMessage(message, status: status, code: code, fieldErrors: fieldErrors)
        case .cannotConnect:
            #if DEBUG
            t("errors.cannot_connect_debug", ["url": AppConfig.apiBaseURL.absoluteString])
            #else
            t("errors.cannot_connect")
            #endif
        case .sessionExpired:
            t("errors.session_expired")
        case .invalidResponse:
            t("errors.generic")
        }
    }

    /// The backend writes its messages in English. In English they're shown as they are (they're the most
    /// specific, e.g. with distances or limits); in another language the error code is looked up in
    /// `errors.server.<code>`, falling back to a general message rather than an English one.
    private static func serverMessage(_ message: String, status: Int, code: String?, fieldErrors: [String: [String]]) -> String {
        let localizer = Localizer.shared
        // Without a code it isn't our backend's own answer but something like "Bad Gateway": say it plainly.
        if status == 429 { return t("errors.too_many_requests") }
        if status >= 500 && code == nil { return t("errors.server_unavailable") }
        if localizer.language != .en {
            if let code, let translated = localizer.translation("errors.server.\(code)") { return translated }
            if !fieldErrors.isEmpty { return t("errors.validation") }
            return t("errors.generic")
        }
        // For validation errors, the first field message is more useful than the generic title.
        return fieldErrors.values.first?.first ?? message
    }

    /// The server says this login no longer counts (expired, banned, deleted), as opposed to a request that
    /// merely didn't work out.
    var endsSession: Bool {
        switch self {
        case .sessionExpired: true
        // A 403 or 404 only counts with our backend's code: hosting that's down can answer those too.
        case let .server(status, _, code, _): status == 401 || ([403, 404].contains(status) && code != nil)
        case .cannotConnect, .invalidResponse: false
        }
    }

    var code: String? {
        if case let .server(_, _, code, _) = self { return code }
        return nil
    }
}

/// The backend's error body (RFC 7807 ProblemDetails).
nonisolated struct ProblemDetails: Decodable {
    let title: String?
    let status: Int?
    let code: String?
    let errors: [String: [String]]?
}

extension Error {
    /// True when a request was stopped rather than failed: its task was cancelled (the screen went away, or a
    /// pull to refresh was interrupted). Screens should keep what they show instead of showing an error.
    var isCancellation: Bool {
        if self is CancellationError { return true }
        if let urlError = self as? URLError, urlError.code == .cancelled { return true }
        return false
    }
}
