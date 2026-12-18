import CoreGraphics
import Foundation

/// Something near the lens that is in the way: the performer's arm, a
/// body walking past, a hand on the mic stand. The phone stands still, so
/// every part of the picture has a usual brightness and a usual amount of
/// detail. What is near is out of focus: where the picture has changed and
/// gone flat, something is in front of it. A mic stand that is always
/// there is part of the usual picture and not counted.
///
/// Set on the Comedy Brew of 17 December 2026, where an arm or a body was
/// in a good many of the kept photos. By this rule 19 of the 150 had
/// something reaching in; the worst, an arm across the top, read 0.17. A
/// fist held up in the middle of the picture is not found: it touches no
/// edge, and people moving in their seats look the same to this.
public struct Blockage: Sendable {
    /// The picture as a grid: brightness and detail of each cell, 0 to 1.
    public struct Grid: Sendable, Equatable {
        public static let across = 32, down = 24
        public var light: [Float]
        public var detail: [Float]

        public init(light: [Float], detail: [Float]) { self.light = light; self.detail = detail }

        /// Reads an upright picture of any size.
        public init?(_ image: CGImage) {
            let cell = 8, w = Grid.across * cell, h = Grid.down * cell
            var pixels = [UInt8](repeating: 0, count: w * h)
            let drawn: Bool = pixels.withUnsafeMutableBytes { raw in
                guard let context = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                              space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
                context.interpolationQuality = .medium
                context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            guard drawn else { return nil }
            light = []; detail = []
            for row in 0..<Grid.down {
                for column in 0..<Grid.across {
                    var sum = 0, edges = 0
                    for y in 0..<cell {
                        for x in 0..<cell {
                            let px = column * cell + x, py = row * cell + y
                            let here = Int(pixels[py * w + px])
                            sum += here
                            if px + 1 < w { edges += abs(here - Int(pixels[py * w + px + 1])) }
                            if py + 1 < h { edges += abs(here - Int(pixels[(py + 1) * w + px])) }
                        }
                    }
                    light.append(Float(sum) / Float(cell * cell * 255))
                    detail.append(Float(edges) / Float(cell * cell * 2 * 255))
                }
            }
        }
    }

    /// Pictures remembered for what is usual, and how many it takes.
    public static let memory = 40
    public static let fewest = 6
    /// A cell this much brighter or darker than usual has changed: as a
    /// part of its usual brightness, and at least this much.
    public static let changed: Float = 0.45
    public static let changedLeast: Float = 0.08
    /// A cell with this part of its usual detail, or less, has gone flat.
    public static let flat: Float = 0.5
    /// Detail from which a cell usually shows something.
    public static let busy: Float = 0.02
    /// A cut with this much of it blocked is worth nothing; in between the
    /// score falls in a line. Under `little` it is not counted at all.
    public static let little = 0.01
    public static let much = 0.15

    private var seen: [Grid] = []
    private var usual: Grid?

    public init() {}

    /// The phone was moved: what was usual is not any more.
    public mutating func forget() { self = Blockage() }

    /// One picture of each burst teaches what is usual.
    public mutating func learn(_ grid: Grid) {
        seen.append(grid)
        if seen.count > Self.memory { seen.removeFirst(seen.count - Self.memory) }
        guard seen.count >= Self.fewest else { usual = nil; return }
        func middle(_ values: [Float]) -> Float { values.sorted()[values.count / 2] }
        let cells = Grid.across * Grid.down
        usual = Grid(light: (0..<cells).map { i in middle(seen.map { $0.light[i] }) },
                     detail: (0..<cells).map { i in middle(seen.map { $0.detail[i] }) })
    }

    /// Which cells have something in front of them. Empty until enough
    /// pictures were seen.
    public func cells(_ grid: Grid) -> [Bool] {
        guard let usual else { return [] }
        // The stage lights change: the whole picture brighter or darker is no change.
        let lit = grid.light.sorted()[grid.light.count / 2], wont = usual.light.sorted()[usual.light.count / 2]
        let gain = wont > 0.01 ? lit / wont : 1
        return grid.light.indices.map { i in
            let light = grid.light[i] / max(0.2, gain)
            let moved = abs(light - usual.light[i]) > max(Self.changedLeast, Self.changed * usual.light[i])
            // Where there is usually something to see, losing it is enough:
            // an arm can be as bright as the wall behind it.
            // Detail is a difference of brightness, so it dims with the lights.
            let detail = grid.detail[i] / max(0.2, gain)
            if usual.detail[i] >= Self.busy { return detail <= Self.flat * usual.detail[i] }
            return moved && detail <= Self.busy * 0.5
        }
    }

    /// A patch has to be this many cells to count (of 768).
    public static let patch = 10

    /// The cells of patches that reach in from a side or from the top: an
    /// arm or a body comes from outside the picture. People who move in
    /// their seats change cells in the middle of it, and those are left out.
    public static func reachingIn(_ cells: [Bool]) -> [Bool] {
        guard cells.count == Grid.across * Grid.down else { return [] }
        var out = [Bool](repeating: false, count: cells.count), seen = out
        for start in cells.indices where cells[start] && !seen[start] {
            var patch: [Int] = [], queue = [start], touches = false
            seen[start] = true
            while let cell = queue.popLast() {
                patch.append(cell)
                let row = cell / Grid.across, column = cell % Grid.across
                if row == 0 || column == 0 || column == Grid.across - 1 { touches = true }
                for (r, c) in [(row - 1, column), (row + 1, column), (row, column - 1), (row, column + 1)]
                where r >= 0 && r < Grid.down && c >= 0 && c < Grid.across {
                    let next = r * Grid.across + c
                    if cells[next], !seen[next] { seen[next] = true; queue.append(next) }
                }
            }
            if touches, patch.count >= Self.patch { for cell in patch { out[cell] = true } }
        }
        return out
    }

    /// The part of a cut that is blocked, 0 to 1. `cut`: 0 to 1, origin top left.
    public func share(_ grid: Grid, in cut: CGRect) -> Double {
        let blocked = Self.reachingIn(cells(grid))
        guard !blocked.isEmpty else { return 0 }
        var inside = 0, covered = 0
        for row in 0..<Grid.down {
            for column in 0..<Grid.across {
                let middle = CGPoint(x: (Double(column) + 0.5) / Double(Grid.across), y: (Double(row) + 0.5) / Double(Grid.down))
                guard cut.contains(middle) else { continue }
                inside += 1
                if blocked[row * Grid.across + column] { covered += 1 }
            }
        }
        return inside > 0 ? Double(covered) / Double(inside) : 0
    }

    /// What is left of a picture's score with this much of it blocked.
    public static func worth(_ share: Double) -> Double {
        share <= little ? 1 : max(0, 1 - (share - little) / (much - little))
    }
}
