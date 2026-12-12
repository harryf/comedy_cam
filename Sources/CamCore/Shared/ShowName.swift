import Foundation

/// An entry of the calendar chosen in Settings: one show.
public struct DiaryEvent: Sendable, Equatable {
    public var title: String
    public var start: Date
    public var end: Date

    public init(title: String, start: Date, end: Date) {
        self.title = title; self.start = start; self.end = end
    }
}

/// Names a show's folder after the calendar event it belongs to.
public enum ShowName {
    /// How long before an event's start a recording still belongs to it.
    public static let before: TimeInterval = 3600
    /// How long after an event's end a recording still belongs to it.
    public static let after: TimeInterval = 7200

    /// The event a recording started at `now` belongs to, if any. A show
    /// that is running wins, then the next one about to start, then the last
    /// one that is over: so the slack never reaches into a neighbouring show.
    public static func match(_ events: [DiaryEvent], at now: Date,
                             before: TimeInterval = before, after: TimeInterval = after) -> DiaryEvent? {
        if let running = events.filter({ $0.start <= now && now < $0.end }).max(by: { $0.start < $1.start }) {
            return running
        }
        if let coming = events.filter({ now < $0.start && $0.start.timeIntervalSince(now) <= before })
            .min(by: { $0.start < $1.start }) {
            return coming
        }
        return events.filter { now >= $0.end && now.timeIntervalSince($0.end) <= after }
            .max(by: { $0.end < $1.end })
    }

    /// How long a show named by the Stage Timer goes on in the same folder.
    public static let sameNight: TimeInterval = 8 * 3600

    /// The start a show named `title` already has tonight, so a second
    /// Start lands in the same folder.
    public static func carried(_ shows: [ShowRecord], title: String, mode: Mode, now: Date) -> Date? {
        shows.filter { $0.title == title && $0.kind == mode && $0.showStart != nil
            && abs(now.timeIntervalSince($0.started)) < sameNight }
            .max { $0.started < $1.started }?.showStart
    }

    /// An event title as a show name: no emojis, nothing in square brackets,
    /// no separators left dangling at the ends.
    public static func clean(_ title: String) -> String {
        var text = title.replacingOccurrences(of: "\\[[^\\]]*\\]", with: " ", options: .regularExpression)
        text = String(String.UnicodeScalarView(text.unicodeScalars.filter { !isEmoji($0) }))
        text = text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        return text.trimmingCharacters(in: CharacterSet(charactersIn: " -|:;,·•~/"))
    }

    private static func isEmoji(_ scalar: Unicode.Scalar) -> Bool {
        let p = scalar.properties
        // Digits, # and * count as emoji in Unicode; they sit below U+203C.
        if p.isEmojiPresentation || p.isEmojiModifier || (p.isEmoji && scalar.value >= 0x203C) { return true }
        switch scalar.value {
        case 0xFE0F, 0x200D, 0x20E3, 0xE0020...0xE007F: return true   // glue between emoji parts
        default: return false
        }
    }

    /// The folder of a show: the start time, then the name if it has one.
    /// With no name this is the plain date and time the app always used.
    public static func folder(title: String?, start: Date, timeZone: TimeZone = .current) -> String {
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.timeZone = timeZone
        stamp.dateFormat = "yyyy-MM-dd_HHmm"
        let time = stamp.string(from: start)
        guard let title else { return time }
        // Nothing a file system or a share target trips over.
        var name = clean(title).components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|\n\r\t")).joined(separator: " ")
        name = name.components(separatedBy: " ").filter { !$0.isEmpty }.joined(separator: " ")
        name = String(name.prefix(48)).trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        return name.isEmpty ? time : "\(time) \(name)"
    }
}
