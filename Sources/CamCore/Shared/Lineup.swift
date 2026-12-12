import Foundation

/// Who stood on stage, as the Stage Timer knows it. Kept with a photo.
public struct Act: Codable, Sendable, Equatable {
    /// The timer's slot id. The same person can stand in two slots.
    public var slot: String
    public var name: String
    /// Instagram handle without the @, or empty.
    public var handle: String
    /// The website's slug; nil for a guest.
    public var slug: String?
    /// `spot`, `headliner` or `host`.
    public var role: String

    public init(slot: String, name: String, handle: String = "", slug: String? = nil, role: String = "spot") {
        self.slot = slot; self.name = name; self.handle = handle; self.slug = slug; self.role = role
    }

    /// For a file name: the handle, else the slug, else the name, in plain
    /// lower case letters.
    public var tag: String {
        for word in [handle, slug ?? "", name] {
            let plain = Act.plain(word)
            if !plain.isEmpty { return plain }
        }
        return "comedian"
    }

    /// One performer for the allowance of photos. A host is one person
    /// over all their spots; everybody else goes by slot.
    public var key: String { role == "host" ? "host:" + tag : slot }

    /// For a caption: the name, with the handle when there is one.
    public var credit: String {
        let at = handle.isEmpty ? "" : "@" + handle
        if name.isEmpty { return at.isEmpty ? tag : at }
        return at.isEmpty ? name : "\(name) (\(at))"
    }

    static func plain(_ word: String) -> String {
        let folded = word.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")).lowercased()
        var out = ""
        for scalar in folded.unicodeScalars {
            if ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) || scalar == "." || scalar == "_" {
                out.unicodeScalars.append(scalar)
            } else if scalar == " " || scalar == "-" {
                if !out.isEmpty, !out.hasSuffix("-") { out += "-" }
            }
        }
        return String(out.prefix(32)).trimmingCharacters(in: CharacterSet(charactersIn: "-._"))
    }
}

/// One set as it happened, from the timer's log. Times are on the
/// tablet's clock, in milliseconds.
public struct SetEntry: Sendable, Equatable {
    public var act: Act
    public var startedAt: Double
    /// Nil while they are on stage.
    public var endedAt: Double?

    public init(act: Act, startedAt: Double, endedAt: Double? = nil) {
        self.act = act; self.startedAt = startedAt; self.endedAt = endedAt
    }
}

/// What the Stage Timer answers on `/api/state`, as far as another app may
/// rely on it (the timer's `docs/api.md`). Read by hand and leniently:
/// everything else in the answer belongs to the timer and may change.
public struct TimerAnswer: Sendable, Equatable {
    public var v = 0
    /// The tablet's clock at the answer, in milliseconds.
    public var now = 0.0
    public var show = ""
    public var screen = ""
    public var slots = 0
    public var log: [SetEntry] = []

    public init() {}

    public static func read(_ data: Data) -> TimerAnswer? {
        guard let top = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let now = (top["now"] as? NSNumber)?.doubleValue else { return nil }
        var answer = TimerAnswer()
        answer.now = now
        answer.v = (top["v"] as? NSNumber)?.intValue ?? 0
        guard let state = top["state"] as? [String: Any] else { return answer }
        answer.show = ((state["show"] as? [String: Any])?["name"] as? String) ?? ""
        answer.screen = state["screen"] as? String ?? ""
        answer.slots = (state["slots"] as? [Any])?.count ?? 0
        for item in state["log"] as? [[String: Any]] ?? [] {
            guard let id = item["id"] as? String, let started = (item["startedAt"] as? NSNumber)?.doubleValue else { continue }
            let act = Act(slot: id, name: item["name"] as? String ?? "", handle: item["handle"] as? String ?? "",
                          slug: item["slug"] as? String, role: item["role"] as? String ?? "spot")
            answer.log.append(SetEntry(act: act, startedAt: started, endedAt: (item["endedAt"] as? NSNumber)?.doubleValue))
        }
        return answer
    }

    /// Tablet clock minus this phone's clock, in milliseconds, from an
    /// answer that arrived at `heard`.
    public func offset(heard: Date) -> Double { now - heard.timeIntervalSince1970 * 1000 }
}

/// Matches a moment against the timer's log.
public enum Onstage {
    /// A set left open longer than this names nobody: somebody forgot to
    /// end it.
    public static let longest = 3 * 3600.0 * 1000

    /// Who was on stage at a moment on the tablet's clock.
    public static func who(_ log: [SetEntry], at ms: Double) -> Act? {
        log.last { $0.startedAt <= ms && ms < ($0.endedAt ?? $0.startedAt + longest) }?.act
    }

    /// Who was on stage at a moment on this phone's clock.
    public static func who(_ log: [SetEntry], at date: Date, offset: Double) -> Act? {
        who(log, at: date.timeIntervalSince1970 * 1000 + offset)
    }

    /// Gives every photo that has no name yet the act that was on stage
    /// when it was taken. Says how many got one.
    @discardableResult
    public static func fill(_ photos: inout [PhotoRecord], log: [SetEntry], offset: Double) -> Int {
        var named = 0
        for index in photos.indices where photos[index].act == nil {
            guard let act = who(log, at: photos[index].taken, offset: offset) else { continue }
            photos[index].act = act
            named += 1
        }
        return named
    }
}

/// Where the tablet is: taken from what was typed, or from the QR code in
/// the tablet's drawer. Only host and port are kept. A pairing key in a
/// scanned link is dropped here and never stored: reading needs none.
public enum TimerAddress {
    public static let port = 8080

    public static func parse(_ text: String) -> String? {
        var rest = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let scheme = rest.range(of: "://") { rest = String(rest[scheme.upperBound...]) }
        for stop in ["/", "?", "#"] {
            if let cut = rest.range(of: stop) { rest = String(rest[..<cut.lowerBound]) }
        }
        if let at = rest.range(of: "@", options: .backwards) { rest = String(rest[at.upperBound...]) }
        let parts = rest.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count <= 2, let host = parts.first.map(String.init), !host.isEmpty,
              host.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || $0 == "." || $0 == "-" }) else { return nil }
        var port = TimerAddress.port
        if parts.count == 2 {
            guard let given = Int(parts[1]), (1...65535).contains(given) else { return nil }
            port = given
        }
        return "\(host.lowercased()):\(port)"
    }
}
