import CoreGraphics
import Foundation

/// A face as kept in a show's index: where it is and what it is worth.
public struct FaceBox: Codable, Sendable, Equatable {
    public var x, y, w, h: Double
    public var worth: Double

    public init(x: Double, y: Double, w: Double, h: Double, worth: Double) {
        self.x = x; self.y = y; self.w = w; self.h = h; self.worth = worth
    }

    public init(_ face: ScoredFace) {
        self.init(x: face.box.minX, y: face.box.minY, w: face.box.width, h: face.box.height, worth: face.worth)
    }

    /// Box in the photo, 0 to 1, origin top left.
    public var rect: CGRect { CGRect(x: x, y: y, width: w, height: h) }
}

/// How a photo is finished after the show.
public struct Look: Codable, Sendable, Equatable {
    public enum Preset: String, Codable, CaseIterable, Sendable {
        case club, clean, mono, none

        public var title: String {
            switch self {
            case .club: return "Club"
            case .clean: return "Clean"
            case .mono: return "Black and white"
            case .none: return "Untouched"
            }
        }
    }

    public var preset: Preset
    /// 0 to 1: how much of the preset is applied.
    public var strength: Double
    /// Crop in on the laughing faces.
    public var crop: Bool
    /// Extra brightness in stops, on top of what the faces ask for.
    public var exposure: Double

    public init(preset: Preset = .club, strength: Double = 0.7, crop: Bool = true, exposure: Double = 0) {
        self.preset = preset
        self.strength = strength
        self.crop = crop
        self.exposure = exposure
    }

    /// What a new show starts with. A stage is lit warm already: the full
    /// Club look turned faces orange there (first real show, 15 Dec 2026).
    public static func usual(for mode: Mode) -> Look { Look(strength: mode == .comedian ? 0.35 : 0.7) }
}

/// One kept photo of a show.
public struct PhotoRecord: Codable, Identifiable, Sendable, Equatable {
    /// File name without extension.
    public var id: String
    /// Which laugh of the show, 0 for a photo taken by hand.
    public var laugh: Int
    public var taken: Date
    public var score: Double
    public var laughing: Int
    public var faces: [FaceBox]
    /// The show's look unless this photo has its own.
    public var look: Look?
    /// Seats of the people the photo is about, lead first. Nil in shows
    /// from before seats.
    public var stars: [Int]?
    /// Which place of the phone in this show, from 1. Nil in shows from
    /// before positions.
    public var position: Int?
    /// Which part of the evening, from 1: a new one after a long pause, so
    /// the second half has an allowance of its own. Nil before 0.14.
    public var part: Int?
    /// How crooked the phone stood, degrees clockwise seen from behind it.
    public var tilt: Double?
    /// Comedian mode: which performer of the show, from 1. Nil when nobody
    /// was told apart, and in crowd shows.
    public var who: Int?
    /// Comedian mode: a close or a wide picture.
    public var cut: Cut?
    /// Comedian mode: where the look cuts the photo.
    public var frame: Frame?
    /// What set the camera off. Nil in crowd shows, where it was a laugh
    /// or a hand.
    public var cue: Cue?
    /// Marked in the review as one worth posting. The lab learns from it.
    public var liked: Bool?
    /// Who was on stage, from the Stage Timer. Nil without the timer.
    public var act: Act?

    public init(id: String, laugh: Int, taken: Date, score: Double, laughing: Int, faces: [FaceBox],
                look: Look? = nil, stars: [Int]? = nil, position: Int? = nil, tilt: Double? = nil,
                who: Int? = nil, cut: Cut? = nil, frame: Frame? = nil, cue: Cue? = nil) {
        self.who = who; self.cut = cut; self.frame = frame; self.cue = cue
        self.id = id; self.laugh = laugh; self.taken = taken; self.score = score
        self.laughing = laughing; self.faces = faces; self.look = look; self.stars = stars
        self.position = position; self.tilt = tilt
    }

    public var byHand: Bool { laugh == 0 && (cue == nil || cue == .hand) }
}

/// A show's index, saved as show.json in the show's folder.
public struct ShowRecord: Codable, Identifiable, Sendable, Equatable {
    /// Folder name, like 2026-12-11_2000.
    public var id: String
    public var started: Date
    public var ended: Date?
    /// Venue or street, from the phone's location.
    public var place: String?
    public var latitude: Double?
    public var longitude: Double?
    public var look: Look
    public var photos: [PhotoRecord]
    public var laughs: Int
    /// Photo id to the Photos library id it was saved as.
    public var saved: [String: String]
    /// The show name, from the calendar event the recording fell into.
    public var title: String?
    /// When that event starts.
    public var showStart: Date?
    /// When the photos last left the phone through the share sheet.
    public var shared: Date?
    /// What the camera was pointed at. Nil in shows from before modes.
    public var mode: Mode?
    /// The show's public gallery on Google Drive, once it was sent there.
    public var drive: DriveCopy?

    public init(id: String, started: Date, mode: Mode = .crowd) {
        self.id = id; self.started = started; self.look = .usual(for: mode); self.photos = []
        self.laughs = 0; self.saved = [:]; self.mode = mode
    }

    /// The show's mode; shows from before modes were crowd shows.
    public var kind: Mode { mode ?? .crowd }

    /// Name of the show's album in Photos.
    public var albumTitle: String {
        let day = DateFormatter()
        if let title, !title.isEmpty {
            day.dateFormat = "yyyy-MM-dd HH:mm"
            return "\(day.string(from: showStart ?? started)) \(title)"
        }
        day.dateFormat = "yyyy-MM-dd"
        return [day.string(from: started), place].compactMap { $0 }.joined(separator: " ")
    }

    public func look(for photo: PhotoRecord) -> Look { photo.look ?? look }
}

/// Keeps a show inside its photo allowance.
public enum Budget {
    /// Crowd photos every act keeps at least, of a half's allowance.
    public static let each = 12

    /// Ids to delete so that at most `limit` photos stay: the ones worth
    /// least to the set first (see `Variety`), never a photo taken by hand.
    ///
    /// `worth` says what each photo is worth to the set. The allowance is
    /// for one part of the show (a half): only photos of the newest part go,
    /// so a loud second half does not push the first one out.
    ///
    /// `each`: an act with this many photos or fewer loses none while
    /// another has more. On 17 December 2026 one act of four had 30 of a
    /// half's crowd photos and another 7.
    public static func over(_ photos: [PhotoRecord], limit: Int, each: Int = 0,
                            worth: ([PhotoRecord]) -> [String: Double] = Variety.values) -> [String] {
        let part = photos.map { $0.part ?? 1 }.max() ?? 1
        let photos = photos.filter { ($0.part ?? 1) == part }
        var extra = photos.count - limit
        guard extra > 0 else { return [] }
        // One at a time: taking a photo away changes what the rest are worth.
        var left = photos
        var gone: [String] = []
        while extra > 0 {
            let values = worth(left)
            var may = left.filter { !$0.byHand }
            if each > 0 {
                var counts: [String: Int] = [:]
                for photo in left { if let key = photo.act?.key { counts[key, default: 0] += 1 } }
                let free = may.filter { photo in photo.act.map { (counts[$0.key] ?? 0) > each } ?? true }
                // Everybody at the least or under it: whoever has most gives.
                let most = counts.values.max() ?? 0
                let richest = may.filter { photo in photo.act.map { counts[$0.key] == most } ?? false }
                may = free.isEmpty ? (richest.isEmpty ? may : richest) : free
            }
            guard let weakest = may.min(by: {
                let a = values[$0.id] ?? $0.score, b = values[$1.id] ?? $1.score
                return a == b ? $0.taken < $1.taken : a < b
            }) else { break }
            gone.append(weakest.id)
            left.removeAll { $0.id == weakest.id }
            extra -= 1
        }
        return gone
    }
}

/// The halves of an evening, told by how long the camera rested.
public enum Part {
    /// A rest at least this long is a break. Shorter: somebody moved the
    /// phone or pressed Pause by mistake.
    public static let rest = 300.0

    /// The part a photo belongs to that is taken now. `rested`: seconds
    /// since the camera was last on in this show.
    public static func next(after photos: [PhotoRecord], rested: Double) -> Int {
        guard let last = photos.map({ $0.part ?? 1 }).max() else { return 1 }
        return rested >= rest ? last + 1 : last
    }
}
