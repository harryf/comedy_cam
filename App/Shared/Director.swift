import CoreGraphics
import Foundation
import ImageIO

/// The part of a show that differs by mode. `Show` runs the evening: the
/// buttons, the countdown, listening, motion, the battery and the shelf.
/// The director answers the questions that depend on what the camera looks
/// at: how far to zoom in, whether there is anything to photograph, which
/// photos of a burst are worth keeping and which the show can let go.
/// One per mode, in the mode's own folder under `App/`.
@MainActor
protocol Director: AnyObject {
    var mode: Mode { get }
    /// How many people the director tells apart so far, for the log.
    var people: Int { get }
    /// Is there something to photograph right now?
    var ready: Bool { get }
    /// The zoom the camera is at. The show keeps it up to date.
    var zoom: Double { get set }
    /// Who the photos taken now belong to, as far as the Stage Timer
    /// tells. Nil without the timer.
    var onStage: Act? { get }
    /// What the timer says: who is on, or the set that ended last. The
    /// show says it about once a second. Both nil without the timer.
    /// `screen`: what the tablet shows, nil without a live link.
    func heard(on: Act?, off: Onstage.Off?, screen: String?)
    /// Why no photo is wanted right now, whatever happens: nil when photos
    /// are wanted. It goes into the log with the cue that was passed over.
    func held(_ cue: Cue, laughs: Int) -> String?
    /// The place marked with a tap, for a mode that aims.
    var stage: Stage { get set }
    /// The slowest shutter allowed, as a part of a second (60 is 1/60 s).
    var shutter: Int32 { get }
    /// Should a burst ask the camera for speed before polish? Right on a
    /// lit stage where moments are short, wrong in a dark room.
    var quickBursts: Bool { get }
    /// The widest photo wanted, in pixels along the long side.
    var photoWidth: Int32 { get }
    /// The lines this mode decides by, for the first note of a show's log.
    var lines: [String: Any] { get }
    /// What was learned about the picture no longer holds: a new show, the
    /// end of a pause, or the phone in a new place. `photos` is what the
    /// show already has.
    func reset(after photos: [PhotoRecord])
    /// Camera on: a mode that follows its subject starts looking, and says
    /// through `tell` what it sees and when it wants a photo.
    func watch(with camera: Camera, tell: @escaping @MainActor (Sight) -> Void)
    func unwatch(_ camera: Camera)
    /// Looks through the camera for a while and says how far to zoom in.
    func frame(with camera: Camera) async -> (zoom: Double, faces: Int)
    /// Judges one photo taken by hand. It is kept whatever is on it.
    func judge(_ photo: Data) async -> Keeper
    /// Judges the photos of one burst and says which to keep, at most `keep`.
    /// `have` is what the show has kept so far, `cue` what set the burst off.
    func choose(from photos: [Data], have: [PhotoRecord], keep: Int, cue: Cue) async -> Verdict
    /// Ids of photos the show should let go, so it stays within `limit`.
    func weed(_ photos: [PhotoRecord], limit: Int) -> [String]
}

/// A photo to keep, with what the mode knows about it.
struct Keeper {
    /// Which photo of the burst.
    var index = 0
    var score = 0.0
    var laughing = 0
    var faces: [FaceBox] = []
    /// Crowd: seats of the faces the photo is about.
    var stars: [Int]?
    /// Comedian: which performer, which cut, and where the look cuts.
    var who: Int?
    var cut: Cut?
    var frame: Frame?
    var cue: Cue?
    /// Goes before the time in the file name.
    var prefix: String?
    /// Goes after it.
    var suffix: String?
}

/// A burst as judged: every shot's score, the ones to keep, and what the
/// mode wants written in the log.
struct Verdict {
    var scores: [Double]
    var picks: [Keeper]
    var log: [String: Any] = [:]
}

extension Verdict {
    /// The kept photos' scores, in the order of `picks`.
    var keptScores: [Double] { picks.map { ($0.score * 100).rounded() / 100 } }
}

/// What a mode that follows its subject sees, a few times a second.
struct Sight {
    /// The subject in the upright picture, 0 to 1, origin top left.
    var box: CGRect?
    /// For the status line, such as "Comedian 2" or "Stage empty".
    var word = ""
    /// The mode wants photos now.
    var cue: Cue?
    /// The mode wants this zoom, when the zoom is left to it.
    var fit: Double?
    /// How well the phone is pointed, for the screen before the show.
    var aim = ""
    /// What the mode measured in this look, for the show's notes.
    var study: [String: Double] = [:]
}

enum Directors {
    @MainActor static func make(_ mode: Mode) -> Director {
        switch mode {
        case .crowd: return CrowdDirector()
        case .comedian: return ComedianDirector()
        }
    }
}

enum Shot {
    /// A smaller copy of a photo with its rotation applied.
    nonisolated static func small(_ photo: Data, side: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(photo as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// A photo's size in pixels as it stands upright.
    nonisolated static func size(_ photo: Data) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithData(photo as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int else { return nil }
        let turned = ((props[kCGImagePropertyOrientation] as? Int) ?? 1) >= 5
        return turned ? (h, w) : (w, h)
    }
}
