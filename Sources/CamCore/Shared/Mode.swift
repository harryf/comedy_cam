import Foundation

/// What the camera is pointed at. Every mode shares the show itself (start,
/// pause, stop, the countdown, listening, motion, storage, looks, sharing)
/// and brings its own way to frame the picture and to choose the photos.
public enum Mode: String, Codable, CaseIterable, Sendable {
    /// The audience: laughing faces, two or more together.
    case crowd
    /// The comedian on stage.
    case comedian

    public var title: String {
        switch self {
        case .crowd: return "Crowd"
        case .comedian: return "Comedian"
        }
    }

    /// One line under the app's name.
    public var promise: String {
        switch self {
        case .crowd: return "Hears the laugh, takes the photo."
        case .comedian: return "Follows the comedian, takes the moment."
        }
    }

    /// How the phone stands, in a few words, on the welcome screen.
    public var place: String {
        switch self {
        case .crowd: return "On its side, by the stage"
        case .comedian: return "Upright, at the back"
        }
    }

    /// Where the phone goes, said before Start.
    public var hint: String {
        switch self {
        case .crowd: return "Phone on its side by the stage, facing the crowd. Then Start."
        case .comedian: return "Phone upright at the back of the room, facing the stage. Tap the stage in the picture, then Start."
        }
    }

    /// Keyword on every photo of the mode.
    public var subject: String {
        switch self {
        case .crowd: return "audience"
        case .comedian: return "comedian"
        }
    }

    /// How a photo's caption begins.
    public var captionLead: String {
        switch self {
        case .crowd: return "Audience at IN YOUR FACE Comedy"
        case .comedian: return "On stage at IN YOUR FACE Comedy"
        }
    }

    /// Added to a show's folder name, so two modes at one show do not share
    /// a folder. Crowd shows keep the plain name they always had.
    public var folderTail: String { self == .crowd ? "" : "_\(rawValue)" }

    /// Said while the camera looks for its subject.
    public var finding: String { self == .crowd ? "Finding the crowd" : "Finding the comedian" }

    /// The stage is marked with a tap before the show.
    public var aims: Bool { self == .comedian }

    /// The phone stands upright. Crowd photos are always on their side.
    public var upright: Bool { self == .comedian }

    /// Where this mode keeps a setting of its own.
    public func key(_ name: String) -> String { name + folderTail }

    /// A mode can be chosen once it has a director in the app.
    public var built: Bool { true }

    public static var built: [Mode] { allCases.filter(\.built) }

    /// The mode to run when `wanted` was asked for.
    public static func ready(_ wanted: Mode) -> Mode { wanted.built ? wanted : .crowd }
}
