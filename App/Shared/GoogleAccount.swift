import AuthenticationServices
import Foundation
import Security
import UIKit

/// Signed in to Google, for the public galleries and nothing else: the app
/// may only touch files it made itself. The lasting key lives in this
/// phone's Keychain; no key is ever logged or printed.
@MainActor
final class GoogleAccount: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    @Published private(set) var signedIn = false
    /// Whose Drive it is, for the settings.
    @Published private(set) var who = ""

    /// Put in by `scripts/install.sh` from Local.xcconfig; not in the repo.
    let client = (Bundle.main.object(forInfoDictionaryKey: "GoogleClientID") as? String) ?? ""
    var ready: Bool { client.hasSuffix(".apps.googleusercontent.com") }

    private var pass: (token: String, until: Date)?
    private var asking: Task<String, Error>?
    private var session: ASWebAuthenticationSession?

    override init() {
        super.init()
        signedIn = Safe.read() != nil
        who = UserDefaults.standard.string(forKey: "googleWho") ?? ""
    }

    // MARK: in and out

    func signIn() async throws {
        guard ready else { throw DriveFault.notSetUp }
        let verifier = DriveCall.secret(), state = DriveCall.secret()
        let back: URL = try await withCheckedThrowingContinuation { answer in
            let session = ASWebAuthenticationSession(url: DriveCall.signIn(client: client, verifier: verifier, state: state),
                                                     callbackURLScheme: DriveCall.scheme(client)) { url, error in
                if let url { answer.resume(returning: url); return }
                let off = (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin
                answer.resume(throwing: off ? DriveFault.cancelled : DriveFault.other(error?.localizedDescription ?? "sign-in failed"))
            }
            session.presentationContextProvider = self
            self.session = session
            // False means the completion is never called.
            if !session.start() { answer.resume(throwing: DriveFault.other("the sign-in page did not open")) }
        }
        session = nil
        let code = try DriveCall.code(in: back, state: state)
        let keys = try await keys(DriveCall.exchange(client: client, code: code, verifier: verifier))
        guard let lasting = keys.refresh_token, Safe.write(lasting) else { throw DriveFault.other("the sign-in could not be kept") }
        pass = (keys.access_token, Date().addingTimeInterval(keys.expires_in - 120))
        signedIn = true
        await learnWho()
    }

    /// Forgets the key on this phone. The other phone stays signed in, so
    /// nothing is revoked at Google.
    func signOut() {
        Safe.clear()
        pass = nil; signedIn = false; who = ""
        UserDefaults.standard.removeObject(forKey: "googleWho")
    }

    private func learnWho() async {
        struct About: Decodable { struct User: Decodable { let emailAddress: String? }; let user: User }
        guard let token = try? await token() else { return }
        var request = DriveCall.about()
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let about = try? JSONDecoder().decode(About.self, from: data) else { return }
        who = about.user.emailAddress ?? ""
        UserDefaults.standard.set(who, forKey: "googleWho")
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows).first(where: \.isKeyWindow) ?? ASPresentationAnchor()
        }
    }

    // MARK: the hourly key

    /// A key good for the next calls. Several uploads ask at once; Google is
    /// asked one time. `stale`: the key Google just refused.
    func token(stale: String? = nil) async throws -> String {
        if let pass, pass.until > Date(), pass.token != stale { return pass.token }
        if let asking { return try await asking.value }
        guard ready else { throw DriveFault.notSetUp }
        guard let lasting = Safe.read() else { signedIn = false; throw DriveFault.signedOut }
        let task = Task { () throws -> String in
            let keys = try await keys(DriveCall.refresh(client: client, token: lasting))
            pass = (keys.access_token, Date().addingTimeInterval(keys.expires_in - 120))
            return keys.access_token
        }
        asking = task
        defer { asking = nil }
        do { return try await task.value } catch DriveFault.signedOut {
            signOut()
            throw DriveFault.signedOut
        }
    }

    private func keys(_ request: URLRequest) async throws -> DriveCall.Keys {
        let data: Data, response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request) } catch { throw DriveFault.offline }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw DriveCall.fault(status, data) }
        guard let keys = try? JSONDecoder().decode(DriveCall.Keys.self, from: data) else { throw DriveFault.other("unreadable sign-in answer") }
        return keys
    }

    /// One entry in the Keychain, on this phone only and in no backup.
    private enum Safe {
        static var place: [CFString: Any] {
            [kSecClass: kSecClassGenericPassword, kSecAttrService: "google-drive", kSecAttrAccount: "refresh"]
        }
        static func read() -> String? {
            var ask = place
            ask[kSecReturnData] = true
            var found: CFTypeRef?
            guard SecItemCopyMatching(ask as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
            return String(data: data, encoding: .utf8)
        }
        static func write(_ key: String) -> Bool {
            clear()
            var entry = place
            entry[kSecValueData] = Data(key.utf8)
            entry[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            return SecItemAdd(entry as CFDictionary, nil) == errSecSuccess
        }
        static func clear() { SecItemDelete(place as CFDictionary) }
    }
}
