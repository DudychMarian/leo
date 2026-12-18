import Foundation

/// Values you must set before submitting to the App Store.
nonisolated enum AppConfig {
    /// Host PRIVACY.md somewhere public (GitHub Pages, Notion, your site) and paste the URL here.
    static let privacyPolicyURL = URL(string: "https://example.com/leo/privacy")!
    /// Shown in Settings → Contact support.
    static let supportEmail = "support@example.com"

    /// Leo's server (see Backend/README.md): estimates, sign-in and sync.
    #if DEBUG && targetEnvironment(simulator)
    // The Simulator reaches the Mac's local dev server at 127.0.0.1.
    static let apiBaseURL = URL(string: "http://127.0.0.1:8787/api")!
    #else
    // Leo's live server on Vercel (project leo-backend).
    static let apiBaseURL = URL(string: "https://leo-backend-mu.vercel.app/api")!
    #endif

    static var estimateURL: URL { apiBaseURL.appending(path: "estimate") }

    /// Lets debug builds estimate without an account against a dev server started with
    /// LEO_APP_TOKEN=dev-token. Release builds always use the signed-in session.
    #if DEBUG
    static let devToken: String? = "dev-token"
    #else
    static let devToken: String? = nil
    #endif

    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }
}
