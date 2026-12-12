import Foundation

/// Gives performers their numbers. A person gets one with their first
/// kept photo, not when first seen: whoever sets up the phone or walks
/// across the stage leaves no gap in the numbers.
public struct Billing: Sendable {
    /// Added to every number when a show is carried on.
    public var before: Int
    private var given: [String: Int] = [:]

    public init(before: Int = 0) { self.before = before }

    public var count: Int { given.count }

    /// The number of an act that has one.
    public func number(of act: Int?) -> Int? { number(key: act.map { "act:\($0)" }) }

    /// The same for a performer the Stage Timer names.
    public func number(key: String?) -> Int? { key.flatMap { given[$0] } }

    /// The number of an act, given now if it had none.
    public mutating func bill(_ act: Int?) -> Int? { bill(key: act.map { "act:\($0)" }) }

    public mutating func bill(key: String?) -> Int? {
        guard let key else { return nil }
        if let number = given[key] { return number }
        let number = before + given.count + 1
        given[key] = number
        return number
    }
}

/// Keeps a comedian show small: of every performer the best few close
/// pictures and the best few wide ones, from different moments.
public enum Roster {
    /// Photos of each cut every performer should end up with, good or not:
    /// a comedian with a still face and quiet hands goes home with
    /// pictures too. Until then the app shoots more often and keeps what
    /// it gets.
    public static let least = 3
    /// Seconds between photos while a performer is short of `least`.
    public static let eager = 7.0
    /// Seconds of a performer's time on stage in which the app hurries.
    public static let eagerFor = 150.0
    /// Seconds after a performer is first known until their first photo.
    public static let first = 3.0

    /// Is this performer short of a cut? `who` nil is somebody with no
    /// photo yet.
    public static func short(_ photos: [PhotoRecord], who: Int?, cut: Cut? = nil) -> Bool {
        guard let who else { return true }
        return (cut.map { [$0] } ?? Cut.allCases).contains { c in
            photos.filter { $0.who == who && $0.cut == c }.count < least
        }
    }

    /// The name a performer's photos carry until the lineup is known.
    public static func label(_ who: Int?) -> String {
        guard let who else { return "stage" }
        return "comedian-" + (who < 10 ? "0\(who)" : "\(who)")
    }

    /// What a photo's performer is called: the timer's name when it gave
    /// one, else the number.
    public static func label(_ photo: PhotoRecord) -> String { photo.act?.tag ?? label(photo.who) }

    /// A photo's name when it leaves the phone. A photo named by number
    /// during the show carries the performer's tag once the timer's log
    /// has told who it was.
    public static func stem(_ photo: PhotoRecord) -> String {
        guard let act = photo.act else { return photo.id }
        for old in [label(photo.who), "stage"] where photo.id.hasPrefix(old + "_") {
            return act.tag + photo.id.dropFirst(old.count)
        }
        return photo.id
    }

    /// A photo's file name: who, when, which cut.
    public static func name(who: Int?, stamp: String, cut: Cut?) -> String {
        ([label(who), stamp] + (cut.map { [$0.rawValue] } ?? [])).joined(separator: "_")
    }

    /// One performer for the weeding: the timer's when it named the photo,
    /// so a show started twice does not keep a comedian's allowance twice.
    static func person(_ photo: PhotoRecord) -> String { photo.act?.key ?? "#\(photo.who ?? 0)" }

    /// Ids to delete. Per performer and cut the best `each` stay; of two
    /// photos less than `near` seconds apart only the better one, so six
    /// keepers are six moments. Past `limit` in all, the weakest go.
    /// A photo taken by hand always stays.
    public static func over(_ photos: [PhotoRecord], each: Int, limit: Int, near: Double = 12) -> [String] {
        var stay: [PhotoRecord] = []
        var gone: [String] = []
        let ranked = photos.filter { !$0.byHand }.sorted { $0.score == $1.score ? $0.taken < $1.taken : $0.score > $1.score }
        var counts: [String: Int] = [:]
        for photo in ranked {
            let group = "\(person(photo))/\(photo.cut?.rawValue ?? "")"
            let crowded = stay.contains {
                person($0) == person(photo) && $0.cut == photo.cut && abs($0.taken.timeIntervalSince(photo.taken)) < near
            }
            if crowded || counts[group, default: 0] >= each {
                gone.append(photo.id)
            } else {
                stay.append(photo)
                counts[group, default: 0] += 1
            }
        }
        let hand = photos.count - ranked.count
        let extra = stay.count + hand - limit
        if extra > 0 { gone += stay.suffix(extra).map(\.id) }
        return gone
    }
}
