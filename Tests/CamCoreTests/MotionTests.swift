import CoreGraphics
import Foundation
import Testing
@testable import CamCore

/// A phone turned by `degrees` about one axis.
private func facing(_ degrees: Double) -> Facing {
    let half = degrees * .pi / 360
    return Facing(x: 0, y: sin(half), z: 0, w: cos(half))
}

/// Feeds readings at 20 a second and collects what happens.
private func run(_ steady: inout Steady, from start: Double, seconds: Double, turn: Double = 0, push: Double = 0,
                 facing: Facing = Facing()) -> [Steady.Event] {
    var events: [Steady.Event] = []
    var t = start
    while t < start + seconds - 0.0001 {
        if let event = steady.feed(MotionSample(time: t, turn: turn, push: push, facing: facing)) { events.append(event) }
        t += 0.05
    }
    return events
}

@Suite struct MotionTests {
    @Test func bassAndFootstepsCountAsStill() {
        var steady = Steady()
        // A shaking room: well under the rough line the whole time.
        let events = run(&steady, from: 0, seconds: 60, turn: 0.04, push: 0.03)
        #expect(events.isEmpty)
        #expect(!steady.moving)
        #expect(steady.still > 59)
    }

    @Test func aKnockHoldsPhotosButKeepsThePlace() {
        var steady = Steady()
        _ = run(&steady, from: 0, seconds: 5)
        let hit = run(&steady, from: 5, seconds: 0.3, turn: 0.2, push: 0.4)
        #expect(hit == [.moved])
        #expect(steady.moving)
        // It rocks back to where it was, half a degree off.
        let after = run(&steady, from: 5.3, seconds: 3, facing: facing(0.5))
        #expect(after.count == 1)
        guard case .settled(let newPlace, let degrees, _) = after[0] else { Issue.record("not settled"); return }
        #expect(!newPlace)
        #expect(abs(degrees - 0.5) < 0.01)
        #expect(!steady.moving)
    }

    @Test func settlingTakesTwoCalmSeconds() {
        var steady = Steady()
        _ = run(&steady, from: 0, seconds: 2)
        _ = run(&steady, from: 2, seconds: 0.6, push: 0.5)
        #expect(run(&steady, from: 2.6, seconds: 1.5).isEmpty)
        #expect(steady.moving)
        #expect(run(&steady, from: 4.1, seconds: 1).count == 1)
    }

    @Test func aTurnOfAFewDegreesIsANewPlace() {
        var steady = Steady()
        _ = run(&steady, from: 0, seconds: 5)
        _ = run(&steady, from: 5, seconds: 0.5, turn: 0.4)
        let after = run(&steady, from: 5.5, seconds: 3, facing: facing(6))
        guard case .settled(let newPlace, let degrees, _) = after.first else { Issue.record("not settled"); return }
        #expect(newPlace)
        #expect(abs(degrees - 6) < 0.01)
    }

    @Test func carriedAndPutBackTheSameWayIsStillANewPlace() {
        var steady = Steady()
        _ = run(&steady, from: 0, seconds: 5)
        // Picked up, walked across the room, put down facing as before.
        _ = run(&steady, from: 5, seconds: 8, turn: 0.9, push: 0.3)
        let after = run(&steady, from: 13, seconds: 3)
        guard case .settled(let newPlace, let degrees, let seconds) = after.first else { Issue.record("not settled"); return }
        #expect(newPlace)
        #expect(degrees < 0.1)
        #expect(seconds > 7)
    }

    @Test func longShakingWithoutTurningKeepsThePlace() {
        var steady = Steady()
        _ = run(&steady, from: 0, seconds: 5)
        // A loud song thumps through the wall: pushes, hardly any turning.
        _ = run(&steady, from: 5, seconds: 30, turn: 0.05, push: 0.2)
        let after = run(&steady, from: 35, seconds: 3)
        guard case .settled(let newPlace, _, _) = after.first else { Issue.record("not settled"); return }
        #expect(!newPlace)
    }

    @Test func stillnessIsCountedFromTheLastUnquietReading() {
        var steady = Steady()
        #expect(steady.still == 0)
        // In the hand: not rough, not quiet either.
        _ = run(&steady, from: 0, seconds: 4, turn: 0.12, push: 0.06)
        #expect(steady.still < 0.1)
        #expect(!steady.moving)
        _ = run(&steady, from: 4, seconds: 3.1)
        #expect(steady.still >= Countdown.settle)
    }

    @Test func peaksAreHandedOutOnce() {
        var steady = Steady()
        _ = run(&steady, from: 0, seconds: 1, turn: 0.03, push: 0.02)
        let peaks = steady.takePeaks()
        #expect(peaks.turn == 0.03 && peaks.push == 0.02)
        #expect(steady.takePeaks().turn == 0)
    }
}

@Suite struct LevelTests {
    @Test func tiltIsMeasuredFromTheNearestSide() throws {
        // On its side, level: gravity along the phone's x.
        #expect(abs(try #require(Level.tilt(gx: -1, gy: 0, gz: 0))) < 0.001)
        #expect(abs(try #require(Level.tilt(gx: 1, gy: 0, gz: 0))) < 0.001)
        // Upright and turned 5 degrees clockwise.
        let a = 5 * Double.pi / 180
        #expect(abs(try #require(Level.tilt(gx: sin(a), gy: -cos(a), gz: 0)) - 5) < 0.001)
        // On its side and turned 5 degrees clockwise more.
        let b = (-90 + 5) * Double.pi / 180
        #expect(abs(try #require(Level.tilt(gx: sin(b), gy: -cos(b), gz: 0)) - 5) < 0.001)
        // Lying flat: gravity cannot say.
        #expect(Level.tilt(gx: 0.1, gy: 0.1, gz: -0.99) == nil)
    }

    @Test func onlySmallTiltsAreTakenOut() {
        #expect(Level.fix(nil) == 0)
        #expect(Level.fix(0.1) == 0)
        #expect(Level.fix(-4) == -4)
        #expect(Level.fix(20) == 0)
    }

    @Test func straighteningKeepsTheShapeAndLosesLittle() {
        #expect(Level.scale(width: 4032, height: 3024, degrees: 0) == 1)
        let s = Level.scale(width: 4032, height: 3024, degrees: 5)
        #expect(s > 0.88 && s < 0.9)
        #expect(Level.scale(width: 4032, height: 3024, degrees: -5) == s)
    }

    @Test func facesFollowTheStraightenedPhoto() {
        let middle = FaceBox(x: 0.45, y: 0.45, w: 0.1, h: 0.1, worth: 1)
        let right = FaceBox(x: 0.8, y: 0.45, w: 0.1, h: 0.1, worth: 1)
        let out = Level.straighten([middle, right], degrees: 5, width: 4000, height: 3000)
        let s = Level.scale(width: 4000, height: 3000, degrees: 5)
        // The middle stays the middle and everything grows by the cut.
        #expect(abs(out[0].x + out[0].w / 2 - 0.5) < 0.0001)
        #expect(abs(out[0].y + out[0].h / 2 - 0.5) < 0.0001)
        #expect(abs(out[0].w - 0.1 / s) < 0.0001)
        // The picture turns clockwise: a face on the right goes down.
        #expect(out[1].y + out[1].h / 2 > 0.5)
        #expect(out[1].x + out[1].w / 2 > 0.85)
        #expect(Level.straighten([right], degrees: 0, width: 4000, height: 3000) == [right])
    }
}

@Suite struct PositionTests {
    @Test func positionsCountOnFromAShowsPhotos() {
        func photo(_ position: Int?) -> PhotoRecord {
            PhotoRecord(id: "p", laugh: 1, taken: Date(), score: 1, laughing: 1, faces: [], position: position)
        }
        #expect(Position.next(after: []) == 1)
        #expect(Position.next(after: [photo(nil)]) == 1)
        #expect(Position.next(after: [photo(1), photo(2), photo(2)]) == 3)
    }

    @Test func positionIsAKeywordAndOldShowsStillRead() throws {
        let show = ShowRecord(id: "s", started: Date())
        let photo = PhotoRecord(id: "p", laugh: 1, taken: Date(), score: 1, laughing: 1, faces: [], position: 2, tilt: 1.5)
        #expect(LookEngine.keywords(photo: photo, show: show).contains("position 2"))
        let back = try JSONDecoder().decode(PhotoRecord.self, from: JSONEncoder().encode(photo))
        #expect(back.position == 2 && back.tilt == 1.5)
        // A photo saved before positions has neither field.
        let old = #"{"id":"p","laugh":1,"taken":0,"score":1,"laughing":1,"faces":[]}"#
        let read = try JSONDecoder().decode(PhotoRecord.self, from: Data(old.utf8))
        #expect(read.position == nil && read.tilt == nil)
    }
}
