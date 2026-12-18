import CoreImage
import Foundation
import Vision

/// Comedian mode: the camera faces the stage. It follows whoever stands at
/// the marked place, zooms until the body fills the picture, asks for
/// photos on an act-out and now and then in between, and keeps of every
/// performer the best close and the best wide pictures. Performers are
/// told apart by what they wear, inside one show only; with the Stage
/// Timer linked, by who the timer says is on stage.
@MainActor
final class ComedianDirector: Director {
    let mode = Mode.comedian
    /// Hands move fast in an act-out.
    let shutter: Int32 = 120
    var zoom = 1.0 { didSet { aim.set(stage, zoom); zoomed = now; acts.rebase() } }
    /// 12 megapixels. The camera offers 24, but only through deferred
    /// delivery, where the Photos library finishes the photo later: no use
    /// to a show that scores and keeps its photos itself.
    let photoWidth: Int32 = 4032
    /// An act-out is over in a second, and the stage is lit.
    let quickBursts = true
    var stage = Stage.middle { didSet { aim.set(stage, zoom) } }
    private(set) var ready = false
    /// With a name from the timer, the performer is whoever the timer
    /// says, and clothing only gates the cues.
    private(set) var onStage: Act? {
        didSet {
            guard onStage?.key != oldValue?.key else { return }
            neutral.forget()
            actSince = now
            if somebody { lastShot = min(lastShot, now - wait + Roster.first) }
        }
    }
    /// The name stays after the set while the same person stands there.
    private var encore = Encore()
    private var told: (on: Act?, off: Onstage.Off?, screen: String?, at: Double) = (nil, nil, nil, 0)

    /// A set was on since this Start: an end card is tonight's only then.
    /// The tablet can still show last night's.
    private var sawSet = false

    func heard(on: Act?, off: Onstage.Off?, screen: String?) {
        if on != nil { sawSet = true }
        told = (on, off, screen, now)
        settle()
    }

    /// Before the show and in the break the people at the stage are guests.
    /// A laughing room is believed over the tablet's card.
    func held(_ cue: Cue, laughs: Int) -> String? {
        Offstage.holds(screen: told.screen, named: onStage.map { !$0.isBetween } ?? false,
                       laugh: cue == .laugh, laughs: laughs) ? Offstage.why : nil
    }

    private func settle(_ wear: Wear? = nil) {
        var off = told.off
        off?.ago += now - told.at
        onStage = encore.who(on: told.on, off: off, wear: wear, time: now, over: sawSet && told.screen == "end")
    }

    /// Is anybody known to be the act right now? Between two sets nobody
    /// is: whoever walks about then is owed no pictures.
    private var somebody: Bool { onStage.map { !$0.isBetween } ?? (acts.current != nil) }

    private var acts = Acts()
    /// Numbers go to acts with their first kept photo.
    private var billing = Billing()
    /// When the zoom last moved. Clothing is not read while the picture settles.
    private var zoomed = -100.0
    private var gesture = GestureCue()
    private var faceCue = FaceCue()
    /// The current performer's face at rest, learned from the looks.
    private var neutral = Neutral()
    private var neutralOf: Int?
    private let aim = Aim()
    private var tell: (@MainActor (Sight) -> Void)?
    private weak var camera: Camera?
    private let began = Date()
    private var lastSeen = -100.0
    private var lastShot = 0.0
    private var pointed: (at: CGPoint, time: Double)?
    private var framing = StageZoom()

    /// A cut under this score is not kept. Low on purpose: it only stops
    /// pictures without a face, the allowance does the choosing.
    private let floor = 0.08

    var lines: [String: Any] {
        ["floor": floor, "keep_each": each, "steady_every": steadyEvery, "gesture_on": gesture.on, "gesture_off": gesture.off,
         "gesture_rest": gesture.rest, "acts_same": acts.same, "acts_other": acts.other, "acts_gap": acts.gap,
         "acts_window": acts.window, "acts_patience": acts.patience, "acts_glance": acts.glance, "acts_pause": acts.pause,
         "least_each": Roster.least, "eager_every": Roster.eager, "eager_for": Roster.eagerFor, "first_after": Roster.first, "face_on": faceCue.on, "face_off": faceCue.off,
         "face_rest": faceCue.rest, "face_memory": neutral.memory, "face_fewest": neutral.fewest, "photo_width": Int(photoWidth), "quick_bursts": quickBursts, "zoom_side": StageFraming.side,
         "zoom_over": StageFraming.over, "zoom_memory": StageZoom.memory, "zoom_rest": StageZoom.rest, "zoom_gain": StageZoom.gain,
         "close_visit": StageZoom.visit, "close_every": StageZoom.every, "close_lens": lenses.long ?? 0,
         "hold_no_show": true, "hold_lively": Offstage.lively, "hold_window": Offstage.window, "host_same": Encore.hostSame,
         "aim_aside": AimCheck.aside, "aim_off_level": AimCheck.offLevel, "encore": Encore.longest, "encore_same": Encore.same, "encore_pause": Encore.pause,
         "looks_per_second": 3, "zoom_pause": 1.5, "stage_x": stage.x, "stage_y": stage.y,
         "stage_marked": stage.marked]
    }

    private let lenses = Camera.lenses()
    private var each: Int { max(1, UserDefaults.standard.object(forKey: "keepEach") as? Int ?? 4) }
    private var steadyEvery: Double { Double(UserDefaults.standard.object(forKey: "steadyEvery") as? Int ?? 20) }
    /// The show's photos as last heard of, to know who is short of pictures.
    private var have: [PhotoRecord] = []
    /// Seconds between photos with nothing else happening: sooner while
    /// the person on stage is short of pictures.
    private var wait: Double {
        // Not for ever: somebody whose face is never seen would be shot
        // every few seconds all set long.
        somebody && now - actSince < Roster.eagerFor && Roster.short(have, who: who) ? Roster.eager : steadyEvery
    }
    private var actSince = 0.0

    var people: Int { billing.count }
    private var who: Int? {
        if let onStage { return billing.number(key: onStage.key) }
        return billing.number(of: acts.current)
    }
    private var now: Double { Date().timeIntervalSince(began) }

    func reset(after photos: [PhotoRecord]) {
        // The people seen so far tonight stay known; a show carried on
        // from an earlier Start counts on from its last performer.
        if acts.count == 0 { billing = Billing(before: photos.compactMap(\.who).max() ?? 0) }
        have = photos
        gesture = GestureCue()
        faceCue = FaceCue()
        neutral.forget()
        framing.forget()
    }

    func watch(with camera: Camera, tell: @escaping @MainActor (Sight) -> Void) {
        self.camera = camera
        self.tell = tell
        aim.set(stage, zoom)
        let aim = self.aim
        // Three looks a second at fifteen frames a second.
        camera.watch(every: 5) { [weak self] pixels, orientation in
            let mark = aim.get()
            let glimpse = StageEye.look(pixels, orientation, stage: mark.stage, zoom: mark.zoom)
            Task { @MainActor in self?.saw(glimpse) }
        }
    }

    func unwatch(_ camera: Camera) {
        camera.unwatch()
        tell = nil
        ready = false
    }

    private func saw(_ glimpse: Glimpse) {
        guard let tell else { return }
        let time = now
        var sight = Sight()
        var lively = 0.0
        // Somebody who more than fills the picture is walking up to the
        // phone: not the act, and no reason for a photo.
        // Through the long lens everybody fills the picture.
        let near = !framing.visiting && (glimpse.body.map(Stage.tooNear) ?? false)
        // Does the body in this look wear what the act wears? At a
        // hand-over or when somebody walks in it does not, at once, and
        // then neither the face nor the pose is the act's.
        let own = glimpse.wear.flatMap { acts.looksLike($0) }
        let theirs = !near && (own ?? 0) >= acts.glance
        if let body = glimpse.body {
            if near {
                acts.feed(time: time, wear: nil)
            } else {
                lastSeen = time
                if let wear = glimpse.wear, time - zoomed >= 1.5 { acts.feed(time: time, wear: wear) }
            }
            if acts.current != neutralOf {
                neutralOf = acts.current
                neutral.forget()
                // Somebody new: their first photo comes soon, not after a
                // whole wait. With the timer linked, the timer says who is new.
                if onStage == nil {
                    actSince = time
                    if acts.current != nil { lastShot = min(lastShot, time - wait + Roster.first) }
                }
            }
            // A face turned away measures wrong, so it neither teaches nor cues.
            if theirs, let mien = glimpse.mien, glimpse.turned < 0.5 {
                if let rest = neutral.rest { lively = mien.lively(against: rest) }
                neutral.feed(mien)
            }
            follow(body, time: time)
            sight.box = body
        } else {
            acts.feed(time: time, wear: nil)
        }
        ready = time - lastSeen < 1.5
        settle(near ? nil : glimpse.wear)
        // Both are fed on every look, so neither misses its own rest.
        let acted = theirs && gesture.feed(time: time, energy: glimpse.energy)
        let pulled = theirs && faceCue.feed(time: time, lively: lively)
        let held = !theirs && glimpse.body != nil && glimpse.energy >= gesture.on
        if acted {
            sight.cue = .gesture
        } else if pulled {
            sight.cue = .face
        } else if ready, wait > 0, time - lastShot >= wait {
            sight.cue = .steady
        }
        if sight.cue != nil { lastShot = time }
        // The body should fill the picture: say so when it is far off. A
        // close-up on the long lens comes once the wide pictures are safe.
        let closeUp = somebody && !acts.inDoubt && !Roster.short(have, who: who, cut: .wide)
        sight.fit = framing.feed(time: time, box: near ? nil : glimpse.body, zoom: zoom, most: lenses.reach,
                                 lens: closeUp ? lenses.long : nil)
        sight.aim = AimCheck.check(body: near ? nil : glimpse.body, zoom: zoom, mark: stage, most: lenses.reach).word
        sight.word = ready ? (onStage?.name ?? who.map { "Comedian \($0)" } ?? "On stage") : "Stage empty"
        sight.study = ["energy": (glimpse.energy * 100).rounded() / 100, "face": (lively * 100).rounded() / 100,
                       "near": near ? 1 : 0, "own": ((own ?? -1) * 100).rounded() / 100, "held": held ? 1 : 0, "fresh": acts.fresh ? 1 : 0, "visit": framing.visiting ? 1 : 0, "like": (acts.likeness * 100).rounded() / 100,
                       "act": Double(acts.current ?? 0), "acts": Double(acts.count)]
        tell(sight)
    }

    /// Focus and exposure go where the face is, so a bright spot on a dark
    /// stage does not burn it out.
    private func follow(_ body: CGRect, time: Double) {
        let face = CGPoint(x: body.midX, y: body.minY + body.height * 0.12)
        if let pointed {
            let moved = hypot(face.x - pointed.at.x, face.y - pointed.at.y)
            if time - pointed.time < 1 || (moved < 0.04 && time - pointed.time < 6) { return }
        }
        guard let camera, (0...1).contains(face.x), (0...1).contains(face.y) else { return }
        pointed = (face, time)
        camera.pointAt(Turn.native(face, angle: camera.angle))
    }

    /// The zoom follows the body all through the show (see `saw`), so the
    /// start only waits a moment for a first look.
    func frame(with camera: Camera) async -> (zoom: Double, faces: Int) {
        try? await Task.sleep(for: .seconds(3))
        return (zoom, ready ? 1 : 0)
    }

    func judge(_ photo: Data) async -> Keeper {
        let shot = await score([photo]).first ?? StageShot(body: nil, face: nil, width: 1, height: 1)
        let cut: Cut? = shot.body == nil && shot.face == nil ? nil : (shot.closeScore >= shot.wideScore ? .close : .wide)
        return keeper(0, shot, cut, cue: .hand)
    }

    func choose(from photos: [Data], have: [PhotoRecord], keep: Int, cue: Cue) async -> Verdict {
        lastShot = now
        self.have = have
        let shots = await score(photos)
        // At a hand-over the photos belong to whoever it turns out to be.
        var doubted = 0
        while onStage == nil, acts.inDoubt, doubted < 14 {
            try? await Task.sleep(for: .milliseconds(300))
            doubted += 1
        }
        let person = who
        // The cut this performer has fewer of goes first.
        func has(_ cut: Cut) -> Int { have.filter { $0.who == person && $0.cut == cut }.count }
        let order = Cut.allCases.sorted { has($0) < has($1) }
        var picks: [Keeper] = []
        var needed = false
        for cut in order {
            let free = shots.indices.filter { i in !picks.contains { $0.index == i } }
            // Short of this cut, anything with the person in it is kept.
            let short = somebody && Roster.short(have, who: person, cut: cut)
            guard let best = free.max(by: { shots[$0].score(cut) < shots[$1].score(cut) }),
                  shots[best].score(cut) >= (short ? 0.001 : floor) else { continue }
            picks.append(keeper(best, shots[best], cut, cue: cue))
            needed = needed || short
        }
        // The photos just kept count at once, before the show says so.
        self.have = have + picks.map { PhotoRecord(id: "", laugh: 0, taken: Date(), score: $0.score, laughing: 0, faces: [], who: $0.who, cut: $0.cut) }
        func two(_ x: Double) -> Double { (x * 100).rounded() / 100 }
        return Verdict(scores: shots.map { max($0.closeScore, $0.wideScore) }, picks: picks,
                       log: ["cue": cue.rawValue, "who": picks.first?.who ?? person ?? 0, "like": two(acts.likeness),
                             "act": acts.current ?? 0, "acts": acts.count, "slot": onStage?.slot ?? "",
                             "close": shots.map { two($0.closeScore) }, "wide": shots.map { two($0.wideScore) },
                             "energy": shots.map { two($0.energy) }, "face": shots.map { two($0.faceQuality) },
                             "lively": shots.map { two($0.lively) }, "own_rest": neutral.rest != nil, "doubt_ms": doubted * 300,
                             "shut": shots.map { $0.eyesShut ? 1 : 0 },
                             "photo": [shots.first?.width ?? 0, shots.first?.height ?? 0],
                             "close_px": shots.map { Int($0.closePixels) }, "cuts": picks.map { $0.cut?.rawValue ?? "" },
                             "short": needed])
    }

    func weed(_ photos: [PhotoRecord], limit: Int) -> [String] {
        Roster.over(photos, each: each, limit: limit)
    }

    private func keeper(_ index: Int, _ shot: StageShot, _ cut: Cut?, cue: Cue) -> Keeper {
        // A kept photo is what earns a performer their number.
        let person = cut == nil ? who : (onStage.map { billing.bill(key: $0.key) } ?? billing.bill(acts.current))
        var keeper = Keeper(index: index, score: cut.map { shot.score($0) } ?? 0, who: person, cut: cut, cue: cue,
                            prefix: Roster.label(person), suffix: cut?.rawValue)
        if let face = shot.face {
            keeper.faces = [FaceBox(x: face.minX, y: face.minY, w: face.width, h: face.height, worth: 1)]
        }
        if let cut, let frame = shot.frame(cut) { keeper.frame = Frame(frame) }
        return keeper
    }

    /// Measures photos off the main thread.
    private func score(_ photos: [Data]) async -> [StageShot] {
        let stage = self.stage, zoom = self.zoom, rest = acts.inDoubt ? nil : neutral.rest
        return await Task.detached(priority: .utility) {
            photos.map { data -> StageShot in
                let size = Shot.size(data)
                let blank = StageShot(body: nil, face: nil, width: size?.width ?? 1, height: size?.height ?? 1)
                guard let image = Shot.small(data, side: 2000) else { return blank }
                return (try? StageScorer.score(image, mark: stage, zoom: zoom, width: size?.width, height: size?.height,
                                               neutral: rest)) ?? blank
            }
        }.value
    }
}

/// The mark and the zoom, read from the camera's own thread.
private final class Aim: @unchecked Sendable {
    private let lock = NSLock()
    private var stage = Stage.middle
    private var zoom = 1.0

    func set(_ stage: Stage, _ zoom: Double) {
        lock.lock(); self.stage = stage; self.zoom = zoom; lock.unlock()
    }

    func get() -> (stage: Stage, zoom: Double) {
        lock.lock(); defer { lock.unlock() }
        return (stage, zoom)
    }
}

/// One look at the stage.
struct Glimpse: Sendable {
    /// The performer in the upright picture, 0 to 1, origin top left.
    var body: CGRect?
    var energy = 0.0
    var wear: Wear?
    /// The performer's face as measured, and how far it is turned away.
    var mien: Mien?
    var turned = 0.0
}

/// Looks at a frame of the live picture: is somebody at the mark, how much
/// is their body doing, what do they wear.
enum StageEye {
    static let context = CIContext(options: [.cacheIntermediates: false])

    static func look(_ pixels: CVPixelBuffer, _ orientation: CGImagePropertyOrientation, stage: Stage, zoom: Double) -> Glimpse {
        let humans = VNDetectHumanRectanglesRequest()
        humans.upperBodyOnly = false
        let poses = VNDetectHumanBodyPoseRequest()
        let faces = VNDetectFaceLandmarksRequest()
        try? VNImageRequestHandler(cvPixelBuffer: pixels, orientation: orientation).perform([humans, poses, faces])
        func flip(_ box: CGRect) -> CGRect { CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height) }
        let bodies = (humans.results ?? []).map { flip($0.boundingBox) }
        let seen = (faces.results ?? []).map { flip($0.boundingBox) }
        guard let index = stage.pick(bodies, faces: seen, at: zoom) else { return Glimpse() }
        let body = bodies[index]
        let w = Double(CVPixelBufferGetWidth(pixels)), h = Double(CVPixelBufferGetHeight(pixels))
        let sideways = orientation == .right || orientation == .left
        let aspect = sideways ? h / max(1, w) : w / max(1, h)
        let pose = StageScorer.pose(poses.results ?? [], in: body, aspect: aspect)
        let energy = pose?.energy ?? 0
        let wear = Wear.read(CIImage(cvPixelBuffer: pixels).oriented(orientation), body: body, pose: pose, context: context)
        // The performer's own face: in the upper part of their body.
        let own = (faces.results ?? []).first { face in
            let box = flip(face.boundingBox)
            return body.insetBy(dx: -body.width * 0.15, dy: -body.height * 0.1).contains(CGPoint(x: box.midX, y: box.midY))
                && box.midY < body.minY + body.height * 0.5
        }
        return Glimpse(body: body, energy: energy, wear: wear, mien: own.flatMap(Mien.read),
                       turned: abs(Double(truncating: own?.yaw ?? 0)))
    }
}
