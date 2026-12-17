import CoreGraphics
import Foundation

/// Tells people apart by where they sit. The phone stands still all show, so
/// a face that turns up in the same spot is the same person. There is no face
/// recognition in this: only position and size.
public struct Seats: Sendable {
    struct Seat: Sendable {
        var x, y, size: Double
    }

    /// A face belongs to a seat when its centre is within this many face
    /// heights of it. Neighbours sit two to three face heights apart.
    public var reach: Double
    private var seats: [Seat] = []

    /// Seat numbers start here. A show that is carried on after a stop
    /// starts above the numbers of its earlier photos: the phone may have
    /// been moved, so old seats are not trusted and must not be mixed up.
    public let first: Int

    public init(reach: Double = 0.9, first: Int = 0) { self.reach = reach; self.first = first }

    public var count: Int { seats.count }

    /// The first free seat number after the ones the photos of a show use.
    public static func next(after photos: [PhotoRecord]) -> Int {
        (photos.flatMap { $0.stars ?? [] }.max() ?? -1) + 1
    }

    /// Seat numbers for the faces of one photo, in the order given. Boxes are
    /// 0 to 1 in the photo; `zoom` is the camera's zoom when it was taken, so
    /// seats survive a change of zoom.
    public mutating func place(_ boxes: [CGRect], zoom: Double) -> [Int] {
        let z = max(zoom, 0.1)
        let faces = boxes.map { box in
            Seat(x: 0.5 + (Double(box.midX) - 0.5) / z, y: 0.5 + (Double(box.midY) - 0.5) / z, size: Double(box.height) / z)
        }
        // Nearest pairs first, each face and each seat used once.
        var pairs: [(face: Int, seat: Int, gap: Double)] = []
        for (f, face) in faces.enumerated() {
            for (s, seat) in seats.enumerated() {
                let size = (face.size + seat.size) / 2
                guard size > 0, face.size / seat.size > 0.5, face.size / seat.size < 2 else { continue }
                let gap = hypot(face.x - seat.x, face.y - seat.y) / size
                if gap <= reach { pairs.append((f, s, gap)) }
            }
        }
        pairs.sort { $0.gap < $1.gap }
        var result = [Int](repeating: -1, count: faces.count)
        var taken = Set<Int>()
        for pair in pairs where result[pair.face] < 0 && !taken.contains(pair.seat) {
            result[pair.face] = pair.seat
            taken.insert(pair.seat)
            // People shift in their chairs: follow them slowly.
            let face = faces[pair.face]
            seats[pair.seat].x += (face.x - seats[pair.seat].x) * 0.3
            seats[pair.seat].y += (face.y - seats[pair.seat].y) * 0.3
            seats[pair.seat].size += (face.size - seats[pair.seat].size) * 0.3
        }
        for f in faces.indices where result[f] < 0 {
            seats.append(faces[f])
            result[f] = seats.count - 1
        }
        return result.map { $0 + first }
    }
}

/// Keeps a show's photos from being all of the same few people.
public enum Variety {
    /// What the second photo of one laugh is worth beside the first, when
    /// the show has to let photos go.
    public static let again = 0.5

    /// How fast a face fades each time it leads another kept photo.
    public static let fade = 0.35
    /// A face never fades below this, so a room with one good table still
    /// gets photos.
    public static let least = 0.4

    /// 1 for a face that has not led a kept photo yet, less each time it has.
    public static func fresh(_ seat: Int, counts: [Int: Int]) -> Double {
        max(least, 1 / (1 + fade * Double(counts[seat] ?? 0)))
    }

    /// How many kept photos each seat leads.
    public static func counts(_ photos: [PhotoRecord]) -> [Int: Int] {
        var counts: [Int: Int] = [:]
        for photo in photos { for seat in photo.stars ?? [] { counts[seat, default: 0] += 1 } }
        return counts
    }

    /// What each photo is worth to the set. A person's best photo counts in
    /// full, their second best less, and so on, so weeding takes the fifth
    /// photo of one table before the only photo of another.
    public static func values(_ photos: [PhotoRecord]) -> [String: Double] {
        var values: [String: Double] = [:]
        var byLead: [Int: [PhotoRecord]] = [:]
        for photo in photos {
            if let lead = photo.stars?.first { byLead[lead, default: []].append(photo) } else { values[photo.id] = photo.score }
        }
        for group in byLead.values {
            let ranked = group.sorted { $0.score == $1.score ? $0.taken < $1.taken : $0.score > $1.score }
            for (i, photo) in ranked.enumerated() { values[photo.id] = photo.score / (1 + fade * Double(i)) }
        }
        // Two photos of one laugh show nearly the same moment.
        var best: [String: PhotoRecord] = [:]
        func laugh(_ p: PhotoRecord) -> String { "\(p.position ?? 0)/\(p.laugh)" }
        for photo in photos where photo.laugh > 0 {
            if let other = best[laugh(photo)], (values[other.id] ?? 0) >= (values[photo.id] ?? 0) { continue }
            best[laugh(photo)] = photo
        }
        for photo in photos where photo.laugh > 0 && best[laugh(photo)]?.id != photo.id { values[photo.id]? *= again }
        return values
    }
}
