import CoreGraphics
import Foundation

/// Decides when the zoom moves, and how far. `StageFraming` answers "what
/// would fit this body right now"; this remembers the last seconds, so a
/// comedian who walks up and down gets one zoom that holds the whole walk
/// and not a zoom that chases every step. Bodies are remembered as they
/// would stand in the picture at 1x, so what was seen survives a zoom.
///
/// Set on the first real show (15 December 2026): the old rule moved the
/// zoom 651 times in two hours and took back every third move within five
/// seconds.
public struct StageZoom: Sendable {
    /// Seconds of walking that one zoom should hold.
    public static let memory = 15.0
    /// Seconds of looks needed before the zoom goes in.
    public static let least = 5.0
    /// Seconds the zoom stays before it may go in again.
    public static let rest = 10.0
    /// In only for a gain of this much.
    public static let gain = 1.25
    /// Out, with no hurry, once the picture is this much too tight.
    public static let loose = 0.85
    /// A body nearer the edge than this is about to leave the picture.
    public static let edge = 0.02
    /// The share of the last looks whose body has to fit.
    public static let hold = 0.85

    /// A close-up visit: head and chest on the long lens. Seconds it lasts
    /// at most, and seconds between two of them.
    public static let visit = 12.0
    public static let every = 60.0
    /// The share of the last looks in which head and chest must fit the
    /// long lens before a visit starts.
    public static let sure = 0.8

    private struct Seen: Sendable { var time: Double; var box: CGRect; var cut: Bool }
    private var seen: [Seen] = []
    private var moved = -100.0
    private var began: Double?
    private var ended = -100.0
    /// How tall the performer is at 1x, from looks at the whole body.
    private var tall: Double?

    public init() {}

    /// Is the long lens on the face right now?
    public var visiting: Bool { began != nil }

    /// What was seen says nothing about the picture any more.
    public mutating func forget() { self = StageZoom() }

    /// The zoom was moved by somebody else.
    public mutating func moved(at time: Double) { moved = time; began = nil }

    /// A body as it would stand in the picture at 1x.
    public static func plain(_ box: CGRect, zoom: Double) -> CGRect {
        let z = max(0.1, zoom)
        return CGRect(x: 0.5 + (box.minX - 0.5) / z, y: 0.5 + (box.minY - 0.5) / z, width: box.width / z, height: box.height / z)
    }

    /// One look. `box`: the body at `zoom`, nil when nobody is there.
    /// `most`: the longest zoom for the whole body. `lens`: where the long
    /// lens takes over, nil when close-ups are not wanted now. Returns the
    /// zoom to go to, or nil to stay.
    public mutating func feed(time: Double, box: CGRect?, zoom: Double, most: Double, lens: Double? = nil) -> Double? {
        // Looks taken before the lens moved may still be on their way.
        if time - moved < 0.4 { return nil }
        guard let box, box.height > 0 else {
            // Lost in a close-up: step back and look.
            if began != nil, time - (seen.last?.time ?? time) >= 1 { return leave(time, zoom: zoom, most: most) }
            return nil
        }
        // Cut off at a side, or over the head: nobody knows how far it goes on.
        let cut = box.minX < 0.01 || box.maxX > 0.99 || box.minY < 0.005
        seen.append(Seen(time: time, box: Self.plain(box, zoom: zoom), cut: cut))
        if let old = seen.firstIndex(where: { time - $0.time <= Self.memory }), old > 0 { seen.removeFirst(old) }

        if began != nil, let lens, abs(zoom - lens) > 0.05 {
            // The show was in the middle of a burst and did not follow: ask again soon.
            began = nil
            ended = time - Self.every + 5
        }
        if let start = began {
            if lens == nil || time - start >= Self.visit { return leave(time, zoom: zoom, most: most) }
            let last = seen.suffix(3)
            if last.count == 3, time - moved >= 1, last.filter({ !fits($0.box, at: zoom) }).count >= 2 {
                return leave(time, zoom: zoom, most: most)
            }
            return nil
        }
        learnHeight()
        // The body is leaving the picture: out within a second.
        let last = seen.suffix(3)
        if last.count == 3, time - moved >= 1 {
            let leaving = last.filter { $0.cut || Self.need($0.box, air: Self.edge) > 0.5 / zoom }
            if leaving.count >= 2 {
                let out = min(fit(Array(seen), most: most), tenth(zoom * (last.contains(where: \.cut) ? 0.75 : 0.9)))
                if out < zoom { moved = time; return max(1, out) }
            }
        }
        guard let first = seen.first, time - first.time >= Self.least, time - moved >= Self.rest else { return nil }
        if let lens, lens > zoom, time - ended >= Self.every {
            let lately = seen.filter { time - $0.time <= 8 }
            if lately.count >= 10, Double(lately.filter { fits($0.box, at: lens) }.count) >= Self.sure * Double(lately.count) {
                began = time
                moved = time
                return lens
            }
        }
        let fit = fit(seen, most: most)
        if fit > zoom * Self.gain || fit < zoom * Self.loose { moved = time; return fit }
        return nil
    }

    private mutating func leave(_ time: Double, zoom: Double, most: Double) -> Double? {
        began = nil
        ended = time
        moved = time
        // Boxes seen through the long lens are cut off below; the head's
        // place in them still holds, the height is the one known before.
        let height = tall ?? 0.25
        for i in seen.indices where seen[i].box.height < height {
            seen[i].box.size.height = height
            seen[i].cut = false
        }
        let back = min(fit(seen, most: most), tenth(zoom * 0.9))
        return back < zoom ? back : nil
    }

    private mutating func learnHeight() {
        let heights = seen.filter { !$0.cut }.map { Double($0.box.height) }.sorted()
        if heights.count >= 5 { tall = heights[heights.count / 2] }
    }

    /// How far from the middle of the picture a body reaches at 1x, with
    /// `air` kept at the sides and over the head.
    public static func need(_ box: CGRect, air: Double) -> Double {
        let grow = 0.5 / (0.5 - air)
        return max(0.5 - Double(box.minX), Double(box.maxX) - 0.5, 0.5 - Double(box.minY)) * grow
    }

    /// The zoom that shows the whole body in nearly all of these looks.
    private func fit(_ looks: [Seen], most: Double) -> Double {
        guard !looks.isEmpty else { return 1 }
        let heights = looks.map { Double($0.box.height) }.sorted()
        let needs = looks.map { Self.need($0.box, air: StageFraming.side) * ($0.cut ? 1.2 : 1) }.sorted()
        let reach = needs[min(needs.count - 1, Int(Double(needs.count) * Self.hold))]
        let zoom = min(StageFraming.fill / max(0.01, heights[heights.count / 2]), reach > 0.01 ? 0.5 / reach : most)
        return min(most, max(1, tenth(zoom)))
    }

    /// Do head and chest, as the close cut takes them, fit at this zoom?
    private func fits(_ box: CGRect, at zoom: Double) -> Bool {
        let height = tall ?? Double(box.height), middle = Double(box.midX), half = 0.5 / zoom
        let left = middle - height * 0.28, right = middle + height * 0.28
        let top = Double(box.minY) - height * 0.1, bottom = Double(box.minY) + height * 0.42
        return left >= 0.5 - half && right <= 0.5 + half && top >= 0.5 - half && bottom <= 0.5 + half
    }

    private func tenth(_ zoom: Double) -> Double { (zoom * 10).rounded() / 10 }
}
