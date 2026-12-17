import Foundation

/// Which way the phone faces, as the motion sensors report it (a rotation
/// against a frame that stays put while the sensors run). No compass in it.
public struct Facing: Sendable, Equatable {
    public var x, y, z, w: Double

    public init(x: Double = 0, y: Double = 0, z: Double = 0, w: Double = 1) {
        self.x = x; self.y = y; self.z = z; self.w = w
    }

    /// How far the phone has turned between two readings, in degrees.
    public func degrees(to other: Facing) -> Double {
        let dot = abs(x * other.x + y * other.y + z * other.z + w * other.w)
        return 2 * acos(min(1, dot)) * 180 / .pi
    }
}

/// One reading of the phone's motion sensors.
public struct MotionSample: Sendable {
    /// Seconds on the sensors' own clock.
    public var time: Double
    /// How fast the phone turns, radians a second.
    public var turn: Double
    /// How hard it is pushed, in g, gravity taken out.
    public var push: Double
    /// Gravity in the phone's own axes: x to the right of the screen, y to
    /// its top, z out of the glass.
    public var gx, gy, gz: Double
    public var facing: Facing

    public init(time: Double, turn: Double = 0, push: Double = 0, gx: Double = -1, gy: Double = 0, gz: Double = 0,
                facing: Facing = Facing()) {
        self.time = time; self.turn = turn; self.push = push
        self.gx = gx; self.gy = gy; self.gz = gz; self.facing = facing
    }
}

/// Knows whether the phone stands still, is being moved, or has come to rest
/// pointing somewhere else. Small shaking (bass, a foot on the stage) is
/// under the lines and counts as still.
public struct Steady: Sendable {
    public struct Limits: Sendable {
        public var turn, push: Double
        public init(turn: Double, push: Double) { self.turn = turn; self.push = push }
    }

    public enum Event: Sendable, Equatable {
        /// The phone was knocked or picked up: no photos for now.
        case moved
        /// It stands again. `newPlace`: it points somewhere else, or was
        /// carried, so what was learned about the room is stale.
        case settled(newPlace: Bool, degrees: Double, seconds: Double)
    }

    /// Over this a photo would smear and the phone counts as moving. At
    /// 1/60 s, 0.25 rad/s is a blur of a dozen pixels.
    public var rough = Limits(turn: 0.25, push: 0.12)
    /// Under this the phone counts as put down. Tighter than `rough`: a
    /// hand that holds it carefully is not rough, but it is not quiet.
    public var quiet = Limits(turn: 0.06, push: 0.04)
    /// Seconds without a rough reading before the phone counts as standing.
    public var calm = 2.0
    /// The same after a mere knock: rough for no longer than `knock`
    /// seconds, and the phone still points where it did. A full room bumps
    /// tables and stamps, most of all when it laughs.
    public var calmAfterKnock = 0.6
    public var knock = 0.3
    public var nudged = 0.5
    /// Turned this many degrees or more: a new place. Seats break at two
    /// to three degrees of turn at full zoom.
    public var turned = 3.0
    /// Moved this long with at least `swing` of turning: carried to a new
    /// place even if it ends up pointing the same way.
    public var carried = 5.0
    public var swing = 0.5

    public private(set) var moving = false
    /// How crooked the phone sits, degrees clockwise seen from behind it.
    /// Nil until known, or when the phone lies flat.
    public private(set) var tilt: Double?
    public private(set) var samples = 0
    /// The fastest turn in the last movement.
    public private(set) var swung = 0.0

    private var last = 0.0
    private var unquietAt = 0.0
    private var began = 0.0
    private var roughAt = 0.0
    private var from = Facing()
    private var recent: [(time: Double, facing: Facing)] = []
    private var peakTurn = 0.0
    private var peakPush = 0.0

    public init() {}

    /// Seconds the phone has been quiet for.
    public var still: Double { samples == 0 ? 0 : last - unquietAt }

    /// The strongest turn and push since the last call: what the room's
    /// shaking looks like, for setting the lines.
    public mutating func takePeaks() -> (turn: Double, push: Double) {
        defer { peakTurn = 0; peakPush = 0 }
        return (peakTurn, peakPush)
    }

    public mutating func feed(_ s: MotionSample) -> Event? {
        if samples == 0 { unquietAt = s.time }
        samples += 1
        last = s.time
        if s.turn > quiet.turn || s.push > quiet.push { unquietAt = s.time }
        peakTurn = max(peakTurn, s.turn)
        peakPush = max(peakPush, s.push)
        let isRough = s.turn > rough.turn || s.push > rough.push
        let level = Level.tilt(gx: s.gx, gy: s.gy, gz: s.gz)

        if !moving {
            if isRough {
                moving = true
                began = s.time
                roughAt = s.time
                swung = s.turn
                // Where it pointed a moment before the knock, not during it.
                from = recent.first?.facing ?? s.facing
                return .moved
            }
            recent.append((s.time, s.facing))
            while let first = recent.first, first.time < s.time - 1.5 { recent.removeFirst() }
            if let level { tilt = tilt.map { $0 + (level - $0) * 0.1 } ?? level }
            return nil
        }

        swung = max(swung, s.turn)
        if isRough {
            roughAt = s.time
            return nil
        }
        let degrees = from.degrees(to: s.facing)
        let seconds = roughAt - began
        let short = seconds <= knock && degrees < nudged
        guard s.time - roughAt >= (short ? calmAfterKnock : calm) else { return nil }
        moving = false
        recent = [(s.time, s.facing)]
        tilt = level
        return .settled(newPlace: degrees >= turned || (seconds >= carried && swung >= swing),
                        degrees: degrees, seconds: seconds)
    }
}

/// Straightens a photo from a phone that does not stand level.
public enum Level {
    /// Less than this is not worth a resample, more is taken as meant.
    public static let least = 0.3
    public static let most = 8.0

    /// How far the phone is turned about the lens, in degrees clockwise seen
    /// from behind it, measured from the nearest of upright and its two
    /// sides. Nil when the phone lies nearly flat and gravity cannot say.
    public static func tilt(gx: Double, gy: Double, gz: Double) -> Double? {
        guard abs(gz) < 0.85, gx != 0 || gy != 0 else { return nil }
        let angle = atan2(gx, -gy) * 180 / .pi
        return angle - (angle / 90).rounded() * 90
    }

    /// The tilt to take out of a photo: 0 when there is none worth it.
    public static func fix(_ tilt: Double?) -> Double {
        guard let tilt, abs(tilt) >= least, abs(tilt) <= most else { return 0 }
        return tilt
    }

    /// How much of the photo is left, per side, once it is turned by
    /// `degrees` and cut back to a rectangle of the same shape.
    public static func scale(width: Double, height: Double, degrees: Double) -> Double {
        let a = abs(degrees) * .pi / 180
        guard width > 0, height > 0 else { return 1 }
        return min(width / (width * cos(a) + height * sin(a)), height / (width * sin(a) + height * cos(a)))
    }

    /// Where the faces are in the straightened photo. Boxes are 0 to 1, top
    /// left origin, as in `FaceBox`.
    public static func straighten(_ faces: [FaceBox], degrees: Double, width: Double, height: Double) -> [FaceBox] {
        guard degrees != 0, width > 0, height > 0 else { return faces }
        let s = scale(width: width, height: height, degrees: degrees)
        // The picture turns clockwise on the screen: with y up that is a
        // negative angle.
        let a = -degrees * .pi / 180
        return faces.map { face in
            let dx = (face.x + face.w / 2 - 0.5) * width, dy = (0.5 - face.y - face.h / 2) * height
            let cx = 0.5 + (dx * cos(a) - dy * sin(a)) / (s * width)
            let cy = 0.5 - (dx * sin(a) + dy * cos(a)) / (s * height)
            let w = face.w / s, h = face.h / s
            return FaceBox(x: cx - w / 2, y: cy - h / 2, w: w, h: h, worth: face.worth)
        }
    }
}

/// Numbers the places the phone has stood in during one show.
public enum Position {
    /// The first free number after the ones a show's photos use.
    public static func next(after photos: [PhotoRecord]) -> Int {
        (photos.compactMap(\.position).max() ?? 0) + 1
    }
}
