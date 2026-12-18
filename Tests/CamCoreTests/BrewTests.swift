import CoreGraphics
import Foundation
import Testing
@testable import CamCore

/// What the Comedy Brew of 17 December 2026 taught: a small room, the stage
/// phone at the bar, both phones run by hand. Names are made up.
@Suite struct NoShowTests {
    @Test func beforeTheShowAndInTheBreakTheStageIsLeftAlone() {
        #expect(Offstage.holds(screen: "start", named: false))
        #expect(Offstage.holds(screen: "idle", named: true, laughs: 2))
        #expect(Offstage.holds(screen: "break", named: false))
        // The last act of the half is still talking, or the host is.
        #expect(!Offstage.holds(screen: "break", named: true))
        for screen in ["set", "link", "end"] { #expect(!Offstage.holds(screen: screen, named: false)) }
        // Without the tablet nothing is known, so nothing is held.
        #expect(!Offstage.holds(screen: nil, named: false))
    }

    /// Nobody pressed START, or the second half began on the break card.
    @Test func aLaughingRoomIsBelievedOverTheCard() {
        for screen in ["idle", "start", "break"] {
            // The photo a laugh asks for is taken.
            #expect(!Offstage.holds(screen: screen, named: false, laugh: true))
            // Three laughs in two minutes: the show is on, for every cue.
            #expect(!Offstage.holds(screen: screen, named: false, laughs: Offstage.lively))
            #expect(Offstage.holds(screen: screen, named: false, laughs: Offstage.lively - 1))
        }
    }

    /// The start card of the 17th: laughs at 31 and 161 s, 4 minutes of
    /// guests. The break card: laughs as listed, the host talking at first.
    @Test func theCardsOfThe17th() {
        func open(_ laughs: [Double], until end: Double) -> Double {
            stride(from: 0.0, to: end, by: 1).filter { t in
                !Offstage.holds(screen: "break", named: false, laughs: laughs.filter { $0 <= t && t - $0 <= Offstage.window }.count)
            }.reduce(0) { sum, _ in sum + 1 }
        }
        #expect(open([31, 161], until: 253) == 0)
        let pause = [20.0, 61, 83, 92, 99, 128, 146, 155, 170, 227, 495, 913, 945, 963, 1019, 1045, 1078, 1096, 1104, 1186, 1283, 1375, 1411, 1428, 1483, 1537]
        // Open while the host talked on, shut for the ten minutes of the break itself.
        #expect(open(pause.filter { $0 < 300 }, until: 300) > 150)
        #expect(open(pause, until: 900) - open(pause, until: 350) == 0)
    }
}

@Suite struct HostTests {
    static let host = Act(slot: "h1", name: "Cy Host", handle: "cy.host", role: "host")
    static let again = Act(slot: "h2", name: "Cy Host", handle: "cy.host", role: "host")
    static let bo = Act(slot: "s1", name: "Bo Example", handle: "bo.example")
    static func wear(_ bin: Int) -> Wear { var b = [Double](repeating: 0, count: 36); b[bin] = 1; return Wear(bins: b) }
    static let hosts = wear(2), bos = wear(1), guests = wear(5)

    /// The host opens for a minute, then Bo does a minute.
    private var evening: Encore {
        var e = Encore()
        for t in 0..<180 { _ = e.who(on: Self.host, off: nil, wear: Self.hosts, time: Double(t) / 3) }
        for t in 180..<360 { _ = e.who(on: Self.bo, off: nil, wear: Self.bos, time: Double(t) / 3) }
        return e
    }
    private func look(_ e: inout Encore, _ wear: Wear?, _ from: Double, _ to: Double, over: Bool = false) -> Act? {
        var said: Act?, t = from
        while t <= to { said = e.who(on: nil, off: .init(act: Self.bo, ago: t), wear: wear, time: 120 + t, over: over); t += 1.0 / 3 }
        return said
    }

    @Test func theHostBetweenTwoSetsGetsTheHostsName() {
        var e = evening
        #expect(look(&e, Self.hosts, 2, 6) == Self.host)
        // One performer for the allowance over all their spots.
        #expect(Self.host.key == Self.again.key)
        // Somebody else is nobody, and the act who stays is still the act.
        #expect(look(&e, Self.guests, 7, 12) == .between)
        #expect(look(&e, Self.bos, 13, 18) == Self.bo)
    }

    @Test func afterTheEndCardNobodyGetsANumber() {
        var e = evening
        // Ten minutes after the last set, as on the 17th.
        #expect(look(&e, Self.hosts, 600, 605, over: true) == Self.host)
        #expect(look(&e, Self.bos, 606, 612, over: true) == .between)
        #expect(look(&e, Self.guests, 613, 618, over: true) == .between)
        // Without the end card a timer left alone that long is out of use.
        #expect(look(&e, Self.guests, 619, 624) == nil)
    }

    /// Dark top against dark top: alike, but not the host for sure.
    @Test func aGuestInClothesLikeTheHostsIsNotTheHost() {
        var e = evening
        var bins = [Double](repeating: 0, count: 36)
        bins[2] = 0.75; bins[5] = 0.25
        let near = Wear(bins: bins)
        #expect(near.like(Self.hosts) >= Encore.same && near.like(Self.hosts) < Encore.hostSame)
        #expect(look(&e, near, 200, 206) == .between)
    }

    /// A host seen for two seconds only is not remembered.
    @Test func aHostSeenTooShortIsNotGuessed() {
        var e = Encore()
        for t in 0..<6 { _ = e.who(on: Self.host, off: nil, wear: Self.hosts, time: Double(t) / 3) }
        for t in 6..<186 { _ = e.who(on: Self.bo, off: nil, wear: Self.bos, time: Double(t) / 3) }
        var said: Act?
        for t in 0..<12 { said = e.who(on: nil, off: .init(act: Self.bo, ago: 200 + Double(t) / 3), wear: Self.hosts, time: 262 + Double(t) / 3) }
        #expect(said == .between)
    }

    @Test func aHostNeverSeenIsNotGuessed() {
        var e = Encore()
        for t in 0..<180 { _ = e.who(on: Self.bo, off: nil, wear: Self.bos, time: Double(t) / 3) }
        var said: Act?
        for t in 0..<12 { said = e.who(on: nil, off: .init(act: Self.bo, ago: 200 + Double(t) / 3), wear: Self.hosts, time: 260 + Double(t) / 3) }
        #expect(said == .between)
    }
}

@Suite struct StillLaughingTests {
    /// Seconds after the end card at which a laugh began on the crowd phone.
    static let after = [64.0, 83, 115, 143, 157, 192, 205, 237, 263, 269, 275, 281, 291, 303, 327, 345, 373, 423, 430, 462, 484, 516, 538, 553]

    private func stop(laughs: [Double], until end: Double) -> Double? {
        var pilot = Autopilot()
        _ = pilot.next(.run, doing: .idle, time: -1000)
        for second in stride(from: 0, through: end, by: 1) {
            let laughed = laughs.last { $0 <= second }
            if pilot.next(.over, doing: .running, time: second, laughed: laughed ?? -500) == .stop { return second }
        }
        return nil
    }

    @Test func theShowOfThe17thIsNotCutOffAtTheEndCard() {
        // The last laugh came 553 s after the card; Harry pressed Stop at 679.
        #expect(stop(laughs: Self.after, until: 1500) == 553 + Autopilot.overQuiet)
    }

    @Test func aQuietRoomStopsAsBefore() {
        #expect(stop(laughs: [], until: 1500) == Autopilot.overAfter)
        #expect(stop(laughs: [25], until: 1500) == 25 + Autopilot.overQuiet)
    }

    @Test func aRoomThatLaughsAllNightIsStoppedAllTheSame() {
        #expect(stop(laughs: Array(stride(from: 0.0, to: 5000, by: 40)), until: 5000) == Autopilot.overLongest)
    }

    /// The tablet is reset, loaded anew or packed away while the stop waits
    /// for the room: the stop still comes.
    @Test func theStopIsOwedWhateverTheTabletDoesNext() {
        for then in [Autopilot.Want.wait, nil] {
            var pilot = Autopilot()
            _ = pilot.next(.run, doing: .idle, time: -1000)
            var stopped: Double?
            for second in stride(from: 0.0, through: 1500, by: 1) where stopped == nil {
                let says: Autopilot.Want? = second < 200 ? .over : then
                if pilot.next(says, doing: .running, time: second, laughed: Self.after.last { $0 <= second } ?? -500) == .stop { stopped = second }
            }
            #expect(stopped == 553 + Autopilot.overQuiet)
        }
        // A new set after the end card takes the stop back.
        var pilot = Autopilot()
        _ = pilot.next(.run, doing: .idle, time: -1000)
        _ = pilot.next(.over, doing: .running, time: 0, laughed: -1)
        for second in stride(from: 10.0, through: 3000, by: 1) { #expect(pilot.next(.run, doing: .running, time: second, laughed: -500) == nil) }
    }

    @Test func puttingOffIsSaid() {
        var pilot = Autopilot()
        _ = pilot.next(.run, doing: .idle, time: -1000)
        _ = pilot.next(.over, doing: .running, time: 0, laughed: 0)
        #expect(pilot.putOff == nil)
        _ = pilot.next(.over, doing: .running, time: 130, laughed: 100)
        #expect(pilot.putOff == .over)
        #expect(pilot.next(.over, doing: .running, time: 260, laughed: 100) == .stop)
        #expect(pilot.putOff == nil)
    }

    @Test func theBreakWaitsForTheLastWordToo() {
        var pilot = Autopilot()
        _ = pilot.next(.run, doing: .idle, time: -1000)
        var paused: Double?
        // The break card of the 17th: laughs until 169 s after it.
        let laughs = [21.0, 83, 92, 100, 124, 146, 154, 169]
        for second in stride(from: 0.0, through: 900, by: 1) where paused == nil {
            if pilot.next(.rest, doing: .running, time: second, laughed: laughs.last { $0 <= second } ?? -500) == .pause { paused = second }
        }
        #expect(paused == 169 + Autopilot.restQuiet)
    }
}

@Suite struct AimTests {
    @Test func aStageOffToTheSideKeepsTheZoomShort() {
        // As on the 17th: the body from 0.42 to 0.63 down the picture, at 0.6 across.
        let aside = AimCheck.check(body: CGRect(x: 0.53, y: 0.42, width: 0.14, height: 0.21), zoom: 1, mark: nil, most: 8)
        #expect(aside.turn == .right)
        #expect((aside.reach ?? 9) < 2.6)
        let middle = AimCheck.check(body: CGRect(x: 0.43, y: 0.40, width: 0.14, height: 0.21), zoom: 1, mark: nil, most: 8)
        #expect(middle.turn == nil)
        #expect((middle.reach ?? 0) >= 2.9)
        #expect(middle.word.hasSuffix("Well aimed."))
    }

    @Test func theSameBodySeenThroughTheZoomSaysTheSame() {
        let at1 = AimCheck.check(body: CGRect(x: 0.53, y: 0.42, width: 0.14, height: 0.21), zoom: 1, mark: nil, most: 8)
        let at2 = AimCheck.check(body: CGRect(x: 0.56, y: 0.34, width: 0.28, height: 0.42), zoom: 2, mark: nil, most: 8)
        #expect(at1 == at2)
    }

    @Test func withNobodyThereTheMarkSays() {
        #expect(AimCheck.check(body: nil, zoom: 1, mark: Stage(x: 0.62, y: 0.4, zoom: 1), most: 8).turn == .right)
        #expect(AimCheck.check(body: nil, zoom: 1, mark: Stage(x: 0.38, y: 0.4, zoom: 1), most: 8).turn == .left)
        #expect(AimCheck.check(body: nil, zoom: 1, mark: Stage(x: 0.52, y: 0.4, zoom: 1), most: 8).word == "")
        #expect(AimCheck.check(body: nil, zoom: 1, mark: .middle, most: 8).word == "")
    }

    @Test func aStageTooHighOrTooLowIsSaid() {
        #expect(AimCheck.check(body: CGRect(x: 0.43, y: 0.1, width: 0.14, height: 0.2), zoom: 1, mark: nil, most: 8).turn == .up)
        #expect(AimCheck.check(body: CGRect(x: 0.43, y: 0.7, width: 0.14, height: 0.2), zoom: 1, mark: nil, most: 8).turn == .down)
    }
}

@Suite struct BlockageTests {
    /// A room with something to see everywhere but on the left wall.
    static func room(light: Float = 0.3) -> Blockage.Grid {
        let cells = Blockage.Grid.across * Blockage.Grid.down
        return Blockage.Grid(light: (0..<cells).map { $0 % Blockage.Grid.across < 4 ? 0.6 : light },
                             detail: (0..<cells).map { $0 % Blockage.Grid.across < 4 ? 0.005 : 0.06 })
    }
    /// The same with a flat patch over the given cells.
    static func covered(_ columns: Range<Int>, _ rows: Range<Int>, light: Float = 0.7) -> Blockage.Grid {
        var grid = room()
        for row in rows { for column in columns { grid.light[row * Blockage.Grid.across + column] = light; grid.detail[row * Blockage.Grid.across + column] = 0.004 } }
        return grid
    }
    static var learned: Blockage {
        var blockage = Blockage()
        for _ in 0..<8 { blockage.learn(room()) }
        return blockage
    }
    static let whole = CGRect(x: 0, y: 0, width: 1, height: 1)

    @Test func nothingIsSaidBeforeTheRoomIsKnown() {
        var blockage = Blockage()
        for _ in 0..<(Blockage.fewest - 1) { blockage.learn(Self.room()) }
        #expect(blockage.share(Self.covered(20..<32, 0..<12), in: Self.whole) == 0)
    }

    @Test func anArmReachingInFromTheSideIsFound() {
        let arm = Self.covered(20..<32, 2..<8)
        #expect(abs(Self.learned.share(arm, in: Self.whole) - 72.0 / 768) < 0.001)
        // A cut beside it shows none of it, a cut on it nearly all.
        #expect(Self.learned.share(arm, in: CGRect(x: 0.2, y: 0.5, width: 0.3, height: 0.3)) == 0)
        #expect(Self.learned.share(arm, in: CGRect(x: 0.65, y: 0.1, width: 0.3, height: 0.2)) > 0.9)
    }

    @Test func somebodyMovingInTheirSeatIsNot() {
        // The same size, in the middle of the picture.
        #expect(Self.learned.share(Self.covered(10..<22, 10..<16), in: Self.whole) == 0)
        // A few cells at the edge are too small to be an arm.
        #expect(Self.learned.share(Self.covered(30..<32, 0..<3), in: Self.whole) == 0)
    }

    @Test func theLightsGoingUpOrDownAreNoArm() {
        for by in [Float(0.5), 0.7, 1.6] {
            var lit = Self.room()
            for i in lit.light.indices { lit.light[i] *= by; lit.detail[i] *= by }
            #expect(Self.learned.share(lit, in: Self.whole) == 0)
            // And an arm is still an arm in that light.
            var arm = Self.covered(4..<12, 0..<8)
            for i in arm.light.indices { arm.light[i] *= by; arm.detail[i] *= by }
            #expect(Self.learned.share(arm, in: Self.whole) > 0.08)
        }
    }

    @Test func whatIsAlwaysThereIsPartOfThePicture() {
        // A mic stand in front of the lens all evening.
        var blockage = Blockage()
        let stand = Self.covered(28..<30, 0..<24, light: 0.05)
        for _ in 0..<8 { blockage.learn(stand) }
        #expect(blockage.share(stand, in: Self.whole) == 0)
    }

    @Test func theWorthFallsWithTheBlockedPart() {
        #expect(Blockage.worth(0) == 1)
        #expect(Blockage.worth(Blockage.little) == 1)
        #expect(Blockage.worth(0.08) < 0.6)
        #expect(Blockage.worth(0.17) == 0)
    }

    @Test func aBlockedPictureLosesToAClearOneOfTheSameLaugh() {
        func face(_ x: Double) -> ScoredFace { ScoredFace(size: 0.12, mouthOpen: 0.45, smile: 0.45, quality: 0.5, box: CGRect(x: x, y: 0.4, width: 0.09, height: 0.12)) }
        let shot = ScoredShot(faces: [face(0.3), face(0.42), face(0.54)])
        let free = Room.pick([shot, shot], have: [], keep: 1)
        #expect(free.first?.index == 0)
        let picked = Room.pick([shot, shot], have: [], keep: 1) { index, _ in index == 0 ? 0.3 : 1 }
        #expect(picked.first?.index == 1)
        // All of it blocked: nothing worth keeping.
        #expect(Room.pick([shot], have: [], keep: 1) { _, _ in 0 }.isEmpty)
    }

    @Test func oneFaceAloneHasToBeAGoodOne() {
        let weak = ScoredShot(faces: [ScoredFace(size: 0.08, mouthOpen: 0.3, smile: 0.3, quality: 0.2, box: CGRect(x: 0.3, y: 0.7, width: 0.06, height: 0.08))])
        let score = Room.groups(weak).first?.score ?? 0
        #expect(score > 0.12 && score < Room.alone)
        #expect(Room.pick([weak], have: [], keep: 1).isEmpty)
    }
}

@Suite struct EachActTests {
    static let ann = Act(slot: "s1", name: "Ann Sample"), bo = Act(slot: "s2", name: "Bo Example")
    private func photo(_ id: String, _ score: Double, _ act: Act?) -> PhotoRecord {
        var photo = PhotoRecord(id: id, laugh: 1, taken: Date(timeIntervalSince1970: 0), score: score, laughing: 1, faces: [])
        photo.act = act
        return photo
    }

    @Test func aQuietSetKeepsItsPhotosWhileALoudOneHasMore() {
        // Ann's room laughed less: her photos score lower.
        let photos = (0..<4).map { photo("a\($0)", 0.3, Self.ann) } + (0..<8).map { photo("b\($0)", 0.9 - Double($0) * 0.01, Self.bo) }
        func plain(_ photos: [PhotoRecord]) -> [String: Double] { Dictionary(uniqueKeysWithValues: photos.map { ($0.id, $0.score) }) }
        #expect(Set(Budget.over(photos, limit: 8, worth: plain)) == ["a0", "a1", "a2", "a3"])
        #expect(Set(Budget.over(photos, limit: 8, each: 4, worth: plain)) == ["b4", "b5", "b6", "b7"])
        // Only down to the allowance: when everybody is at it, the weakest goes.
        #expect(Budget.over(photos, limit: 7, each: 4, worth: plain).count == 5)
        // A photo with no act (before the show) is not protected.
        let early = photos + [photo("x", 0.95, nil)]
        #expect(Set(Budget.over(early, limit: 12, each: 4, worth: plain)) == ["b7"])
    }
}
