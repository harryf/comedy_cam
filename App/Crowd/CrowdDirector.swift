import Foundation

/// Crowd mode: the camera faces the audience. Zooms to fit the faces it
/// finds, scores laughing faces, prefers two or more laughing together, and
/// tells people apart by seat so one table does not fill the show.
@MainActor
final class CrowdDirector: Director {
    let mode = Mode.crowd
    let ready = true
    let shutter: Int32 = 60
    var zoom = 1.0
    var stage = Stage.middle
    var onStage: Act?
    private var seats = Seats()
    var lines: [String: Any] { ["frame_seconds": 12, "score_side": 1800] }

    var people: Int { seats.count }

    func reset(after photos: [PhotoRecord]) {
        seats = Seats(first: Seats.next(after: photos))
    }

    // The crowd sits still: nothing to follow between laughs.
    func watch(with camera: Camera, tell: @escaping @MainActor (Sight) -> Void) {}
    func unwatch(_ camera: Camera) {}

    func frame(with camera: Camera) async -> (zoom: Double, faces: Int) {
        let faces = await camera.watchFaces(seconds: 12)
        return ((Framing.zoom(for: faces) * 10).rounded() / 10, faces.count)
    }

    func judge(_ photo: Data) async -> Keeper {
        let shot = await Self.score([photo]).first ?? ScoredShot(faces: [])
        return keeper(0, shot, stars: nil, worths: shot.faces.map(\.worth))
    }

    let photoWidth: Int32 = 4032
    /// The crowd sits in the dark: the camera's fuller processing stays.
    let quickBursts = false

    func choose(from photos: [Data], have: [PhotoRecord], keep: Int, cue: Cue) async -> Verdict {
        let shots = await Self.score(photos)
        // Who is who, by seat.
        let places = shots.map { seats.place($0.faces.map(\.box), zoom: zoom) }
        let picks = BurstPicker(keep: keep).pick(shots, seats: places, counts: Variety.counts(have))
        return Verdict(scores: shots.map(\.score),
                       picks: picks.map { keeper($0.index, shots[$0.index], stars: $0.stars, worths: $0.worths) },
                       log: ["faces": shots.map(\.faces.count), "laughing": shots.map(\.laughing),
                             "stars": picks.map(\.stars)])
    }

    func weed(_ photos: [PhotoRecord], limit: Int) -> [String] { Budget.over(photos, limit: limit) }

    /// `worths`: each face's worth, faded for people the show has enough
    /// of; the crop follows these.
    private func keeper(_ index: Int, _ shot: ScoredShot, stars: [Int]?, worths: [Double]) -> Keeper {
        var boxes = shot.faces.map(FaceBox.init)
        for i in boxes.indices where i < worths.count { boxes[i].worth = worths[i] }
        return Keeper(index: index, score: shot.score, laughing: shot.laughing, faces: boxes, stars: stars)
    }

    /// Scores photos off the main thread.
    private static func score(_ photos: [Data]) async -> [ScoredShot] {
        await Task.detached(priority: .utility) {
            photos.map { data -> ScoredShot in
                guard let image = Shot.small(data, side: 1800) else { return ScoredShot(faces: []) }
                return (try? FaceScorer.score(image)) ?? ScoredShot(faces: [])
            }
        }.value
    }
}
