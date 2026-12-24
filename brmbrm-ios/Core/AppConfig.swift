import Foundation

enum AppConfig {
    /// Where the backend runs. Pick the scheme next to the Run button:
    /// - **BrmBrm Local**: the API on your Mac. The Simulator reaches it at `localhost`; a real iPhone
    ///   over Wi-Fi at the Mac's `.local` name.
    /// - **BrmBrm Dev**: the Dev server on Railway. Its archives use the TestFlight configuration, so
    ///   TestFlight testers stay on Dev too.
    /// - **BrmBrm**: the production server (`https://api.brmbrmapp.com`), Release configuration. App Store
    ///   builds are archived from this scheme.
    ///
    /// Each build configuration sets its address in `BRMBRM_API_URL` (target › Build Settings › User-Defined),
    /// which Info.plist passes to the app as `BrmBrmAPIURL`.
    /// A `BRMBRM_API_URL` environment variable overrides it (only when started from Xcode or `simctl`).
    static let apiBaseURL: URL = {
        if let override = ProcessInfo.processInfo.environment["BRMBRM_API_URL"], let url = URL(string: override) {
            return url
        }
        #if LOCAL && targetEnvironment(simulator)
        return URL(string: "http://localhost:5105")!   // the Simulator shares your Mac's network
        #else
        guard let value = Bundle.main.object(forInfoDictionaryKey: "BrmBrmAPIURL") as? String,
              let url = URL(string: value) else {
            fatalError("BRMBRM_API_URL isn't set for this build configuration.")
        }
        return url
        #endif
    }()

    /// The public website, which hosts the legal pages below. Change it here if the domain changes.
    static let websiteURL = URL(string: "https://brmbrmapp.com")!
    /// The legal and support pages in the app's language: Croatian ones live under `/hr`.
    static var termsURL: URL { localizedPage("terms") }
    static var privacyURL: URL { localizedPage("privacy") }
    /// Help and how to reach us.
    static var supportURL: URL { localizedPage("support") }

    private static func localizedPage(_ page: String) -> URL {
        switch Localizer.shared.language {
        case .en: websiteURL.appending(path: page)
        case .hr: websiteURL.appending(path: "hr").appending(path: page)
        }
    }

    /// Turns a server path like "/uploads/cars/1.jpg" into a full URL.
    static func url(for path: String?) -> URL? {
        guard let path, !path.isEmpty else { return nil }
        return URL(string: path, relativeTo: apiBaseURL)
    }
}
