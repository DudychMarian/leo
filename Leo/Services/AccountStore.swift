import Foundation
import AuthenticationServices
import CryptoKit

/// Who is signed in, and signing in and out.
@Observable
@MainActor
final class AccountStore {
    static let shared = AccountStore()

    private enum Keys {
        static let userID = "account.userID"
        static let email = "account.email"
        static let appleUser = "account.appleUser"
        /// The last account that used this phone, to keep accounts' data apart.
        static let lastUserID = "account.lastUserID"
    }

    private(set) var isSignedIn = Session.token != nil
    private(set) var email = UserDefaults.standard.string(forKey: Keys.email)
    private(set) var isWorking = false
    var errorMessage: String?

    // MARK: Sign in

    /// A fresh random value for each Sign in with Apple attempt. Apple signs its SHA-256 into the
    /// identity token, and the server checks it, so a captured token can't be replayed.
    private(set) var nonce = AccountStore.makeNonce()

    func prepare(_ request: ASAuthorizationAppleIDRequest) {
        nonce = Self.makeNonce()
        request.requestedScopes = [.fullName, .email]
        request.nonce = SHA256.hash(data: Data(nonce.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func complete(_ result: Result<ASAuthorization, Error>) async {
        switch result {
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code != .canceled {
                errorMessage = String(localized: "Sign in with Apple didn't work. Please try again.")
            }
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let identityToken = String(data: tokenData, encoding: .utf8) else {
                errorMessage = String(localized: "Sign in with Apple didn't work. Please try again.")
                return
            }
            // Apple shares the name only the first time; keep it for the profile.
            if let name = credential.fullName?.givenName, !name.isEmpty,
               (UserDefaults.standard.string(forKey: ProfileKeys.name) ?? "").isEmpty {
                UserDefaults.standard.set(name, forKey: ProfileKeys.name)
            }
            UserDefaults.standard.set(credential.user, forKey: Keys.appleUser)
            await openSession(path: "auth/apple", body: AppleBody(identityToken: identityToken, nonce: nonce, email: credential.email))
        }
    }

    /// Sign-in for installs without Sign in with Apple (a free Apple developer account).
    /// The invite code is set on the server; the account is a random key kept in this phone's Keychain.
    func signIn(inviteCode: String) async {
        let code = inviteCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else { return }
        await openSession(path: "auth/invite", body: InviteBody(code: code, accountKey: AccountKey.current()))
    }

    #if DEBUG
    /// A test account from a dev server started with LEO_DEV_AUTH=1.
    func signInForTesting() async {
        await openSession(path: "auth/dev", body: Empty())
    }
    #endif

    private struct AppleBody: Encodable {
        let identityToken: String
        let nonce: String
        let email: String?
    }
    private struct InviteBody: Encodable {
        let code: String
        let accountKey: String
    }
    private struct Empty: Encodable {}
    private struct SessionBody: Decodable {
        struct User: Decodable {
            let id: String
            let email: String?
        }
        let token: String
        let user: User
    }

    private func openSession(path: String, body: some Encodable) async {
        isWorking = true
        defer { isWorking = false }
        do {
            let data = try await LeoAPI.send(path, method: "POST", json: body)
            let session = try LeoAPI.decoder.decode(SessionBody.self, from: data)
            let defaults = UserDefaults.standard
            // Data left by a different account must not end up in this one.
            if let last = defaults.string(forKey: Keys.lastUserID), last != session.user.id {
                SyncEngine.shared.wipeLocal()
            }
            Session.store(session.token)
            defaults.set(session.user.id, forKey: Keys.userID)
            defaults.set(session.user.id, forKey: Keys.lastUserID)
            defaults.set(session.user.email, forKey: Keys.email)
            email = session.user.email
            errorMessage = nil
            isSignedIn = true
            // Uploads what's on the phone and downloads the account's data.
            await SyncEngine.shared.sync(pull: true)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Sign out

    /// Sends anything not yet synced, then removes the account's data from this phone.
    func signOut() async {
        isWorking = true
        defer { isWorking = false }
        await SyncEngine.shared.sync(pull: false)
        endSession()
    }

    /// Deletes the account and everything stored with it on the server, then on this phone.
    func deleteAccount() async throws {
        isWorking = true
        defer { isWorking = false }
        _ = try await LeoAPI.send("account", method: "DELETE")
        UserDefaults.standard.removeObject(forKey: Keys.lastUserID)
        endSession()
    }

    /// The server no longer accepts the session (expired or account deleted elsewhere).
    /// Keeps the data on the phone so nothing unsent is lost; signing in again syncs it.
    func sessionExpired() {
        Session.store(nil)
        isSignedIn = false
        errorMessage = String(localized: "Please sign in again.")
    }

    private func endSession() {
        SyncEngine.shared.wipeLocal()
        // Health keeps its copy; forget what Leo wrote so it isn't removed or written twice later.
        UserDefaults.standard.removeObject(forKey: HealthKeys.synced)
        Session.store(nil)
        for key in [Keys.userID, Keys.email, Keys.appleUser] { UserDefaults.standard.removeObject(forKey: key) }
        email = nil
        isSignedIn = false
    }

    /// Signs out if the Apple ID stopped trusting Leo (revoked in Settings → Apple Account).
    func checkAppleCredential() async {
        guard isSignedIn, let user = UserDefaults.standard.string(forKey: Keys.appleUser) else { return }
        let state = try? await ASAuthorizationAppleIDProvider().credentialState(forUserID: user)
        if state == .revoked { endSession() }
    }

    private static func makeNonce() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// The private key behind an invite-code account. Made once, kept in the Keychain (which survives
/// reinstalling the app), and never shown. Losing it means losing access to that account.
nonisolated enum AccountKey {
    private static let service = "leo.account-key"

    static func current() -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
           let data = result as? Data, let key = String(data: data, encoding: .utf8) {
            return key
        }
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let key = Data(bytes).base64EncodedString()
        let add: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecValueData as String: Data(key.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        SecItemAdd(add as CFDictionary, nil)
        return key
    }
}
