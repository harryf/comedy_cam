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
    private(set) var onStage: Act?
    /// The laugh after a set is still about that set.
    func heard(on: Act?, off: Onstage.Off?) { onStage = on ?? off.flatMap { $0.ago <= Onstage.echo ? $0.act : nil } }
    private var seats = Seats()
    /// Looks at the rows behind as well, and spreads the photos over the
    /// room. Off: the rule until 0.13, by the faces nearest the camera.
    private let around = UserDefaults.standard.object(forKey: "aroundRoom") as? Bool ?? true
    /// The phone's place now. Photos from another place show other seats.
    var position = 1
    var lines: [String: Any] { ["around_room": around, "room_fade": Room.fade, "room_tightest": Room.tightest, "frame_seconds": 12, "score_side": 1800, "timer_echo": Onstage.echo, "same_laugh": Variety.again] }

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
        guard around else { return await chooseInFront(from: photos, have: have, keep: keep) }
        let began = Date()
        let shots = await Self.everywhere(photos)
        let place = position
        let picks = Room.pick(shots, have: have.filter { ($0.position ?? 1) == place && !$0.byHand }.map(Room.Scene.init), keep: keep)
        // Counts the people seen so far, for the log.
        for shot in shots { _ = seats.place(shot.faces.map(\.box), zoom: zoom) }
        return Verdict(scores: shots.map { Room.groups($0).first?.score ?? 0 },
                       picks: picks.map { pick in
                           Keeper(index: pick.index, score: pick.group.score, laughing: pick.group.faces.count,
                                  faces: Room.boxes(pick.group, in: shots[pick.index]), frame: Frame(pick.group.cut))
                       },
                       log: ["faces": shots.map(\.faces.count), "laughing": shots.map(\.laughing),
                             "cuts": picks.map { [$0.group.cut.minX, $0.group.cut.minY, $0.group.cut.width].map { (Double($0) * 100).rounded() / 100 } },
                             "judge_ms": Int(Date().timeIntervalSince(began) * 1000)])
    }

    private func chooseInFront(from photos: [Data], have: [PhotoRecord], keep: Int) async -> Verdict {
        let shots = await Self.score(photos)
        // Who is who, by seat.
        let places = shots.map { seats.place($0.faces.map(\.box), zoom: zoom) }
        let picks = BurstPicker(keep: keep).pick(shots, seats: places, counts: Variety.counts(have))
        return Verdict(scores: shots.map(\.score),
                       picks: picks.map { keeper($0.index, shots[$0.index], stars: $0.stars, worths: $0.worths) },
                       log: ["faces": shots.map(\.faces.count), "laughing": shots.map(\.laughing),
                             "stars": picks.map(\.stars)])
    }

    func weed(_ photos: [PhotoRecord], limit: Int) -> [String] {
        around ? Budget.over(photos, limit: limit, worth: Room.values) : Budget.over(photos, limit: limit)
    }

    /// `worths`: each face's worth, faded for people the show has enough
    /// of; the crop follows these.
    private func keeper(_ index: Int, _ shot: ScoredShot, stars: [Int]?, worths: [Double]) -> Keeper {
        var boxes = shot.faces.map(FaceBox.init)
        for i in boxes.indices where i < worths.count { boxes[i].worth = worths[i] }
        return Keeper(index: index, score: shot.score, laughing: shot.laughing, faces: boxes, stars: stars)
    }

    /// Looks for faces in the whole room, off the main thread.
    static func everywhere(_ photos: [Data]) async -> [ScoredShot] {
        await Task.detached(priority: .utility) {
            photos.map { data -> ScoredShot in
                autoreleasepool {
                    guard let small = Shot.small(data, side: 1800) else { return ScoredShot(faces: []) }
                    guard let big = Shot.small(data, side: 4032), let shot = try? FaceScorer.everywhere(big, small: small) else {
                        return (try? FaceScorer.score(small)) ?? ScoredShot(faces: [])
                    }
                    return shot
                }
            }
        }.value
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
