import Foundation

/// What the phone's back camera can do without enlarging the picture: the
/// zooms at which a lens takes over, and the zooms at which a sensor with
/// pixels to spare gives a full crop. Worked out from what the phone itself
/// reports, so a new phone needs no new code.
public struct Lenses: Sendable, Equatable {
    /// The camera's own zoom number for what the Camera app calls 1x (2 on
    /// a phone with an ultra wide lens, else 1).
    public var base: Double
    /// Zooms that are sharp, as the Camera app would print them, rising.
    public var stops: [Double]
    /// Where the long lens takes over, as the Camera app would print it.
    /// Nil on a phone without one.
    public var long: Double?

    /// `switches`: the camera's zoom numbers at which the next lens takes
    /// over. `crops`: its zoom numbers at which a sensor crop is still
    /// full detail. `widest`: does the camera start with an ultra wide lens?
    public init(switches: [Double], crops: [Double], widest: Bool) {
        base = widest ? (switches.first ?? 1) : 1
        let one = base
        var all = [1.0] + switches + crops
        if !widest { all = all.filter { $0 >= 1 } }
        var seen: [Double] = []
        for stop in all.map({ ($0 / one * 10).rounded() / 10 }).sorted() where stop > 0 {
            if seen.last.map({ stop - $0 > 0.05 }) ?? true { seen.append(stop) }
        }
        stops = seen
        long = switches.last.map { ($0 / one * 10).rounded() / 10 }.flatMap { $0 >= 2 ? $0 : nil }
    }

    /// A phone with one plain lens.
    public static let plain = Lenses(switches: [], crops: [], widest: false)

    /// The longest zoom that is still sharp. Past it the picture is only
    /// enlarged.
    public var reach: Double { stops.last ?? 1 }
}
