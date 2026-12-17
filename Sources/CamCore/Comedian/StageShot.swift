import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Vision

/// The two pictures wanted of every comedian.
public enum Cut: String, Codable, Sendable, CaseIterable {
    /// Chest and face.
    case close
    /// The whole body with the stage around it.
    case wide
}

/// What set the camera off.
public enum Cue: String, Codable, Sendable {
    case laugh, gesture, face, steady, hand
}

/// A part of a photo, 0 to 1, origin top left.
public struct Frame: Codable, Sendable, Equatable {
    public var x, y, w, h: Double

    public init(_ rect: CGRect) { x = rect.minX; y = rect.minY; w = rect.width; h = rect.height }

    public var rect: CGRect { CGRect(x: x, y: y, width: w, height: h) }
}

/// One photo of the stage and what it is worth as a close and as a wide
/// picture of the performer. Every number here is a first guess.
public struct StageShot: Sendable {
    /// The performer's body and face in the photo, 0 to 1, origin top left.
    public var body: CGRect?
    public var face: CGRect?
    /// Apple's face capture quality (sharp, lit, not hidden), 0 to 1.
    public var faceQuality: Double
    /// How far the head is turned from the lens, in radians.
    public var turned: Double
    /// Mouth opening over mouth width.
    public var mouthOpen: Double
    /// 0 to 1: how much the face is doing, against this performer's face
    /// at rest when that is known.
    public var lively: Double
    /// Eyes closed in this photo.
    public var eyesShut = false
    /// The face as measured, for the log.
    public var expression: Mien?
    public var energy: Double
    /// The body's joints, when they were found.
    public var pose: Pose?
    /// The photo's size in pixels.
    public var width: Int
    public var height: Int

    public init(body: CGRect?, face: CGRect?, faceQuality: Double = 0, turned: Double = 0, mouthOpen: Double = 0,
                lively: Double = 0, energy: Double = 0, width: Int, height: Int) {
        self.body = body; self.face = face; self.faceQuality = faceQuality; self.turned = turned
        self.mouthOpen = mouthOpen; self.lively = lively; self.energy = energy; self.width = width; self.height = height
    }

    private static func ramp(_ x: Double, from: Double, to: Double) -> Double {
        min(1, max(0, (x - from) / (to - from)))
    }

    /// 0 to 1: the whole face seen, facing the lens. Apple's quality
    /// figure runs low on the small face of somebody on a stage (0 to 0.28
    /// over 61 frames of the home tests), so it is stretched. The turn
    /// comes in steps of 45 degrees: half turned is still a face, a
    /// profile is not.
    public var faceSeen: Double {
        guard face != nil else { return 0 }
        return StageShot.ramp(faceQuality, from: StageShot.dim, to: StageShot.clear)
            * (1 - 0.7 * StageShot.ramp(turned, from: 0.6, to: 1.4))
    }

    /// Face quality that counts as nothing, and as a clear face.
    public static let dim = 0.05
    public static let clear = 0.45

    private var aspect: Double { Double(width) / Double(max(1, height)) }

    /// A 4 to 5 upright cut `tall` high with its top at `top`, kept inside
    /// the photo.
    private func cut(middle: Double, top: Double, tall: Double) -> CGRect {
        var h = min(1, tall)
        var w = h * 0.8 / aspect
        if w > 1 { h /= w; w = 1 }
        return CGRect(x: min(1 - w, max(0, middle - w / 2)), y: min(1 - h, max(0, top)), width: w, height: h)
    }

    /// Chest and face: the face about a quarter of the cut's height, with
    /// air above the head. Vision's face box ends at the brow, so the air
    /// has to hold the hair too.
    public var closeFrame: CGRect? {
        guard let face else { return nil }
        return cut(middle: face.midX, top: face.minY - face.height * 1.33, tall: face.height * 4.1)
    }

    /// The whole body with air around it.
    public var wideFrame: CGRect? {
        guard let body else { return nil }
        return cut(middle: body.midX, top: body.minY - body.height * 0.14, tall: body.height * 1.25)
    }

    public func frame(_ cut: Cut) -> CGRect? { cut == .close ? closeFrame : wideFrame }

    /// Pixels the close cut is high: under about 550 it is mush.
    public var closePixels: Double { (closeFrame?.height ?? 0) * Double(height) }

    public var closeScore: Double {
        guard face != nil else { return 0 }
        // A face that is doing something is worth twice and a half a face
        // that is only talking; the talking one is still a picture.
        let alive = 0.4 + 0.6 * lively
        let sharp = 0.3 + 0.7 * StageShot.ramp(closePixels, from: 510, to: 1250)
        // A blink spoils a calm face; in a laugh the eyes may close.
        let eyes = eyesShut ? 0.5 + 0.5 * lively : 1
        return faceSeen * alive * sharp * eyes * (0.8 + 0.2 * energy)
    }

    /// Is the body inside the photo, not cut off by an edge?
    public var whole: Bool {
        guard let body else { return false }
        return body.minX > 0.01 && body.maxX < 0.99 && body.minY > 0.01 && body.maxY < 0.99
    }

    public var wideScore: Double {
        guard body != nil else { return 0 }
        let face = self.face == nil ? 0.4 : 0.5 + 0.5 * faceSeen
        return (whole ? 1 : 0.6) * face * (0.35 + 0.65 * energy)
    }

    public func score(_ cut: Cut) -> Double { cut == .close ? closeScore : wideScore }
}

public enum StageScorer {
    /// Finds the performer nearest `mark` (0 to 1, top left origin) in an
    /// upright picture and measures them.
    public static func score(_ image: CGImage, mark: Stage = .middle, zoom: Double = 1,
                             width: Int? = nil, height: Int? = nil, neutral: Mien? = nil) throws -> StageShot {
        let humans = VNDetectHumanRectanglesRequest()
        humans.upperBodyOnly = false
        let faces = VNDetectFaceLandmarksRequest()
        let poses = VNDetectHumanBodyPoseRequest()
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up)
        try handler.perform([humans, faces, poses])
        let aspect = Double(image.width) / Double(max(1, image.height))
        func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: 1 - r.maxY, width: r.width, height: r.height) }

        let bodies = (humans.results ?? []).map { flip($0.boundingBox) }
        let seen = (faces.results ?? []).map { flip($0.boundingBox) }
        let body = mark.pick(bodies, faces: seen, at: zoom).map { bodies[$0] }
        var shot = StageShot(body: body, face: nil, width: width ?? image.width, height: height ?? image.height)

        // The performer's face: in the upper part of their body, or with no
        // body found the face nearest the mark.
        let found = faces.results ?? []
        let point = mark.point(at: zoom)
        let face = found.filter { face in
            let box = flip(face.boundingBox)
            guard let body else { return true }
            return body.insetBy(dx: -body.width * 0.15, dy: -body.height * 0.1).contains(CGPoint(x: box.midX, y: box.midY))
                && box.midY < body.minY + body.height * 0.5
        }.min { a, b in
            let p = flip(a.boundingBox), q = flip(b.boundingBox)
            return hypot(p.midX - point.x, p.midY - point.y) < hypot(q.midX - point.x, q.midY - point.y)
        }
        if let face {
            let box = flip(face.boundingBox)
            if body != nil || (abs(box.midX - point.x) <= mark.reach(at: zoom)) {
                shot.face = box
                let quality = VNDetectFaceCaptureQualityRequest()
                quality.inputFaceObservations = [face]
                try? handler.perform([quality])
                shot.faceQuality = Double(quality.results?.first?.faceCaptureQuality ?? 0)
                shot.turned = abs(Double(truncating: face.yaw ?? 0))
                shot.mouthOpen = FaceScorer.mouthShape(face).open
                if let expression = Mien.read(face) {
                    shot.expression = expression
                    shot.lively = expression.lively(against: neutral)
                    shot.eyesShut = expression.shut(against: neutral)
                }
            }
        }
        if let pose = pose(poses.results ?? [], in: body ?? shot.face, aspect: aspect) { shot.energy = pose.energy; shot.pose = pose }
        return shot
    }

    static let names: [(VNHumanBodyPoseObservation.JointName, Pose.Joint)] = [
        (.nose, .nose), (.leftShoulder, .leftShoulder), (.rightShoulder, .rightShoulder),
        (.leftElbow, .leftElbow), (.rightElbow, .rightElbow), (.leftWrist, .leftWrist), (.rightWrist, .rightWrist),
        (.leftHip, .leftHip), (.rightHip, .rightHip), (.leftKnee, .leftKnee), (.rightKnee, .rightKnee),
        (.leftAnkle, .leftAnkle), (.rightAnkle, .rightAnkle),
    ]

    /// The pose that belongs to the body in `box` (0 to 1, top left origin).
    public static func pose(_ found: [VNHumanBodyPoseObservation], in box: CGRect?, aspect: Double) -> Pose? {
        guard let box else { return nil }
        let wide = box.insetBy(dx: -box.width * 0.3, dy: -box.height * 0.15)
        var best: (pose: Pose, inside: Int)?
        for observation in found {
            var joints: [Pose.Joint: CGPoint] = [:]
            for (theirs, ours) in names {
                guard let point = try? observation.recognizedPoint(theirs), point.confidence > 0.2 else { continue }
                joints[ours] = CGPoint(x: point.location.x, y: 1 - point.location.y)
            }
            let inside = joints.values.filter { wide.contains($0) }.count
            guard inside >= 4, inside * 2 >= joints.count else { continue }
            if inside > (best?.inside ?? 0) { best = (Pose(joints: joints, aspect: aspect), inside) }
        }
        return best?.pose
    }
}
