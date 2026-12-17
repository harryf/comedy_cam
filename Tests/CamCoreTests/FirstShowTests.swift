import CoreGraphics
import Foundation
import Testing
@testable import CamCore

/// What the first real show taught (15 December 2026). Names are made up.
@Suite struct EncoreTests {
    static let bo = Act(slot: "s1", name: "Bo Example", handle: "bo.example")
    static let ann = Act(slot: "s2", name: "Ann Sample")

    static func wear(_ bin: Int) -> Wear { var b = [Double](repeating: 0, count: 36); b[bin] = 1; return Wear(bins: b) }
    static let bos = wear(1), host = wear(2)

    private var encore: Encore {
        var encore = Encore()
        for t in 0..<180 { _ = encore.who(on: Self.bo, off: nil, wear: Self.bos, time: Double(t) / 3) }
        return encore
    }
    /// Looks at somebody from `from` to `to` seconds after the set; what was said last.
    private func look(_ encore: inout Encore, _ wear: Wear?, _ from: Double, _ to: Double) -> Act? {
        var said: Act?, t = from
        while t <= to { said = encore.who(on: nil, off: .init(act: Self.bo, ago: t), wear: wear, time: 60 + t); t += 1.0 / 3 }
        return said
    }

    @Test func theNameStaysWhileTheSamePersonStandsThere() {
        var e = encore
        #expect(e.who(on: nil, off: .init(act: Self.bo, ago: 0.1), wear: nil, time: 60.1) == Self.bo)
        #expect(look(&e, Self.bos, 1, 170) == Self.bo)
        #expect(look(&e, Self.bos, 181, 182) == .between)
        #expect(e.who(on: Self.ann, off: nil, wear: Self.bos, time: 250) == Self.ann)
    }

    @Test func theHostIsNotCalledByTheActsName() {
        var e = encore
        #expect(look(&e, Self.host, 0.3, 3) == .between)
        // The act steps back for a last word.
        #expect(look(&e, Self.bos, 4, 8) == Self.bo)
        #expect(look(&e, nil, 8.3, 13) == .between)
        // The host was there before the button was pressed.
        var late = encore
        for t in 0..<6 { _ = late.who(on: Self.bo, off: nil, wear: Self.host, time: 60 + Double(t) / 3) }
        #expect(late.who(on: nil, off: .init(act: Self.bo, ago: 0.1), wear: Self.host, time: 62.1) == .between)
    }

    @Test func withoutALinkOrLongAfterASetNobodyIsNamed() {
        var e = encore
        #expect(e.who(on: nil, off: nil, wear: Self.bos, time: 61) == nil)
        #expect(look(&e, Self.bos, 481, 482) == nil)
        // A set this phone never saw is not given to whoever stands there.
        var new = Encore()
        #expect(look(&new, Self.bos, 10, 12) == .between)
    }

    @Test func theLastSetToEndIsFoundAndACrowdPhotoTakesItsName() {
        let log = [SetEntry(act: Self.bo, startedAt: 0, endedAt: 100_000), SetEntry(act: Self.ann, startedAt: 160_000)]
        #expect(Onstage.off(log, at: 130_000) == Onstage.Off(act: Self.bo, ago: 30))
        #expect(Onstage.off(log, at: 50_000) == nil)
        #expect(Onstage.off(log, at: 170_000) == nil)
        // The end lies a moment ahead: still on now, over a second later.
        #expect(Onstage.who(log, at: 99_995) == Self.bo)
        #expect(Onstage.off(log, at: 100_995)?.act == Self.bo)
        func photos() -> [PhotoRecord] {
            [PhotoRecord(id: "a", laugh: 1, taken: Date(timeIntervalSince1970: 130), score: 1, laughing: 2, faces: [])]
        }
        var crowd = photos(), stage = photos()
        #expect(Onstage.fill(&crowd, log: log, offset: 0, echo: Onstage.echo) == 1)
        #expect(Onstage.fill(&stage, log: log, offset: 0) == 0)
    }
}

@Suite struct StageZoomTests {
    /// Runs the keeper over a body that stands where `at` says at 1x.
    private func run(_ seconds: Double, lens: Double? = nil, _ at: (Double) -> CGRect?) -> [(time: Double, zoom: Double)] {
        var keeper = StageZoom(), now = 1.0, t = 0.0
        var moves: [(time: Double, zoom: Double)] = []
        while t < seconds {
            let shown = at(t).map { CGRect(x: 0.5 + ($0.minX - 0.5) * now, y: 0.5 + ($0.minY - 0.5) * now, width: $0.width * now, height: $0.height * now)
                .intersection(CGRect(x: 0, y: 0, width: 1, height: 1)) }
            if let to = keeper.feed(time: t, box: shown, zoom: now, most: 8, lens: lens), to != now { now = to; moves.append((t, to)) }
            t += 1.0 / 3
        }
        return moves
    }
    private static func body(x: Double = 0.45, y: Double = 0.4) -> CGRect { CGRect(x: x, y: y, width: 0.1, height: 0.2) }

    @Test func somebodyStandingStillGetsOneZoom() {
        let moves = run(120) { _ in Self.body() }
        #expect(moves.count == 1)
        #expect(moves.first?.zoom == 3.1)
    }

    @Test func somebodyWalkingUpAndDownIsHeldNotChased() {
        // Two steps to each side and back every eight seconds.
        let moves = run(300) { t in Self.body(x: 0.45 + 0.13 * sin(t * 2 * .pi / 8)) }
        #expect(moves.count <= 3)
    }

    @Test func aBodyLeavingThePictureIsFollowedWithinTwoSeconds() {
        let moves = run(60) { t in Self.body(x: t < 30 ? 0.45 : 0.25) }
        let out = moves.first { $0.time >= 30 }
        #expect((out?.time ?? 99) < 32)
        #expect((out?.zoom ?? 99) < 3)
    }

    @Test func theLongLensComesForAVisitAndLeavesAgain() {
        let moves = run(130, lens: 4) { _ in Self.body(y: 0.42) }
        let visits = moves.filter { $0.zoom == 4 }
        #expect(visits.count == 2)
        let back = moves.first { $0.time > (visits.first?.time ?? 99) }
        #expect((back?.time ?? 99) - (visits.first?.time ?? 0) <= StageZoom.visit + 1)
        #expect((back?.zoom ?? 9) < 4)
    }

    @Test func noVisitWhenTheHeadIsTooFarFromTheMiddle() {
        #expect(!run(130, lens: 4) { _ in Self.body(y: 0.3) }.contains { $0.zoom == 4 })
        #expect(!run(130, lens: 4) { _ in Self.body(x: 0.3) }.contains { $0.zoom == 4 })
    }

    @Test func theLongLensIsReadFromThePhone() {
        #expect(Lenses(switches: [2, 8], crops: [4, 16], widest: true).long == 4)
        #expect(Lenses(switches: [2, 10], crops: [4], widest: true).long == 5)
        #expect(Lenses(switches: [2], crops: [], widest: true).long == nil)
        #expect(Lenses.plain.long == nil)
    }
}

@Suite struct FinishTests {
    @Test func aStageShowStartsWithAGentlerLook() {
        #expect(ShowRecord(id: "a", started: Date(), mode: .comedian).look.strength == 0.35)
        #expect(ShowRecord(id: "a", started: Date()).look.strength == 0.7)
    }

    @Test func theSecondPhotoOfALaughGoesFirst() {
        func photo(_ id: String, laugh: Int, _ score: Double, seat: Int) -> PhotoRecord {
            PhotoRecord(id: id, laugh: laugh, taken: Date(timeIntervalSince1970: Double(laugh)), score: score, laughing: 1, faces: [], stars: [seat])
        }
        let photos = [photo("a", laugh: 1, 0.9, seat: 1), photo("b", laugh: 1, 0.6, seat: 2), photo("c", laugh: 2, 0.4, seat: 3)]
        #expect(Budget.over(photos, limit: 2) == ["b"])
    }
}

@Suite struct KnockTests {
    private func settle(after knock: Double, turned: Double = 0) -> Double? {
        var steady = Steady(), t = 0.0
        let half = turned * .pi / 360
        while t < 10 {
            let rough = t >= 3 && t <= 3 + knock
            let facing = t >= 3 ? Facing(x: 0, y: 0, z: sin(half), w: cos(half)) : Facing()
            if case .settled = steady.feed(MotionSample(time: t, push: rough ? 0.2 : 0, facing: facing)) { return t - 3 - knock }
            t += 0.05
        }
        return nil
    }

    @Test func aKnockIsOverSoonerThanAMove() {
        #expect((settle(after: 0.1) ?? 9) < 0.8)
        #expect((settle(after: 1) ?? 0) > 1.9)
        #expect((settle(after: 0.1, turned: 2) ?? 0) > 1.9)
    }
}
