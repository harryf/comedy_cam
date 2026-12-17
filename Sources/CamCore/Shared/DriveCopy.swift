import CryptoKit
import Foundation

/// A show's public gallery on Google Drive, as kept in show.json: one
/// folder per show, and what went into it.
public struct DriveCopy: Codable, Sendable, Equatable {
    public struct Sent: Codable, Sendable, Equatable {
        /// The file on Drive.
        public var file: String
        /// How the photo looked when it was sent (`DriveCopy.mark`).
        public var mark: String
        /// Somebody took the file out of the folder in Drive. It is not
        /// sent again: what was taken out of a public gallery stays out.
        public var gone: Bool?

        public init(file: String, mark: String, gone: Bool? = nil) { self.file = file; self.mark = mark; self.gone = gone }
    }

    public var folder: String
    public var link: String
    /// Anyone with the link can see it.
    public var open: Bool
    /// Photo id to what was sent.
    public var sent: [String: Sent]
    public var updated: Date

    public init(folder: String, link: String, open: Bool = false, sent: [String: Sent] = [:], updated: Date = Date()) {
        self.folder = folder; self.link = link; self.open = open; self.sent = sent; self.updated = updated
    }

    /// Photos in the gallery now.
    public var count: Int { sent.values.filter { $0.gone != true }.count }

    /// Changes when the finished picture or its name would.
    public static func mark(_ photo: PhotoRecord, in show: ShowRecord) -> String {
        struct Seen: Encodable { let look: Look; let tilt: Double?; let frame: Frame?; let name: String }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let seen = Seen(look: show.look(for: photo), tilt: photo.tilt, frame: photo.frame, name: fileName(photo))
        let data = (try? encoder.encode(seen)) ?? Data()
        return SHA256.hash(data: data).prefix(6).map { String(format: "%02x", $0) }.joined()
    }

    /// A photo's name in the gallery: the day, then who (comedian mode) and
    /// when. No score: strangers read these names.
    public static func fileName(_ photo: PhotoRecord) -> String {
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"
        return "\(day.string(from: photo.taken))_\(Roster.stem(photo)).jpg"
    }

    /// The folder's name. The two phones of one night make two galleries.
    public static func folderName(_ show: ShowRecord) -> String {
        "\(show.albumTitle), \(show.kind == .comedian ? "on stage" : "the crowd")"
    }
}

/// What has to happen so the gallery matches the show on the phone.
public struct DrivePlan: Sendable, Equatable {
    public var add: [String] = []
    public var change: [String] = []
    public var drop: [String] = []

    public init(_ show: ShowRecord) {
        let sent = show.drive?.sent ?? [:]
        for photo in show.photos.sorted(by: { $0.taken < $1.taken }) {
            guard let old = sent[photo.id] else { add.append(photo.id); continue }
            if old.gone != true, old.mark != DriveCopy.mark(photo, in: show) { change.append(photo.id) }
        }
        let here = Set(show.photos.map(\.id))
        drop = sent.filter { !here.contains($0.key) && $0.value.gone != true }.keys.sorted()
    }

    public var count: Int { add.count + change.count + drop.count }

    /// "3 to add, 1 to change": nil when the gallery is up to date.
    public var words: String? {
        let parts = [(add.count, "to add"), (change.count, "to change"), (drop.count, "to take out")]
            .filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}

/// Why Drive did not do what was asked.
public enum DriveFault: Error, Equatable, Sendable {
    /// The build carries no Google client ID.
    case notSetUp
    case signedOut
    case cancelled
    case offline
    /// Wait and ask again.
    case busy
    case full
    case missing
    /// The Workspace does not let this be shared with everybody.
    case notShareable
    case other(String)

    /// Worth another try after a pause.
    public var passing: Bool { self == .busy || self == .offline }

    public var words: String {
        switch self {
        case .notSetUp: return "This build has no Google client ID. See README, Google Drive."
        case .signedOut: return "Signed out of Google. Tap again to sign in."
        case .cancelled: return "Sign-in called off."
        case .offline: return "No connection. What was sent is safe: tap again to carry on."
        case .busy: return "Google is busy. Tap again in a minute to carry on."
        case .full: return "Google Drive is full."
        case .missing: return "Google Drive cannot find it any more."
        case .notShareable: return "Google refused the public link. Your Workspace may not allow sharing outside: Admin console, Drive and Docs, Sharing settings."
        case .other(let why): return "Google Drive said no: \(why)"
        }
    }
}

/// The calls to Google, built and read without a network, so they can be
/// tested on the Mac.
public enum DriveCall {
    /// Only files this app made. The rest of the Drive stays out of sight.
    public static let scope = "https://www.googleapis.com/auth/drive.file"
    public static let folderType = "application/vnd.google-apps.folder"
    static let files = "https://www.googleapis.com/drive/v3/files"
    static let uploads = "https://www.googleapis.com/upload/drive/v3/files"

    // MARK: signing in

    /// iOS clients come back through their own client ID, written backwards.
    public static func scheme(_ client: String) -> String {
        client.split(separator: ".").reversed().joined(separator: ".")
    }
    static func landing(_ client: String) -> String { scheme(client) + ":/oauth2redirect" }

    /// A fresh secret for one sign-in: 43 letters nobody can guess.
    public static func secret() -> String {
        base64url(Data((0..<32).map { _ in UInt8.random(in: 0...255) }))
    }
    static func base64url(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    public static func signIn(client: String, verifier: String, state: String) -> URL {
        url("https://accounts.google.com/o/oauth2/v2/auth", [
            ("client_id", client), ("redirect_uri", landing(client)), ("response_type", "code"), ("scope", scope),
            ("code_challenge", base64url(Data(SHA256.hash(data: Data(verifier.utf8))))), ("code_challenge_method", "S256"),
            ("state", state), ("prompt", "select_account"),
        ])
    }

    /// The code in the address Google sent the phone back to. Only an
    /// answer to this very sign-in counts.
    public static func code(in back: URL, state: String) throws -> String {
        let items = URLComponents(url: back, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard value("state") == state else { throw DriveFault.other("the sign-in answer does not match") }
        if let error = value("error") { throw error == "access_denied" ? DriveFault.cancelled : .other(error) }
        guard let code = value("code"), !code.isEmpty else { throw DriveFault.other("no sign-in code came back") }
        return code
    }

    public static func exchange(client: String, code: String, verifier: String) -> URLRequest {
        form([("client_id", client), ("code", code), ("code_verifier", verifier),
              ("grant_type", "authorization_code"), ("redirect_uri", landing(client))])
    }
    public static func refresh(client: String, token: String) -> URLRequest {
        form([("client_id", client), ("refresh_token", token), ("grant_type", "refresh_token")])
    }

    public struct Keys: Decodable, Sendable {
        public let access_token: String
        public let expires_in: Double
        public let refresh_token: String?
    }

    // MARK: files

    public struct File: Decodable, Sendable, Equatable {
        public let id: String
        public var webViewLink: String?
        public var trashed: Bool?
        public var appProperties: [String: String]?
    }
    public struct Page: Decodable, Sendable { public let files: [File]; public let nextPageToken: String? }

    public static func about() -> URLRequest { URLRequest(url: url("https://www.googleapis.com/drive/v3/about", [("fields", "user(displayName,emailAddress)")])) }

    /// The app's home folder, whichever phone made it and wherever it was
    /// moved since.
    public static func findHome() -> URLRequest {
        list("appProperties has { key='kind' and value='home' } and trashed = false", page: nil)
    }
    public static func inside(_ folder: String, page: String?) -> URLRequest {
        list("'\(folder)' in parents and trashed = false", page: page)
    }
    private static func list(_ query: String, page: String?) -> URLRequest {
        URLRequest(url: url(files, [("q", query), ("fields", "nextPageToken,files(id,webViewLink,appProperties)"), ("pageSize", "1000"),
                                    ("orderBy", "createdTime"), ("supportsAllDrives", "true"), ("includeItemsFromAllDrives", "true")]
                                + (page.map { [("pageToken", $0)] } ?? [])))
    }

    public static func makeFolder(_ name: String, in parent: String?, kind: String) -> URLRequest {
        var body: [String: Any] = ["name": name, "mimeType": folderType, "appProperties": ["kind": kind]]
        if let parent { body["parents"] = [parent] }
        return json("POST", url(files, [("fields", "id,webViewLink"), ("supportsAllDrives", "true")]), body)
    }
    public static func look(at file: String) -> URLRequest {
        URLRequest(url: url("\(files)/\(file)", [("fields", "id,webViewLink,trashed"), ("supportsAllDrives", "true")]))
    }
    /// Into Drive's trash, where it can be fetched back for 30 days.
    public static func trash(_ file: String) -> URLRequest {
        json("PATCH", url("\(files)/\(file)", [("fields", "id"), ("supportsAllDrives", "true")]), ["trashed": true])
    }

    /// Anyone with the link may look, nobody finds it by searching. The
    /// files in a folder follow the folder.
    public static func open(_ folder: String) -> URLRequest {
        json("POST", url("\(files)/\(folder)/permissions", [("fields", "id,type,role"), ("supportsAllDrives", "true")]),
             ["type": "anyone", "role": "reader", "allowFileDiscovery": false])
    }
    public static func close(_ folder: String) -> URLRequest {
        var request = URLRequest(url: url("\(files)/\(folder)/permissions/anyoneWithLink", [("supportsAllDrives", "true")]))
        request.httpMethod = "DELETE"
        return request
    }

    /// Opens an upload; the answer's `Location` is where the bytes go.
    /// `replacing`: new contents for a file that is there already.
    public static func upload(name: String, photo: String, mark: String, bytes: Int, into folder: String, replacing file: String? = nil) -> URLRequest {
        var body: [String: Any] = ["name": name, "appProperties": ["photo": photo, "mark": mark]]
        if file == nil { body["parents"] = [folder] }
        let place = file.map { "\(uploads)/\($0)" } ?? uploads
        var request = json(file == nil ? "POST" : "PATCH",
                           url(place, [("uploadType", "resumable"), ("fields", "id"), ("supportsAllDrives", "true")]), body)
        request.setValue("image/jpeg", forHTTPHeaderField: "X-Upload-Content-Type")
        request.setValue(String(bytes), forHTTPHeaderField: "X-Upload-Content-Length")
        return request
    }
    /// The bytes from `from` on.
    public static func send(to session: URL, from: Int, of total: Int) -> URLRequest {
        var request = URLRequest(url: session)
        request.httpMethod = "PUT"
        request.setValue("bytes \(from)-\(total - 1)/\(total)", forHTTPHeaderField: "Content-Range")
        return request
    }
    /// After a break: how much arrived?
    public static func ask(_ session: URL, of total: Int) -> URLRequest {
        var request = URLRequest(url: session)
        request.httpMethod = "PUT"
        request.setValue("bytes */\(total)", forHTTPHeaderField: "Content-Range")
        return request
    }
    /// `bytes=0-42` means 43 arrived. No header: nothing did.
    public static func arrived(_ range: String?) -> Int {
        guard let last = range?.split(separator: "-").last, let n = Int(last) else { return 0 }
        return n + 1
    }

    /// What an answer that is not a success means.
    public static func fault(_ status: Int, _ body: Data) -> DriveFault {
        let top = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        // The token address answers {"error": "invalid_grant"}, Drive an object.
        if let word = top?["error"] as? String { return word == "invalid_grant" ? .signedOut : .other(word) }
        let error = top?["error"] as? [String: Any]
        let reason = ((error?["errors"] as? [[String: Any]])?.first?["reason"] as? String) ?? ""
        switch (status, reason) {
        case (401, _): return .signedOut
        case (404, _): return .missing
        case (429, _), (500..., _), (403, "rateLimitExceeded"), (403, "userRateLimitExceeded"), (403, "sharingRateLimitExceeded"): return .busy
        case (403, "storageQuotaExceeded"), (403, "teamDriveFileLimitExceeded"): return .full
        default: return .other((error?["message"] as? String) ?? (reason.isEmpty ? "error \(status)" : reason))
        }
    }

    // MARK: parts

    static func url(_ base: String, _ query: [(String, String)]) -> URL {
        URL(string: base + "?" + encoded(query))!
    }
    private static func encoded(_ pairs: [(String, String)]) -> String {
        // Stricter than URLComponents, which lets + and ; through.
        let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return pairs.map { "\($0.0)=\($0.1.addingPercentEncoding(withAllowedCharacters: plain) ?? "")" }.joined(separator: "&")
    }
    private static func form(_ pairs: [(String, String)]) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(encoded(pairs).utf8)
        return request
    }
    private static func json(_ method: String, _ url: URL, _ body: [String: Any]) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        return request
    }
}
