import CoreGraphics
import Foundation
import Testing
@testable import CamCore

@Suite struct StageTests {
    @Test func theMarkMovesOutFromTheMiddleWithTheZoom() {
        let stage = Stage(x: 0.6, y: 0.4, zoom: 1)
        #expect(stage.point(at: 1) == CGPoint(x: 0.6, y: 0.4))
        let far = stage.point(at: 3)
        #expect(abs(far.x - 0.8) < 1e-9)
        #expect(abs(far.y - 0.2) < 1e-9)
        #expect(Stage.middle.point(at: 5) == CGPoint(x: 0.5, y: 0.5))
    }

    @Test func thePerformerIsThePersonAtTheMark() {
        let stage = Stage(x: 0.5, y: 0.35, zoom: 1)
        let onStage = CGRect(x: 0.44, y: 0.3, width: 0.1, height: 0.3)
        let passerBy = CGRect(x: 0.05, y: 0.3, width: 0.12, height: 0.4)
        let frontRow = CGRect(x: 0.4, y: 0.82, width: 0.2, height: 0.18)
        #expect(stage.pick([passerBy, frontRow, onStage], at: 1) == 2)
        #expect(stage.pick([passerBy, frontRow], at: 1) == nil)
        #expect(stage.pick([], at: 1) == nil)
    }

    @Test func withoutAMarkThePerformerIsTheOneFacingTheCamera() {
        // Taken from a real set: a head in the front row fills the middle
        // of the picture, the comedian stands above it.
        let frontRow = CGRect(x: 0.3, y: 0.35, width: 0.4, height: 0.65)
        let comedian = CGRect(x: 0.35, y: 0.03, width: 0.35, height: 0.45)
        let face = CGRect(x: 0.47, y: 0.06, width: 0.1, height: 0.07)
        #expect(Stage.middle.pick([frontRow, comedian], faces: [face], at: 1) == 1)
        // The face is lost for a moment: the one higher up it is.
        #expect(Stage.middle.pick([frontRow, comedian], at: 1) == 1)
        #expect(Stage.facing(comedian, [face]))
        #expect(!Stage.facing(frontRow, [face]))
    }

    @Test func aSpeckInTheDistanceIsNobody() {
        #expect(Stage.middle.pick([CGRect(x: 0.49, y: 0.48, width: 0.02, height: 0.04)], at: 1) == nil)
    }

    @Test func turningThereAndBackIsTheSamePlace() {
        let p = CGPoint(x: 0.2, y: 0.7)
        for angle in [0, 90, 180, 270] {
            let back = Turn.upright(Turn.native(p, angle: angle), angle: angle)
            #expect(abs(back.x - p.x) < 1e-9 && abs(back.y - p.y) < 1e-9)
        }
        // A phone held upright: the top of the picture is the sensor's left.
        let top = Turn.native(CGPoint(x: 0.5, y: 0), angle: 90)
        #expect(abs(top.x) < 1e-9 && abs(top.y - 0.5) < 1e-9)
        let box = Turn.native(CGRect(x: 0.4, y: 0.1, width: 0.2, height: 0.6), angle: 90)
        #expect(abs(box.width - 0.6) < 1e-9 && abs(box.height - 0.2) < 1e-9)
    }

    @Test func theZoomFillsThePictureWithTheBody() {
        // Seven metres away at 1x a body is under a fifth of the picture.
        #expect(StageFraming.zoom(now: 1, heights: [0.17, 0.18, 0.19], most: 5) == 3.4)
        #expect(StageFraming.zoom(now: 1, heights: [0.05], most: 5) == 5)
        #expect(StageFraming.zoom(now: 3, heights: [0.9], most: 5) == 2.1)
        #expect(StageFraming.zoom(now: 2, heights: [], most: 5) == 2)
    }
}

@Suite struct PoseTests {
    /// A body seen from the front in a 3 to 4 upright picture.
    static func body(_ change: (inout [Pose.Joint: CGPoint]) -> Void = { _ in }) -> Pose {
        var joints: [Pose.Joint: CGPoint] = [
            .nose: CGPoint(x: 0.5, y: 0.25),
            .leftShoulder: CGPoint(x: 0.44, y: 0.32), .rightShoulder: CGPoint(x: 0.56, y: 0.32),
            .leftHip: CGPoint(x: 0.46, y: 0.52), .rightHip: CGPoint(x: 0.54, y: 0.52),
            .leftAnkle: CGPoint(x: 0.46, y: 0.84), .rightAnkle: CGPoint(x: 0.54, y: 0.84),
            // One hand holds the microphone at the mouth, the other hangs.
            .leftWrist: CGPoint(x: 0.47, y: 0.27), .rightWrist: CGPoint(x: 0.58, y: 0.53),
        ]
        change(&joints)
        return Pose(joints: joints, aspect: 0.75)
    }

    @Test func standingAtTheMicrophoneIsRest() {
        #expect(Self.body().energy < 0.2)
    }

    @Test func anArmThrownOutIsAnActOut() {
        #expect(Self.body { $0[.rightWrist] = CGPoint(x: 0.86, y: 0.33) }.energy > 0.6)
    }

    @Test func aHandOverTheHeadIsAnActOut() {
        #expect(Self.body { $0[.rightWrist] = CGPoint(x: 0.6, y: 0.1) }.energy > 0.6)
    }

    @Test func aCrouchIsAnActOut() {
        let crouch = Self.body {
            for joint in [Pose.Joint.nose, .leftShoulder, .rightShoulder, .leftWrist, .rightWrist] { $0[joint]!.y += 0.2 }
            $0[.leftHip]!.y = 0.72; $0[.rightHip]!.y = 0.72
        }
        #expect(crouch.energy > 0.5)
    }

    @Test func anActOutShowsWithTheHipsHidden() {
        func upper(_ change: (inout [Pose.Joint: CGPoint]) -> Void) -> Pose {
            var pose = Self.body(change)
            for joint in [Pose.Joint.leftHip, .rightHip, .leftAnkle, .rightAnkle] { pose.joints[joint] = nil }
            return pose
        }
        #expect(upper { _ in }.energy < 0.2)
        #expect(upper { $0[.rightWrist] = CGPoint(x: 0.86, y: 0.33) }.energy > 0.6)
    }

    @Test func halfABodyHasNoEnergy() {
        #expect(Pose(joints: [.nose: CGPoint(x: 0.5, y: 0.2)], aspect: 0.75).energy == 0)
    }

    @Test func oneActOutIsOneCue() {
        var cue = GestureCue()
        #expect(cue.feed(time: 0, energy: 0.2) == false)
        #expect(cue.feed(time: 1, energy: 0.7) == true)
        #expect(cue.feed(time: 1.3, energy: 0.9) == false)
        // Down and up again, but too soon.
        #expect(cue.feed(time: 2, energy: 0.1) == false)
        #expect(cue.feed(time: 3, energy: 0.8) == false)
        #expect(cue.feed(time: 4, energy: 0.1) == false)
        #expect(cue.feed(time: 6, energy: 0.8) == true)
    }
}

@Suite struct LeastTests {
    static func photo(_ who: Int, _ cut: Cut) -> PhotoRecord {
        PhotoRecord(id: "x", laugh: 0, taken: Date(), score: 0.1, laughing: 0, faces: [], who: who, cut: cut)
    }

    @Test func aPerformerIsShortUntilThreeOfEachCut() {
        var photos: [PhotoRecord] = []
        #expect(Roster.short(photos, who: nil))
        #expect(Roster.short(photos, who: 1))
        photos += (0..<3).map { _ in Self.photo(1, .wide) }
        #expect(Roster.short(photos, who: 1))
        #expect(!Roster.short(photos, who: 1, cut: .wide))
        #expect(Roster.short(photos, who: 1, cut: .close))
        photos += (0..<3).map { _ in Self.photo(1, .close) }
        #expect(!Roster.short(photos, who: 1))
        // Somebody else's pictures do not count.
        #expect(Roster.short(photos, who: 2))
    }

    /// The sixth home test: two people in dark tops, one in dark jeans and
    /// bald, one in light jeans with dark hair. Likeness as read off the
    /// stored frames: the same person 0.81 and up, the two 0.75 and under.
    @Test func theLinesSitBetweenOnePersonAndTwo() {
        let acts = Acts()
        #expect(acts.other > 0.75 && acts.other < 0.81)
        #expect(acts.same >= acts.other)
        #expect(acts.glance < acts.other)
    }

    @Test func thePartsOfABodyAreLaidOnItsJoints() throws {
        let pose = Pose(joints: [.nose: CGPoint(x: 0.5, y: 0.3), .leftShoulder: CGPoint(x: 0.56, y: 0.36),
                                 .rightShoulder: CGPoint(x: 0.44, y: 0.36), .leftHip: CGPoint(x: 0.54, y: 0.56),
                                 .rightHip: CGPoint(x: 0.46, y: 0.56), .leftKnee: CGPoint(x: 0.54, y: 0.72),
                                 .rightKnee: CGPoint(x: 0.46, y: 0.72)], aspect: 0.75)
        let places = try #require(Wear.places(of: pose))
        #expect(places.count == 3)
        #expect(places[0].maxY <= 0.36 + 0.03)                              // head over the shoulders
        #expect(places[1].minY > 0.36 && places[1].maxY < 0.56)             // chest between shoulders and hips
        #expect(places[2].minY > 0.56 && places[2].maxY < 0.72)             // thighs between hips and knees
        // An arm thrown out moves none of them.
        var out = pose
        out.joints[.rightWrist] = CGPoint(x: 0.1, y: 0.36)
        #expect(Wear.places(of: out) == places)
        #expect(Wear.places(of: Pose(joints: [.nose: CGPoint(x: 0.5, y: 0.3)], aspect: 0.75)) == nil)
    }
}

@Suite struct ActsTests {
    static func shirt(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> Wear {
        Wear(rgba: (0..<64).flatMap { _ in [r, g, b, 255] })!
    }
    static let red = shirt(200, 30, 30), blue = shirt(30, 40, 200), black = shirt(20, 20, 20)

    @Test func coloursAndGreysFallInTheirOwnBins() {
        #expect(Self.red.like(Self.red) == 1)
        #expect(Self.red.like(Self.blue) == 0)
        #expect(Self.black.like(Self.shirt(240, 240, 240)) == 0)
        #expect(Wear(rgba: []) == nil)
    }

    @Test func theHostComesBackAsTheSamePerson() {
        var acts = Acts()
        var t = 0.0
        func run(_ wear: Wear?, _ looks: Int, _ acts: inout Acts) -> Int? {
            var who: Int?
            for _ in 0..<looks { who = acts.feed(time: t, wear: wear); t += 0.33 }
            return who
        }
        #expect(run(Self.red, 3, &acts) == nil)      // not looked at long enough
        #expect(run(Self.red, 6, &acts) == 1)        // the host
        #expect(run(Self.blue, 3, &acts) == 1)       // a hand over: still mixed
        #expect(run(Self.blue, 15, &acts) == 2)      // first act, once the doubt has lasted
        #expect(run(nil, 6, &acts) == 2)             // a step out of the light
        #expect(run(nil, 30, &acts) == nil)          // stage empty
        #expect(run(Self.red, 9, &acts) == 1)        // the host again
        #expect(run(Self.black, 18, &acts) == 3)
        #expect(acts.count == 3)
    }

    /// Half red, half black: near red, but not plainly red.
    static let mixed = Wear(rgba: (0..<64).flatMap { i -> [UInt8] in i < 44 ? [200, 30, 30, 255] : [20, 20, 20, 255] })!

    @Test func anEmptyStageTakesAwayTheBenefitOfTheDoubt() {
        var t = 0.0
        func run(_ wear: Wear?, _ looks: Int, _ acts: inout Acts) -> Int? {
            var who: Int?
            for _ in 0..<looks { who = acts.feed(time: t, wear: wear); t += 0.33 }
            return who
        }
        // Somebody a little unlike walks on after two seconds of nobody:
        // a new person as soon as they have been looked at.
        var handOver = Acts()
        #expect(run(Self.red, 9, &handOver) == 1)
        #expect(run(nil, 6, &handOver) == 1)
        #expect(handOver.fresh == false)
        #expect(run(Self.mixed, 6, &handOver) == 2)
        // The same unlikeness without the gap is put up with.
        var onStage = Acts()
        #expect(run(Self.red, 9, &onStage) == 1)
        #expect(run(Self.mixed, 6, &onStage) == 1)
        // The same person stepping off and back keeps their number.
        var back = Acts()
        #expect(run(Self.red, 9, &back) == 1)
        #expect(run(nil, 6, &back) == 1)
        #expect(run(Self.red, 6, &back) == 1)
        #expect(back.count == 1)
        // A blink of the detector is no gap.
        var blink = Acts()
        #expect(run(Self.red, 9, &blink) == 1)
        #expect(run(nil, 2, &blink) == 1)
        #expect(run(Self.mixed, 6, &blink) == 1)
    }

    @Test func aZoomDoesNotHandANewcomerTheLastPersonsNumber() {
        var acts = Acts()
        var t = 0.0
        func run(_ wear: Wear?, _ looks: Int) -> Int? {
            var who: Int?
            for _ in 0..<looks { who = acts.feed(time: t, wear: wear); t += 0.33 }
            return who
        }
        #expect(run(Self.red, 9) == 1)
        #expect(run(nil, 6) == 1)
        #expect(run(Self.blue, 2) == 1)   // walking on, not yet judged
        acts.rebase()                     // the zoom follows the newcomer
        #expect(run(Self.blue, 8) == 2)
    }

    @Test func armsAcrossTheChestDoNotMakeANewPerson() {
        var acts = Acts()
        var t = 0.0
        func run(_ wear: Wear, _ looks: Int) -> Int? {
            var who: Int?
            for _ in 0..<looks { who = acts.feed(time: t, wear: wear); t += 0.33 }
            return who
        }
        #expect(run(Self.red, 9) == 1)
        #expect(run(Self.black, 8) == 1)     // under three seconds of doubt
        #expect(run(Self.red, 9) == 1)
        #expect(acts.count == 1)
    }

    @Test func aZoomDoesNotChangeWhoIsOnStage() {
        var acts = Acts()
        var t = 0.0
        func run(_ wear: Wear, _ looks: Int) -> Int? {
            var who: Int?
            for _ in 0..<looks { who = acts.feed(time: t, wear: wear); t += 0.33 }
            return who
        }
        #expect(run(Self.red, 9) == 1)
        acts.rebase()
        // The same clothes read differently from nearer: still the same person.
        #expect(run(Self.blue, 30) == 1)
        #expect(acts.count == 1)
        #expect(acts.likeness > 0.9)
    }

    @Test func aBodyInOtherClothesIsNotTheActsAtOnce() {
        var acts = Acts()
        #expect(acts.looksLike(Self.red) == nil)
        for i in 0..<9 { acts.feed(time: Double(i) * 0.33, wear: Self.red) }
        #expect(acts.looksLike(Self.red) == 1)
        #expect(acts.looksLike(Self.blue) == 0)
        #expect(!acts.inDoubt)
        for i in 9..<14 { acts.feed(time: Double(i) * 0.33, wear: Self.blue) }
        #expect(acts.inDoubt)
        acts.rebase()
        #expect(acts.looksLike(Self.blue) == 1)   // being learned again after a zoom
    }

    @Test func theZoomKeepsTheWholeBodyInThePicture() {
        let most = 5.0
        // In the middle: as far as the height asks.
        let centred = CGRect(x: 0.45, y: 0.4, width: 0.1, height: 0.2)
        #expect(StageFraming.zoom(now: 1, boxes: [centred], most: most) == 3.1)
        // Off to the left: the side stops it sooner.
        let left = CGRect(x: 0.2, y: 0.4, width: 0.1, height: 0.2)
        let fit = StageFraming.zoom(now: 1, boxes: [left], most: most)
        #expect(fit == 1.4)
        #expect(0.5 + (0.2 - 0.5) * fit > 0.07)
        // Cut off at the edge now: a clear step out.
        let cut = CGRect(x: 0, y: 0.15, width: 0.3, height: 0.7)
        #expect(StageFraming.zoom(now: 3.4, boxes: [cut], most: most) < 3.4 * 0.8)
        #expect(StageFraming.zoom(now: 2, boxes: [], most: most) == 2)
    }

    @Test func somebodyFillingThePictureIsWalkingUpToThePhone() {
        #expect(!Stage.tooNear(CGRect(x: 0.3, y: 0.2, width: 0.3, height: 0.62)))
        #expect(Stage.tooNear(CGRect(x: 0.1, y: 0.03, width: 0.8, height: 0.95)))
        #expect(Stage.tooNear(CGRect(x: 0.1, y: 0, width: 0.8, height: 1)))
    }
}

@Suite struct MienTests {
    static let calm = Mien(open: 0.08, wide: 0.36, brow: 0.085, eye: 0.3)

    @Test func aFaceAtRestIsNotLively() {
        #expect(Self.calm.lively(against: Self.calm) == 0)
        #expect(Self.calm.lively() == 0)
    }

    @Test func aMouthWideOpenAGrinOrRaisedBrowsAreLively() {
        let shout = Mien(open: 0.5, wide: 0.36, brow: 0.085, eye: 0.3)
        let grin = Mien(open: 0.1, wide: 0.5, brow: 0.085, eye: 0.3)
        let brows = Mien(open: 0.08, wide: 0.36, brow: 0.14, eye: 0.3)
        let frown = Mien(open: 0.08, wide: 0.36, brow: 0.045, eye: 0.3)
        for face in [shout, grin, brows, frown] { #expect(face.lively(against: Self.calm) > 0.6) }
        // Talking opens the mouth a little: not an expression.
        #expect(Mien(open: 0.2, wide: 0.36, brow: 0.085, eye: 0.3).lively(against: Self.calm) < 0.2)
    }

    @Test func aBlinkIsNotAnExpression() {
        let blink = Mien(open: 0.08, wide: 0.36, brow: 0.085, eye: 0.1)
        #expect(blink.lively(against: Self.calm) == 0)
        #expect(blink.shut(against: Self.calm))
        #expect(!Self.calm.shut(against: Self.calm))
        #expect(Mien(open: 0.08, wide: 0.36, brow: 0.085, eye: 0.55).lively(against: Self.calm) > 0.6)
    }

    @Test func browsCountHalfUntilThePersonsOwnRestIsKnown() {
        let brows = Mien(open: 0.06, wide: 0.36, brow: 0.14, eye: 0.3)
        #expect(brows.lively() <= 0.5)
        #expect(brows.lively(against: .rest) > 0.9)
    }

    @Test func theRestIsTheMiddleOfWhatWasSeen() {
        var neutral = Neutral(memory: 30, fewest: 10)
        for _ in 0..<9 { neutral.feed(Self.calm) }
        #expect(neutral.rest == nil)
        for _ in 0..<6 { neutral.feed(Mien(open: 0.5, wide: 0.5, brow: 0.14, eye: 0.5)) }
        #expect(neutral.rest?.open == 0.08)
        neutral.forget()
        #expect(neutral.rest == nil)
    }

    @Test func oneExpressionIsOneCueAndOneOddLookIsNone() {
        var cue = FaceCue()
        let looks: [(Double, Double, Bool)] = [
            (0, 0.9, false),     // one look could be noise
            (0.3, 0.1, false), (0.6, 0.8, false), (0.9, 0.8, true),
            (1.2, 0.9, false),   // the same expression
            (3, 0.1, false), (3.3, 0.9, false),
            (3.6, 0.9, false),   // too soon after the last
            (8, 0.1, false), (8.3, 0.9, false), (8.6, 0.9, true),
        ]
        for (time, lively, wanted) in looks {
            let fired = cue.feed(time: time, lively: lively)
            #expect(fired == wanted, "at \(time)")
        }
    }
}

@Suite struct StageShotTests {
    static func shot(face: Bool = true, quality: Double = 0.8, energy: Double = 0.2, mouth: Double = 0.3,
                     body: CGRect = CGRect(x: 0.3, y: 0.2, width: 0.3, height: 0.6)) -> StageShot {
        StageShot(body: body, face: face ? CGRect(x: 0.41, y: 0.22, width: 0.08, height: 0.06) : nil,
                  faceQuality: quality, mouthOpen: mouth, energy: energy, width: 3024, height: 4032)
    }

    @Test func aCloseCutIsFourToFiveAroundTheFace() throws {
        let cut = try #require(Self.shot().closeFrame)
        let pixels = CGSize(width: cut.width * 3024, height: cut.height * 4032)
        #expect(abs(pixels.width / pixels.height - 0.8) < 0.001)
        #expect(cut.contains(CGPoint(x: 0.45, y: 0.25)))
        #expect(cut.minX >= 0 && cut.maxX <= 1 && cut.minY >= 0 && cut.maxY <= 1)
        #expect(abs(pixels.height - 0.06 * 4.1 * 4032) < 1)
    }

    @Test func aWideCutHoldsTheWholeBodyAndStaysInThePhoto() throws {
        let cut = try #require(Self.shot().wideFrame)
        #expect(cut.minY <= 0.2 && cut.maxY >= 0.8)
        let tall = try #require(Self.shot(body: CGRect(x: 0.2, y: 0.02, width: 0.5, height: 0.96)).wideFrame)
        #expect(tall.minX >= 0 && tall.maxX <= 1 && tall.minY >= 0 && tall.maxY <= 1.0000001)
    }

    @Test func noFaceIsNoClosePicture() {
        #expect(Self.shot(face: false).closeScore == 0)
        #expect(Self.shot(face: false).wideScore > 0)
    }

    @Test func aClearFaceBeatsAHiddenOne() {
        #expect(Self.shot(quality: 0.4).closeScore > Self.shot(quality: 0.15).closeScore * 2)
    }

    /// The fifth home test: a small face half turned, arm out, was the
    /// best photo of the run and got no close cut.
    @Test func aSmallHalfTurnedFaceIsStillAClosePicture() {
        var shot = Self.shot(quality: 0.23)
        shot.turned = 0.79
        shot.lively = 0.39
        #expect(shot.closeScore > 0.08)
        var profile = shot
        profile.turned = 1.57
        #expect(profile.closeScore < shot.closeScore * 0.5)
    }

    @Test func oneArmHeldOutIsAnActOut() {
        // Joints of that photo: right wrist far out, left hand at the mouth.
        let pose = Pose(joints: [.nose: CGPoint(x: 0.49, y: 0.44), .leftShoulder: CGPoint(x: 0.51, y: 0.48),
                                 .rightShoulder: CGPoint(x: 0.38, y: 0.48), .leftWrist: CGPoint(x: 0.56, y: 0.54),
                                 .rightWrist: CGPoint(x: 0.21, y: 0.52), .leftHip: CGPoint(x: 0.5, y: 0.67),
                                 .rightHip: CGPoint(x: 0.41, y: 0.67)], aspect: 0.75)
        #expect(pose.energy >= GestureCue().on)
        var rest = pose
        rest.joints[.rightWrist] = CGPoint(x: 0.44, y: 0.56)
        #expect(rest.energy < GestureCue().off)
    }

    @Test func anActOutMakesTheBetterWidePicture() {
        #expect(Self.shot(energy: 0.9).wideScore > Self.shot(energy: 0.1).wideScore * 1.5)
        let cutOff = Self.shot(energy: 0.9, body: CGRect(x: 0.3, y: 0.3, width: 0.3, height: 0.7))
        #expect(cutOff.wideScore < Self.shot(energy: 0.9).wideScore)
    }

    @Test func aFaceDoingSomethingBeatsAFaceThatOnlyTalks() {
        var pulled = Self.shot()
        pulled.lively = 0.9
        #expect(pulled.closeScore > Self.shot().closeScore * 2)
        // The talking face is still a picture.
        #expect(Self.shot().closeScore > 0.08)
    }

    @Test func closedEyesSpoilACalmFaceAndNotALaugh() {
        var blink = Self.shot()
        blink.eyesShut = true
        #expect(blink.closeScore == Self.shot().closeScore * 0.5)
        var laugh = Self.shot()
        laugh.lively = 1
        var squint = laugh
        squint.eyesShut = true
        #expect(squint.closeScore == laugh.closeScore)
    }

    @Test func aFaceTooSmallMakesAPoorClosePicture() {
        var far = Self.shot()
        far.face = CGRect(x: 0.44, y: 0.22, width: 0.02, height: 0.015)
        #expect(far.closePixels < 450)
        #expect(far.closeScore < Self.shot().closeScore * 0.5)
    }
}

@Suite struct RosterTests {
    static let start = Date(timeIntervalSince1970: 1_800_000_000)
    static func photo(_ n: Int, who: Int?, cut: Cut, score: Double, at seconds: Double, hand: Bool = false) -> PhotoRecord {
        PhotoRecord(id: "p\(n)", laugh: 0, taken: start.addingTimeInterval(seconds), score: score, laughing: 0, faces: [],
                    who: who, cut: cut, cue: hand ? .hand : .steady)
    }

    @Test func aNumberComesWithTheFirstKeptPhoto() {
        var billing = Billing()
        // Act 1 set up the phone and got no photo; act 2 is the first performer.
        #expect(billing.number(of: 1) == nil)
        #expect(billing.bill(2) == 1)
        #expect(billing.bill(2) == 1)
        #expect(billing.bill(1) == 2)
        #expect(billing.number(of: 2) == 1)
        #expect(billing.bill(nil) == nil)
        #expect(billing.count == 2)
        var later = Billing(before: 3)
        #expect(later.bill(1) == 4)
    }

    @Test func namesSayWhoWhenAndWhich() {
        #expect(Roster.label(2) == "comedian-02")
        #expect(Roster.label(12) == "comedian-12")
        #expect(Roster.label(nil) == "stage")
        #expect(Roster.name(who: 2, stamp: "211432-123", cut: .close) == "comedian-02_211432-123_close")
    }

    @Test func eachPerformerKeepsTheBestOfEachCut() {
        var photos: [PhotoRecord] = []
        for n in 0..<5 { photos.append(Self.photo(n, who: 1, cut: .close, score: 0.5 + Double(n) * 0.1, at: Double(n) * 60)) }
        photos.append(Self.photo(10, who: 1, cut: .wide, score: 0.2, at: 30))
        photos.append(Self.photo(11, who: 2, cut: .close, score: 0.1, at: 400))
        #expect(Set(Roster.over(photos, each: 3, limit: 100)) == ["p0", "p1"])
    }

    @Test func twoPhotosOfOneMomentCountAsOne() {
        let photos = [Self.photo(1, who: 1, cut: .close, score: 0.6, at: 100),
                      Self.photo(2, who: 1, cut: .close, score: 0.8, at: 104),
                      Self.photo(3, who: 1, cut: .wide, score: 0.5, at: 104)]
        #expect(Roster.over(photos, each: 3, limit: 100) == ["p1"])
    }

    @Test func aPhotoByHandAlwaysStaysAndTheLimitHolds() {
        let photos = [Self.photo(1, who: 1, cut: .close, score: 0.9, at: 0),
                      Self.photo(2, who: 2, cut: .close, score: 0.5, at: 100),
                      Self.photo(3, who: 3, cut: .close, score: 0.1, at: 200, hand: true)]
        #expect(Roster.over(photos, each: 3, limit: 2) == ["p2"])
        #expect(photos[2].byHand)
        #expect(!photos[0].byHand)
    }

    @Test func aLookCutsWhereThePhotoSays() {
        var photo = Self.photo(1, who: 2, cut: .close, score: 0.5, at: 0)
        photo.frame = Frame(CGRect(x: 0.25, y: 0.1, width: 0.5, height: 0.5))
        let show = ShowRecord(id: "s", started: Self.start, mode: .comedian)
        #expect(LookEngine.keywords(photo: photo, show: show).contains("comedian-02"))
        #expect(LookEngine.keywords(photo: photo, show: show).contains("close"))
        #expect(LookEngine.caption(photo: photo, show: show).contains("comedian-02 close"))
    }
}
