import Foundation

/// Runs the show by the Stage Timer: starts when the first set starts,
/// pauses at the break, goes on with the second half, stops after the end.
/// Pure: it is told what the tablet shows and what the app is doing, and
/// says what to press. It acts on a change only, so a button pressed by
/// hand stands until the evening moves on.
public struct Autopilot: Sendable {
    /// What the tablet's screen asks for.
    public enum Want: String, Sendable { case wait, run, rest, over }
    /// What the app is doing. `busy`: between two states, ask again.
    public enum Doing: Sendable { case idle, busy, running, paused }
    public enum Order: String, Sendable { case start, pause, resume, stop }

    /// The break screen stays this long before the camera rests. At the
    /// first two shows the timer saw, no laugh came after it.
    public static let restAfter = 60.0
    /// The end card stays this long before the show is stopped. Longer,
    /// because it cannot be taken back: somebody may have pressed too far.
    public static let overAfter = 120.0
    /// No tablet for this long, at a moment when the camera is off: it goes
    /// on. Photos too many are weeded, a missed half is gone.
    public static let lostAfter = 180.0
    /// After a start that failed, the next try waits this long.
    public static let again = 15.0
    /// A set on the tablet with nothing in its log for this long is from
    /// another evening.
    public static let stale = 3 * 3600.0 * 1000

    /// Nothing more until `arm`: one show for each time it is switched on.
    public private(set) var done = false
    private var acted: Want?
    private var want: (what: Want, since: Double)?
    private var lost: Double?
    private var notBefore = -Double.infinity

    public init() {}

    public mutating func arm() { self = Autopilot() }

    /// Stopped, by hand or by the end of the show.
    public mutating func stopped() { done = true }

    /// Start, Pause or Resume by hand: it holds until the tablet moves on.
    public mutating func byHand(_ says: Want?, time: Double) {
        if let says, want?.what != says { want = (says, time) }
        acted = want?.what
    }

    /// An order did not work out; try it again in a while.
    public mutating func failed(at time: Double) { acted = nil; notBefore = time + Self.again }

    /// What the tablet's answer asks for; nil when it cannot be read.
    public static func want(_ answer: TimerAnswer, at ms: Double) -> Want? {
        switch answer.screen {
        case "idle", "start": return .wait
        case "break": return .rest
        case "end": return .over
        case "set", "link":
            let last = answer.log.map { $0.endedAt ?? $0.startedAt }.max()
            return last.map { ms - $0 > stale } ?? false ? .wait : .run
        default: return nil
        }
    }

    /// Call about once a second. `says` is nil without a live link.
    public mutating func next(_ says: Want?, doing: Doing, time: Double) -> Order? {
        guard !done else { return nil }
        if let says {
            lost = nil
            if want?.what != says { want = (says, time) }
        } else if lost == nil {
            lost = time
        }
        guard doing != .busy, time >= notBefore, let want else { return nil }
        if says == nil {
            // The tablet was there and is gone. A running show runs on.
            guard let lost, time - lost >= Self.lostAfter, want.what == .wait || want.what == .rest else { return nil }
            guard acted != .run else { return nil }
            // Forget what it said, so its next word counts as new.
            acted = .run
            self.want = (.run, time)
            return doing == .idle ? .start : (doing == .paused ? .resume : nil)
        }
        guard acted != want.what else { return nil }
        let waited = time - want.since
        switch want.what {
        case .wait:
            // A show loaded or reset. Nothing to press.
            acted = .wait
            return nil
        case .run:
            acted = .run
            return doing == .idle ? .start : (doing == .paused ? .resume : nil)
        case .rest:
            guard waited >= Self.restAfter else { return nil }
            acted = .rest
            return doing == .running ? .pause : nil
        case .over:
            // The end card of an earlier show is no reason to do anything.
            guard doing != .idle else { acted = .over; return nil }
            guard waited >= Self.overAfter else { return nil }
            acted = .over
            return .stop
        }
    }
}
