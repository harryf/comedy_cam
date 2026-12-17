import CoreGraphics
import Foundation
import Testing
@testable import CamCore

@Suite struct AutopilotTests {
    /// Runs the autopilot against screens at times, as the app would, and
    /// says what it pressed and when.
    private func run(_ screens: [(Double, Autopilot.Want?)], until end: Double, pilot: Autopilot = Autopilot(),
                     doing: Autopilot.Doing = .idle) -> [String] {
        var pilot = pilot, doing = doing, pressed: [String] = []
        for second in stride(from: 0, through: end, by: 1) {
            let says = screens.last { $0.0 <= second }?.1
            guard let order = pilot.next(says ?? nil, doing: doing, time: second) else { continue }
            pressed.append("\(order.rawValue) \(Int(second))")
            switch order {
            case .start, .resume: doing = .running
            case .pause: doing = .paused
            case .stop: doing = .idle; pilot.stopped()
            }
        }
        return pressed
    }

    @Test func theNightOfThe16thRunsByItself() {
        // Minutes as the tablet had them: show loaded, first set 20:11,
        // break 21:04, second half 21:20, end 22:10.
        let night: [(Double, Autopilot.Want?)] = [(0, .wait), (840, .run), (4040, .rest), (5000, .run), (8020, .over)]
        #expect(run(night, until: 9000) == ["start 840", "pause 4100", "resume 5000", "stop 8140"])
    }

    @Test func aWrongTapOnTheTabletChangesNothing() {
        #expect(run([(0, .run), (100, .rest), (130, .run), (200, .over), (290, .run), (400, .wait), (500, .run)], until: 900) == ["start 0"])
    }

    @Test func theEndCardOfAnEarlierShowDoesNotCount() {
        #expect(run([(0, .over), (500, .wait), (900, .run)], until: 1000) == ["start 900"])
    }

    @Test func oneShowForEachTimeItIsArmed() {
        #expect(run([(0, .run), (100, .over), (400, .run)], until: 900) == ["start 0", "stop 220"])
    }

    @Test func aHandOnTheButtonHoldsUntilTheEveningMovesOn() {
        var pilot = Autopilot()
        #expect(pilot.next(.run, doing: .idle, time: 0) == .start)
        pilot.byHand(.run, time: 10)
        // Paused by hand in the middle of a set: stays paused.
        for t in 11...200 { #expect(pilot.next(.run, doing: .paused, time: Double(t)) == nil) }
        for t in 201...300 { #expect(pilot.next(.rest, doing: .paused, time: Double(t)) == nil) }
        #expect(pilot.next(.run, doing: .paused, time: 301) == .resume)
        // Started by hand during the break: goes on.
        var second = Autopilot()
        second.byHand(.rest, time: 0)
        for t in 1...200 { #expect(second.next(.rest, doing: .running, time: Double(t)) == nil) }
    }

    @Test func withoutTheTabletItRecordsRatherThanMissesTheShow() {
        // Gone while waiting, and gone in the break.
        #expect(run([(0, .wait), (100, nil)], until: 600) == ["start 280"])
        #expect(run([(0, .run), (100, .rest), (300, nil)], until: 900) == ["start 0", "pause 160", "resume 480"])
        // Gone in the middle of a set: goes on, and picks up the rest later.
        #expect(run([(0, .run), (100, nil), (900, .rest)], until: 1200) == ["start 0", "pause 960"])
        // Never seen: it waits.
        #expect(run([(0, nil)], until: 2000).isEmpty)
    }

    @Test func aStartThatFailedIsTriedAgain() {
        var pilot = Autopilot()
        #expect(pilot.next(.run, doing: .idle, time: 0) == .start)
        pilot.failed(at: 1)
        #expect(pilot.next(.run, doing: .idle, time: 5) == nil)
        #expect(pilot.next(.run, doing: .idle, time: 17) == .start)
    }

    @Test func screensAreRead() {
        var answer = TimerAnswer()
        func want(_ screen: String) -> Autopilot.Want? { answer.screen = screen; return Autopilot.want(answer, at: 10_000_000_000) }
        #expect(want("start") == .wait)
        #expect(want("set") == .run)
        #expect(want("link") == .run)
        #expect(want("break") == .rest)
        #expect(want("end") == .over)
        #expect(want("something new") == nil)
        // A set somebody left open the night before.
        answer.log = [SetEntry(act: Act(slot: "a", name: "Bo"), startedAt: 10_000_000_000 - 20 * 3600 * 1000)]
        #expect(want("set") == .wait)
    }
}

@Suite struct RoomTests {
    private func face(_ x: Double, _ y: Double, _ size: Double, laugh: Bool = true) -> ScoredFace {
        ScoredFace(size: size, mouthOpen: laugh ? 0.45 : 0, smile: laugh ? 0.45 : 0.2, quality: 0.4,
                   box: CGRect(x: x, y: y, width: size * 0.75, height: size))
    }

    private var back: [ScoredFace] { [face(0.10, 0.20, 0.03), face(0.14, 0.21, 0.03), face(0.18, 0.19, 0.03)] }
    private var front: [ScoredFace] { [face(0.60, 0.40, 0.08), face(0.70, 0.42, 0.08)] }

    @Test func aPhotoHoldsAPictureForEachGroup() {
        let groups = Room.groups(ScoredShot(faces: front + back))
        #expect(groups.contains { $0.faces.allSatisfy { $0 < 2 } })
        #expect(groups.contains { Set($0.faces) == [2, 3, 4] })
        for group in groups {
            #expect(group.cut.minX >= 0 && group.cut.maxX <= 1.0001 && group.cut.minY >= 0 && group.cut.maxY <= 1.0001)
            #expect(group.cut.width >= Room.tightest - 0.0001)
        }
        #expect(Room.groups(ScoredShot(faces: [face(0.5, 0.5, 0.08, laugh: false)])).isEmpty)
    }

    @Test func theGroupWithoutPhotosGetsItsTurn() {
        let shot = ScoredShot(faces: front + back)
        let first = Room.pick([shot], have: [], keep: 1)[0]
        let seen = Room.scene(first.group, in: shot)
        let next = Room.pick([shot], have: [seen, seen, seen], keep: 1)[0]
        #expect(Set(next.group.faces).isDisjoint(with: first.group.faces))
        // And back again once both have the same number.
        let other = Room.scene(next.group, in: shot)
        #expect(Room.pick([shot], have: [seen, other], keep: 1)[0].group.faces == first.group.faces)
    }

    @Test func twoPicturesOfOneLaughShowDifferentPeople() {
        let shot = ScoredShot(faces: front + back)
        let picks = Room.pick([shot, shot], have: [], keep: 2)
        #expect(picks.count == 2)
        #expect(Set(picks[0].group.faces).isDisjoint(with: picks[1].group.faces))
        // Only the front laughs: one picture is enough.
        #expect(Room.pick([ScoredShot(faces: front), ScoredShot(faces: front)], have: [], keep: 2).count == 1)
    }

    @Test func aFullRoomIsAPictureToo() {
        let many = (0..<12).map { face(0.05 + Double($0) * 0.075, 0.3, 0.04) }
        #expect(Room.groups(ScoredShot(faces: many)).contains { $0.cut.width > 0.95 })
    }

    @Test func eachHalfHasItsOwnAllowance() {
        func photo(_ id: String, _ score: Double, part: Int?) -> PhotoRecord {
            var p = PhotoRecord(id: id, laugh: 0, taken: Date(timeIntervalSince1970: 0), score: score, laughing: 1, faces: [], cue: .laugh)
            p.part = part
            return p
        }
        let photos = [photo("a", 0.1, part: nil), photo("b", 0.2, part: 1), photo("c", 0.9, part: 2), photo("d", 0.8, part: 2), photo("e", 0.3, part: 2)]
        #expect(Budget.over(photos, limit: 2) == ["e"])
        #expect(Part.next(after: [], rested: 0) == 1)
        #expect(Part.next(after: photos, rested: 60) == 2)
        #expect(Part.next(after: photos, rested: 900) == 3)
    }
}
