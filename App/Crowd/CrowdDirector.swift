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
    func heard(on: Act?, off: Onstage.Off?, screen: String?) { onStage = on ?? off.flatMap { $0.ago <= Onstage.echo ? $0.act : nil } }
    /// The crowd is worth a photo whenever it laughs.
    func held(_ cue: Cue, laughs: Int) -> String? { nil }
    private var seats = Seats()
    /// What the picture usually looks like, to tell an arm in front of it.
    private var blockage = Blockage()
    /// Looks at the rows behind as well, and spreads the photos over the
    /// room. Off: the rule until 0.13, by the faces nearest the camera.
    private let around = UserDefaults.standard.object(forKey: "aroundRoom") as? Bool ?? true
    /// The phone's place now. Photos from another place show other seats.
    var position = 1
    var lines: [String: Any] { ["around_room": around, "room_fade": Room.fade, "room_tightest": Room.tightest, "frame_seconds": 12, "score_side": 1800, "timer_echo": Onstage.echo, "same_laugh": Variety.again, "blocked_little": Blockage.little, "blocked_much": Blockage.much, "alone": Room.alone, "each_act": Budget.each,
                                    "blocked_flat": Double(Blockage.flat), "blocked_busy": Double(Blockage.busy), "blocked_patch": Blockage.patch,
                                    "blocked_fewest": Blockage.fewest, "blocked_memory": Blockage.memory] }

    var people: Int { seats.count }

    func reset(after photos: [PhotoRecord]) {
        seats = Seats(first: Seats.next(after: photos))
        blockage.forget()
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
        let looked = await Self.everywhere(photos)
        let shots = looked.map(\.shot)
        let place = position
        let usual = blockage
        var blocked: [Int: Double] = [:]
        let picks = Room.pick(shots, have: have.filter { ($0.position ?? 1) == place && !$0.byHand }.map(Room.Scene.init), keep: keep) { index, cut in
            guard let grid = looked[index].grid else { return 1 }
            return Blockage.worth(usual.share(grid, in: cut))
        }
        for pick in picks { blocked[pick.index] = looked[pick.index].grid.map { usual.share($0, in: pick.group.cut) } ?? 0 }
        // The burst teaches what is usual by its middle photo.
        if let grid = looked[looked.count / 2].grid { blockage.learn(grid) }
        // Counts the people seen so far, for the log.
        for shot in shots { _ = seats.place(shot.faces.map(\.box), zoom: zoom) }
        return Verdict(scores: shots.map { Room.groups($0).first?.score ?? 0 },
                       picks: picks.map { pick in
                           Keeper(index: pick.index, score: pick.group.score, laughing: pick.group.faces.count,
                                  faces: Room.boxes(pick.group, in: shots[pick.index]), frame: Frame(pick.group.cut))
                       },
                       log: ["faces": shots.map(\.faces.count), "laughing": shots.map(\.laughing),
                             "cuts": picks.map { [$0.group.cut.minX, $0.group.cut.minY, $0.group.cut.width].map { (Double($0) * 100).rounded() / 100 } },
                             "blocked": picks.map { ((blocked[$0.index] ?? 0) * 1000).rounded() / 1000 },
                             // What each photo's best picture kept of its score, so a
                             // burst that lost everything to an arm says so.
                             "clear": looked.enumerated().map { index, one -> Double in
                                 guard let grid = one.grid, let cut = Room.groups(one.shot).first?.cut else { return 1 }
                                 return (Blockage.worth(usual.share(grid, in: cut)) * 100).rounded() / 100
                             },
                             "alone_out": shots.map { shot in Room.groups(shot).filter { $0.faces.count == 1 && $0.score >= 0.12 && $0.score < Room.alone }.count },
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
        around ? Budget.over(photos, limit: limit, each: Budget.each, worth: Room.values) : Budget.over(photos, limit: limit, each: Budget.each)
    }

    /// `worths`: each face's worth, faded for people the show has enough
    /// of; the crop follows these.
    private func keeper(_ index: Int, _ shot: ScoredShot, stars: [Int]?, worths: [Double]) -> Keeper {
        var boxes = shot.faces.map(FaceBox.init)
        for i in boxes.indices where i < worths.count { boxes[i].worth = worths[i] }
        return Keeper(index: index, score: shot.score, laughing: shot.laughing, faces: boxes, stars: stars)
    }

    /// Looks for faces in the whole room, off the main thread.
    static func everywhere(_ photos: [Data]) async -> [(shot: ScoredShot, grid: Blockage.Grid?)] {
        await Task.detached(priority: .utility) {
            photos.map { data -> (shot: ScoredShot, grid: Blockage.Grid?) in
                autoreleasepool {
                    guard let small = Shot.small(data, side: 1800) else { return (ScoredShot(faces: []), nil) }
                    let grid = Blockage.Grid(small)
                    guard let big = Shot.small(data, side: 4032), let shot = try? FaceScorer.everywhere(big, small: small) else {
                        return ((try? FaceScorer.score(small)) ?? ScoredShot(faces: []), grid)
                    }
                    return (shot, grid)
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
