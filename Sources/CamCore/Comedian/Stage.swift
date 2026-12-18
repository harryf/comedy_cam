import CoreGraphics
import Foundation

/// The place in the picture where the comedian stands: marked with a tap on
/// the banner, the mic stand or the back wall. 0 to 1, origin top left of
/// the upright picture.
public struct Stage: Codable, Sendable, Equatable {
    public var x, y: Double
    /// The zoom the picture had when the place was marked.
    public var zoom: Double
    /// False until somebody has tapped the stage.
    public var marked: Bool

    public init(x: Double, y: Double, zoom: Double, marked: Bool = true) {
        self.x = x; self.y = y; self.zoom = zoom; self.marked = marked
    }

    /// Nothing marked: the performer is found without a place to go by.
    public static let middle = Stage(x: 0.5, y: 0.5, zoom: 1, marked: false)

    private func grown(at zoom: Double) -> Double { zoom / max(0.1, self.zoom) }

    /// Where the marked place is at another zoom. The picture grows from
    /// its middle.
    public func point(at zoom: Double) -> CGPoint {
        let k = grown(at: zoom)
        return CGPoint(x: 0.5 + (x - 0.5) * k, y: 0.5 + (y - 0.5) * k)
    }

    /// How far to the side of the mark a performer may stand, as a part of
    /// the picture's width.
    public func reach(at zoom: Double) -> Double { min(0.6, Stage.side * grown(at: zoom)) }

    /// How far above or below a person the mark may be: a banner hangs over
    /// the head, a mic stand ends at the chest.
    public func rise(at zoom: Double) -> Double { min(0.8, Stage.above * grown(at: zoom)) }

    /// First guesses, at the zoom of the mark.
    static let side = 0.25
    static let above = 0.3

    /// Which of the people in the picture is the performer. With a mark:
    /// the one nearest it; people in the foreground and people walking past
    /// are too far from it and are left out. Without a mark: the one
    /// highest in the picture, since a stage is seen over the heads of the
    /// crowd. Either way a person whose face is seen goes first: the
    /// performer faces the camera, the crowd has its back to it.
    /// `faces`: every face found in the picture. Nil when nobody fits.
    public func pick(_ people: [CGRect], faces: [CGRect] = [], at zoom: Double) -> Int? {
        let mark = point(at: zoom)
        let reach = reach(at: zoom), rise = rise(at: zoom)
        var best: (index: Int, cost: Double)?
        for (i, box) in people.enumerated() where box.height >= Stage.smallest {
            var cost: Double
            if marked {
                let dx = mark.x < box.minX ? box.minX - mark.x : (mark.x > box.maxX ? mark.x - box.maxX : 0)
                let dy = mark.y < box.minY ? box.minY - mark.y : (mark.y > box.maxY ? mark.y - box.maxY : 0)
                guard dx <= reach, dy <= rise else { continue }
                // Off to the side counts more than above or below.
                cost = Double(dx) + 0.5 * Double(dy)
            } else {
                cost = 0.5 * Double(box.minY)
            }
            // Of two people equally placed, the taller is the likelier.
            cost -= 0.05 * Double(box.height)
            if Stage.facing(box, faces) { cost -= 0.4 }
            if best == nil || cost < best!.cost { best = (i, cost) }
        }
        return best?.index
    }

    /// Is one of the faces this body's own?
    public static func facing(_ body: CGRect, _ faces: [CGRect]) -> Bool {
        let wide = body.insetBy(dx: -body.width * 0.1, dy: -body.height * 0.05)
        return faces.contains { wide.contains(CGPoint(x: $0.midX, y: $0.midY)) && $0.midY < body.minY + body.height * 0.45 }
    }

    /// A person smaller than this part of the picture's height is too far
    /// away to be the act.
    static let smallest = 0.06

    /// Somebody who more than fills the picture is not performing: they
    /// are walking up to the phone, or past it.
    public static func tooNear(_ body: CGRect) -> Bool {
        body.height > 0.92 || (body.minY < 0.01 && body.maxY > 0.99)
    }
}

/// Turns places between the camera's own picture (on its side, as the
/// sensor sees it) and the upright one. `angle` is how far the sensor's
/// picture is turned clockwise to stand upright: 90 for a phone held
/// upright, 0 or 180 on its side.
public enum Turn {
    public static func upright(_ p: CGPoint, angle: Int) -> CGPoint {
        switch ((angle % 360) + 360) % 360 {
        case 90: return CGPoint(x: 1 - p.y, y: p.x)
        case 180: return CGPoint(x: 1 - p.x, y: 1 - p.y)
        case 270: return CGPoint(x: p.y, y: 1 - p.x)
        default: return p
        }
    }

    public static func native(_ p: CGPoint, angle: Int) -> CGPoint {
        switch ((angle % 360) + 360) % 360 {
        case 90: return CGPoint(x: p.y, y: 1 - p.x)
        case 180: return CGPoint(x: 1 - p.x, y: 1 - p.y)
        case 270: return CGPoint(x: 1 - p.y, y: p.x)
        default: return p
        }
    }

    public static func native(_ r: CGRect, angle: Int) -> CGRect {
        let a = native(CGPoint(x: r.minX, y: r.minY), angle: angle)
        let b = native(CGPoint(x: r.maxX, y: r.maxY), angle: angle)
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }
}

/// How far to zoom in on the performer.
public enum StageFraming {
    /// The body should take up this much of the picture's height: room for
    /// raised arms above and a step to the side.
    public static let fill = 0.62

    /// The zoom that makes the body fill the picture as wanted. `heights`:
    /// body heights seen at zoom `now`, as parts of the picture's height.
    /// `most`: the longest lens. With nobody seen the zoom stays.
    public static func zoom(now: Double, heights: [Double], most: Double) -> Double {
        let seen = heights.filter { $0 > 0 }.sorted()
        guard !seen.isEmpty else { return now }
        let middle = seen[seen.count / 2]
        let wanted = now * fill / middle
        return (min(most, max(1, wanted)) * 10).rounded() / 10
    }

    /// Air kept between the body and the picture's sides, and over the head.
    public static let side = 0.08
    public static let over = 0.08

    /// The same, but only as far as the whole body stays in the picture.
    /// The picture grows from its middle and the phone cannot turn, so
    /// somebody standing off to a side allows less zoom than their height
    /// asks for. `boxes`: the body as seen at zoom `now`, 0 to 1, origin
    /// top left. A body cut off at a side now means a clear step out.
    public static func zoom(now: Double, boxes: [CGRect], most: Double) -> Double {
        let seen = boxes.filter { $0.height > 0 }
        guard !seen.isEmpty else { return now }
        func middle(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }
        var grow = fill / middle(seen.map { Double($0.height) })
        let reach = middle(seen.map { max(abs(Double($0.minX) - 0.5), abs(Double($0.maxX) - 0.5)) })
        if reach > 0.01 { grow = min(grow, (0.5 - side) / reach) }
        let head = middle(seen.map { 0.5 - Double($0.minY) })
        if head > 0.01 { grow = min(grow, (0.5 - over) / head) }
        if seen.filter({ $0.minX < 0.01 || $0.maxX > 0.99 }).count * 2 > seen.count { grow = min(grow, 0.75) }
        return (min(most, max(1, now * grow)) * 10).rounded() / 10
    }
}

/// Says, before the show, whether the phone is pointed well. The zoom grows
/// from the middle of the picture and the phone cannot turn, so a stage off
/// to one side keeps the zoom short: on 17 December 2026 the performers
/// stood at 0.6 across, the zoom stayed near 2x and the close cuts came out
/// about 1,000 pixels tall.
public struct AimCheck: Sendable, Equatable {
    public enum Turn: String, Sendable { case left, right, up, down }
    /// The zoom a body standing there now allows; nil with nobody seen.
    public var reach: Double?
    /// Which way to turn the phone; nil when it is pointed well.
    public var turn: Turn?

    /// The stage this far from the middle, sideways, is fine.
    public static let aside = 0.05
    /// A body's middle this far above or below the picture's is fine.
    public static let offLevel = 0.1

    /// `body`: the performer as seen at `zoom`, 0 to 1, origin top left.
    /// `mark`: the stage as tapped, when nobody stands there yet.
    public static func check(body: CGRect?, zoom: Double, mark: Stage?, most: Double) -> AimCheck {
        if let body, body.height > 0 {
            let plain = StageZoom.plain(body, zoom: zoom)
            let need = StageZoom.need(plain, air: StageFraming.side)
            let fit = min(StageFraming.fill / max(0.01, Double(plain.height)), need > 0.01 ? 0.5 / need : most)
            let reach = (min(most, max(1, fit)) * 10).rounded() / 10
            let dx = Double(plain.midX) - 0.5, dy = Double(plain.midY) - 0.5
            if abs(dx) > aside { return AimCheck(reach: reach, turn: dx > 0 ? .right : .left) }
            if abs(dy) > offLevel { return AimCheck(reach: reach, turn: dy > 0 ? .down : .up) }
            return AimCheck(reach: reach, turn: nil)
        }
        guard let mark, mark.marked else { return AimCheck(reach: nil, turn: nil) }
        let dx = Double(mark.point(at: 1).x) - 0.5
        return AimCheck(reach: nil, turn: abs(dx) > aside ? (dx > 0 ? .right : .left) : nil)
    }

    /// For the screen, in a line.
    public var word: String {
        let far = reach.map { "Zoom reaches \($0 == $0.rounded() ? "\(Int($0))" : "\($0)")x. " } ?? ""
        switch turn {
        case .left: return far + "Turn the phone left: the stage belongs on the line."
        case .right: return far + "Turn the phone right: the stage belongs on the line."
        case .up: return far + "Tilt the phone up a little."
        case .down: return far + "Tilt the phone down a little."
        case nil: return reach == nil ? "" : far + "Well aimed."
        }
    }
}
