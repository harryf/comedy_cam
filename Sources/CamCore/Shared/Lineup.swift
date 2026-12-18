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

    /// Whoever stands there between two sets: the host, the next act
    /// walking on, somebody moving a chair. One performer for the
    /// allowance, so they do not crowd out the comedians.
    public static let between = Act(slot: "between", name: "Between sets", role: "between")
    public var isBetween: Bool { role == "between" }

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

    /// The set that was the last to end before a moment on the tablet's
    /// clock, and how many seconds ago. Nil while a set runs.
    public static func off(_ log: [SetEntry], at ms: Double) -> Off? {
        guard who(log, at: ms) == nil else { return nil }
        let over = log.compactMap { entry in entry.endedAt.map { (act: entry.act, end: $0) } }.filter { $0.end <= ms }
        return over.max { $0.end < $1.end }.map { Off(act: $0.act, ago: (ms - $0.end) / 1000) }
    }

    /// A set that is over.
    public struct Off: Sendable, Equatable {
        public var act: Act
        public var ago: Double
        public init(act: Act, ago: Double) { self.act = act; self.ago = ago }
    }

    /// Crowd mode: for this many seconds after a set ended, and until the
    /// next one starts, the laughing is still about the one who was on.
    public static let echo = 90.0

    /// Who was on stage at a moment on this phone's clock.
    public static func who(_ log: [SetEntry], at date: Date, offset: Double) -> Act? {
        who(log, at: date.timeIntervalSince1970 * 1000 + offset)
    }

    /// Gives every photo that has no name yet the act that was on stage
    /// when it was taken. Says how many got one. `echo`: seconds after the
    /// end of a set that still count as that set.
    @discardableResult
    public static func fill(_ photos: inout [PhotoRecord], log: [SetEntry], offset: Double, echo: Double = 0) -> Int {
        var named = 0
        for index in photos.indices where photos[index].act == nil {
            let ms = photos[index].taken.timeIntervalSince1970 * 1000 + offset
            guard let act = who(log, at: ms) ?? off(log, at: ms).flatMap({ $0.ago <= echo ? $0.act : nil }) else { continue }
            photos[index].act = act
            named += 1
        }
        return named
    }
}

/// The stage between shows. Before the first set and in the break the
/// people in front of a stage camera are guests finding their seats: on
/// 17 December 2026 they got 47 of 126 photos. So nothing is taken then.
public enum Offstage {
    /// The reason in the log.
    public static let why = "no_show"

    /// The card is not believed against a laughing room: a button on the
    /// tablet is pressed late, or not at all. So many laughs in so many
    /// seconds, and the show is taken to be on. On 17 December 2026 the
    /// start card saw 2 laughs in 4 minutes; the break card 9 in its first
    /// 3 minutes, with the host still talking, and 7 in 3 minutes later on,
    /// when the second half had most likely begun with the card still up.
    public static let lively = 3
    public static let window = 120.0

    /// `screen`: what the tablet shows, nil without a live link. `named`:
    /// somebody known stands there, an act who stays on or the host.
    /// `laugh`: the photo is asked for by a laugh of the room. `laughs`:
    /// laughs begun in the last `window` seconds.
    public static func holds(screen: String?, named: Bool, laugh: Bool = false, laughs: Int = 0) -> Bool {
        switch screen {
        case "idle", "start": return !laugh && laughs < lively
        case "break": return !named && !laugh && laughs < lively
        default: return false
        }
    }
}

/// Who the photos belong to while the timer is linked. A set ends on the
/// timer when the button is pressed, but the comedian often stays for a
/// last bit (two minutes of it on 15 December 2026). So the name stays for
/// as long as the person on stage wears what the act wore.
public struct Encore: Sendable {
    /// A name never outlives its set by more than this, in seconds.
    public static let longest = 180.0
    /// After this long without a set the timer is taken to be out of use,
    /// and people are counted by their clothes as without it.
    public static let pause = 480.0
    /// The last seconds of a set that say what the act wears, but for the
    /// very last, when the host may already be walking on.
    static let memory = 60.0
    static let margin = 3.0
    /// How like those clothes the person there has to be. On the first real
    /// show the act who stayed read 0.63 to 0.91, mostly over 0.75, and the
    /// host 0.2 to 0.68. A wrong name is worse than none.
    public static let same = 0.7
    /// The host is looked for all evening, not for three minutes, and their
    /// name opens the stage in the break: so the line is stricter. Two
    /// people in dark tops have read 0.9 alike; this is no proof.
    public static let hostSame = 0.8
    /// Looks that have a say, and for how many seconds.
    static let looks = 6
    static let recent = 3.0

    private var act: Act?
    private var worn: [(time: Double, wear: Wear)] = []
    private var clothes: Wear?
    private var lately: [(time: Double, like: Double)] = []
    /// The host, as last seen in a set of their own. Between two sets and
    /// after the last one it is mostly the host who stands there.
    private var host: (act: Act, clothes: Wear)?
    private var hostLately: [(time: Double, like: Double)] = []

    public init() {}

    /// A host's set is over: what they wore is kept for the evening.
    private mutating func remember(end: Double) {
        guard let act, act.role == "host" else { return }
        let sure = worn.filter { $0.time <= end - Self.margin }
        if sure.count >= 10, let clothes = Wear.mean(sure.map(\.wear)) { host = (act, clothes) }
    }

    /// `on`: who the timer says is on. `off`: the set that ended last, when
    /// none runs; both nil: no link, so no name. `wear`: what the person on
    /// stage wears in a new look, nil for nobody or no new look.
    /// `over`: the tablet shows the end card. Whoever is not known then is
    /// filed under between sets for as long as it takes, never by number.
    public mutating func who(on: Act?, off: Onstage.Off?, wear: Wear?, time: Double, over: Bool = false) -> Act? {
        if let on {
            if on.slot != act?.slot { remember(end: time); act = on; worn = [] }
            clothes = nil
            lately = []
            hostLately = []
            if let wear { worn.append((time, wear)) }
            if let first = worn.firstIndex(where: { time - $0.time <= Self.memory + Self.margin }), first > 0 { worn.removeFirst(first) }
            return on
        }
        guard let off else { return nil }
        if clothes == nil, host?.act.slot != act?.slot { remember(end: time - off.ago) }
        if let wear, let host { hostLately.append((time, wear.like(host.clothes))) }
        hostLately = hostLately.filter { time - $0.time <= Self.recent }.suffix(Self.looks)
        let hostLikes = hostLately.map(\.like).sorted()
        let hostThere = hostLikes.count >= 3 && hostLikes[(hostLikes.count - 1) / 2] >= Self.hostSame
        let nobody: Act? = hostThere ? host?.act : (over || off.ago <= Self.pause ? .between : nil)
        guard let act, act.slot == off.act.slot, off.ago <= Self.longest else { return nobody }
        if clothes == nil {
            let end = time - off.ago
            let sure = worn.filter { $0.time <= end - Self.margin }
            guard sure.count >= 10 else { return nobody }
            clothes = Wear.mean(sure.map(\.wear))
            // The looks since then have a say already.
            lately = worn.filter { $0.time > end - Self.margin }.map { ($0.time, $0.wear.like(clothes!)) }
        }
        if let wear, let clothes { lately.append((time, wear.like(clothes))) }
        lately = lately.filter { time - $0.time <= Self.recent }.suffix(Self.looks)
        let likes = lately.map(\.like).sorted()
        return likes.count >= 3 && likes[(likes.count - 1) / 2] >= Self.same ? act : nobody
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
