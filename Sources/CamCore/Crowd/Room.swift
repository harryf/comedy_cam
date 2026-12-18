import CoreGraphics
import Foundation
import Vision

/// Looks for good pictures all over the room, not only among the people
/// nearest the camera. A photo holds several possible pictures: every
/// group that laughs together is one, with a cut of its own. The show then
/// spreads its photos over the parts of the room they show.
public enum Room {
    /// One picture inside a photo: who is in it, where to cut, its worth.
    public struct Group: Sendable, Equatable {
        /// Faces of the shot it is about, best first.
        public var faces: [Int]
        /// Where to cut, 0 to 1 in the photo, origin top left.
        public var cut: CGRect
        public var score: Double

        public init(faces: [Int], cut: CGRect, score: Double) {
            self.faces = faces; self.cut = cut; self.score = score
        }
    }

    public struct Pick: Sendable, Equatable {
        public var index: Int
        public var group: Group
    }

    /// The tightest cut. At 4,032 pixels it leaves about 1,200: enough for
    /// a post or a story, not for print.
    public static let tightest = 0.3
    /// Smallest face that can carry a picture, as a part of the height.
    static let least = 0.022
    /// How much a part of the room fades with each photo it already has.
    public static let fade = 1.0
    /// A picture of one face alone has to be worth this much. On 17
    /// December 2026 two of 150 kept photos showed knees: one "face" each,
    /// worth 0.2 and 0.3, while every real picture was worth 0.68 or more.
    public static let alone = 0.4
    /// Laughing faces from which the whole room is a picture too.
    static let full = 8

    /// Every picture the photo holds, best first.
    public static func groups(_ shot: ScoredShot) -> [Group] {
        let faces = shot.faces
        let laughing = faces.indices.filter { faces[$0].laugh >= FaceScorer.joinFrom && faces[$0].size >= least }
        var found: [Group] = []
        for lead in laughing {
            let box = faces[lead].box
            let side = min(1, max(tightest, faces[lead].size / 0.15))
            let near = CGRect(x: box.midX - side / 2, y: box.midY - side / 2, width: side, height: side)
            // A row laughing together: faces about as large as this one. A
            // head in front is in the picture but not what it is about.
            let row = laughing.filter {
                near.contains(CGPoint(x: faces[$0].box.midX, y: faces[$0].box.midY))
                    && faces[$0].size > faces[lead].size * 0.55 && faces[$0].size < faces[lead].size * 1.6
            }
            let cut = frame(row.map { faces[$0].box }, side: side)
            let inside = row.filter { cut.contains(CGPoint(x: faces[$0].box.midX, y: faces[$0].box.midY)) }
            guard !inside.isEmpty else { continue }
            found.append(judge(inside, in: faces, cut: cut))
        }
        if laughing.count >= full {
            // Judged as a room: how many laugh, and how clearly.
            let mean = laughing.map { faces[$0].laugh * (0.5 + 0.5 * faces[$0].quality) }.reduce(0, +) / Double(laughing.count)
            let many = min(1, Double(laughing.count) / 16)
            found.append(Group(faces: laughing.sorted { plain(faces[$0]) > plain(faces[$1]) },
                               cut: CGRect(x: 0, y: 0, width: 1, height: 1), score: mean * (0.5 + 0.9 * many)))
        }
        // The same group found from two of its faces counts once.
        var kept: [Group] = []
        for group in found.sorted(by: { $0.score > $1.score }) where !kept.contains(where: { same($0.cut, group.cut) > 0.6 }) {
            kept.append(group)
        }
        return kept
    }

    /// The cut round a row: the faces a little above the middle, as much of
    /// the rows in front left out as that allows.
    private static func frame(_ boxes: [CGRect], side: Double) -> CGRect {
        let left = boxes.map(\.minX).min()!, right = boxes.map(\.maxX).max()!
        let top = boxes.map(\.minY).min()!, bottom = boxes.map(\.maxY).max()!
        let size = min(1, max(side, (right - left) * 1.15, (bottom - top) * 1.7))
        return CGRect(x: min(1 - size, max(0, (left + right) / 2 - size / 2)),
                      y: min(1 - size, max(0, (top + bottom) / 2 - size * 0.45)), width: size, height: size)
    }

    /// A laugh without regard to how near the camera it is.
    static func plain(_ face: ScoredFace) -> Double { face.laugh * (0.5 + 0.5 * face.quality) }

    private static func judge(_ members: [Int], in faces: [ScoredFace], cut: CGRect) -> Group {
        func worth(_ i: Int) -> Double {
            // Size counts inside the cut: that is how it will be seen.
            let big = FaceScorer.ramp(faces[i].size / Double(cut.height), from: 0.05, to: 0.18)
            return plain(faces[i]) * (0.35 + 0.65 * big)
        }
        let ranked = members.sorted { worth($0) > worth($1) }
        var score = 0.0
        for (i, weight) in zip(ranked, ScoredShot.weights) { score += worth(i) * weight }
        score *= members.count >= 3 ? 1.3 : (members.count == 2 ? 1.15 : 1)
        let seen = faces.filter { cut.contains(CGPoint(x: $0.box.midX, y: $0.box.midY)) }.count
        score *= ScoredShot.crowd[min(seen, ScoredShot.crowd.count - 1)]
        // A tight cut has fewer pixels.
        score *= 0.8 + 0.2 * FaceScorer.ramp(Double(cut.width), from: tightest, to: 0.6)
        return Group(faces: ranked, cut: cut, score: score)
    }

    /// What a picture shows, as far as likeness goes: its cut and the three
    /// people seen largest in it, laughing or not. A picture of the whole
    /// room is about nobody.
    public struct Scene: Sendable {
        public var cut: CGRect
        public var leads: [CGRect]

        /// `faces`: everybody found in the photo.
        public init(cut: CGRect, faces: [CGRect]) {
            self.cut = cut
            leads = cut.width > 0.95 ? [] : Array(faces.filter { cut.contains(CGPoint(x: $0.midX, y: $0.midY)) }
                .sorted { $0.height > $1.height }.prefix(3))
        }

        public init(_ photo: PhotoRecord) {
            self.init(cut: photo.frame?.rect ?? CGRect(x: 0, y: 0, width: 1, height: 1), faces: photo.faces.map(\.rect))
        }

        /// 0 to 1: how many of the people seen largest are the same.
        func like(_ other: Scene) -> Double {
            // The whole room and a group in it are two different pictures.
            guard (cut.width > 0.95) == (other.cut.width > 0.95) else { return 0 }
            let place = Room.same(cut, other.cut)
            guard !leads.isEmpty, !other.leads.isEmpty else { return place }
            let met = leads.filter { mine in other.leads.contains { Room.seat(mine, $0) } }.count
            return max(place * 0.5, Double(met) / Double(min(leads.count, other.leads.count)))
        }
    }

    /// The same chair: the phone stands still, so a face in the same spot
    /// is the same person. No face recognition.
    static func seat(_ a: CGRect, _ b: CGRect) -> Bool {
        let size = (a.height + b.height) / 2
        guard size > 0, a.height / b.height > 0.5, a.height / b.height < 2 else { return false }
        return hypot(a.midX - b.midX, a.midY - b.midY) <= size * 1.1
    }

    /// How far two cuts show the same part of the room, 0 to 1.
    public static func same(_ a: CGRect, _ b: CGRect) -> Double {
        let both = a.intersection(b)
        guard !both.isNull, both.width > 0, both.height > 0 else { return 0 }
        let shared = both.width * both.height
        return Double(shared / (a.width * a.height + b.width * b.height - shared))
    }

    /// 1 for people and a part of the room with no photo yet, less with each.
    static func fresh(_ scene: Scene, have: [Scene]) -> Double {
        1 / (1 + fade * have.reduce(0) { $0 + scene.like($1) })
    }

    /// The photo's faces as kept with it. Only those the picture is about
    /// carry a worth, falling with their rank, so the look lights them.
    public static func boxes(_ group: Group, in shot: ScoredShot) -> [FaceBox] {
        shot.faces.enumerated().map { i, face in
            var box = FaceBox(face)
            box.worth = group.faces.firstIndex(of: i).map { group.score / Double($0 + 1) } ?? 0
            return box
        }
    }

    static func scene(_ group: Group, in shot: ScoredShot) -> Scene {
        Scene(cut: group.cut, faces: shot.faces.map(\.box))
    }

    /// The pictures of one burst worth keeping, at most one per photo and
    /// `keep` in all. `have`: the photos kept from this place so far.
    /// `clear`: what is left of a picture's worth when something stands in
    /// front of it (see `Blockage`), by photo and cut; 1 for nothing.
    public static func pick(_ shots: [ScoredShot], have: [Scene], keep: Int, floor: Double = 0.12,
                            clear: (Int, CGRect) -> Double = { _, _ in 1 }) -> [Pick] {
        var have = have
        var left = shots.enumerated().flatMap { i, shot in
            groups(shot).map { group -> Group in
                var group = group
                group.score *= clear(i, group.cut)
                return group
            }
            .filter { $0.score >= ($0.faces.count == 1 ? max(floor, alone) : floor) }
            .map { (pick: Pick(index: i, group: $0), scene: scene($0, in: shot)) }
        }
        var picks: [Pick] = []
        while picks.count < keep {
            let ranked = left.map { (one: $0, value: $0.pick.group.score * fresh($0.scene, have: have)) }
            guard let best = ranked.max(by: { $0.value < $1.value })?.one else { break }
            picks.append(best.pick)
            have.append(best.scene)
            // The same people a moment later are not a second picture.
            left.removeAll { $0.pick.index == best.pick.index || $0.scene.like(best.scene) > 0.5 }
        }
        return picks
    }

    /// What each photo is worth to the set: somebody's best photo in full,
    /// each further one of them or of that part of the room less.
    public static func values(_ photos: [PhotoRecord]) -> [String: Double] {
        var values: [String: Double] = [:]
        var better: [(scene: Scene, position: Int)] = []
        for photo in photos.sorted(by: { $0.score == $1.score ? $0.taken < $1.taken : $0.score > $1.score }) {
            let scene = Scene(photo), place = photo.position ?? 0
            values[photo.id] = photo.score * fresh(scene, have: better.filter { $0.position == place }.map(\.scene))
            better.append((scene, place))
        }
        return values
    }
}

extension FaceScorer {
    /// Faces from the whole room: one look at a smaller copy for those in
    /// front, and a look at full size, piece by piece, for the rows behind,
    /// whose faces vanish in the small copy. `small`: 1800 px or so.
    public static func everywhere(_ image: CGImage, small: CGImage) throws -> ScoredShot {
        var all = try score(small).faces
        let width = Double(image.width), height = Double(image.height)
        for top in tops {
            for left in lefts {
                let tile = CGRect(x: left * width, y: top * height, width: tileWidth * width, height: tileHeight * height).integral
                guard let piece = image.cropping(to: tile) else { continue }
                for var face in (try? score(piece))?.faces ?? [] {
                    // Cut by the edge of the piece: the next one has it whole.
                    if (face.box.minX < 0.005 && left > 0) || (face.box.maxX > 0.995 && left < lefts.last!)
                        || (face.box.minY < 0.005 && top > 0) || face.box.maxY > 0.995 { continue }
                    face.box = CGRect(x: (tile.minX + face.box.minX * tile.width) / width,
                                      y: (tile.minY + face.box.minY * tile.height) / height,
                                      width: face.box.width * tile.width / width, height: face.box.height * tile.height / height)
                    face.size = Double(face.box.height)
                    if let twin = all.firstIndex(where: { overlap($0.box, face.box) > 0.4 }) {
                        if face.quality > all[twin].quality { all[twin] = face }
                    } else {
                        all.append(face)
                    }
                }
            }
        }
        return ScoredShot(faces: all)
    }

    /// The far rows sit in the upper two thirds of a picture taken from the
    /// stage; in the lower third faces are near and large.
    static let tops = [0.02, 0.3], tileHeight = 0.35
    static let lefts = [0.0, 0.233, 0.467, 0.7], tileWidth = 0.3

    private static func overlap(_ a: CGRect, _ b: CGRect) -> Double {
        let both = a.intersection(b)
        guard !both.isNull else { return 0 }
        return Double(both.width * both.height / min(a.width * a.height, b.width * b.height))
    }
}
