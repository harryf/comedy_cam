import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Finishes a photo so it looks like a night at a comedy club, not a photo
/// shoot: faces readable, the room still dark, warm light, a little grain left.
public enum LookEngine {
    public static let context = CIContext(options: [.cacheIntermediates: false])

    /// Where to cut: in on the faces worth showing, crowd kept behind them,
    /// faces above the middle so a headline fits underneath. Same shape as
    /// the photo. Nil when the photo is better left whole.
    public static func cropRect(faces: [FaceBox], smallest: Double = 0.6) -> CGRect? {
        guard let best = faces.map(\.worth).max(), best > 0 else { return nil }
        let leads = faces.filter { $0.worth >= best * 0.4 }
        let tallest = leads.map(\.h).max() ?? 0
        // The lead face should be about a seventh of the picture's height.
        let side = min(1, max(smallest, tallest / 0.15))
        guard side < 0.9 else { return nil }
        let left = leads.map(\.x).min()!, right = leads.map { $0.x + $0.w }.max()!
        let top = leads.map(\.y).min()!, bottom = leads.map { $0.y + $0.h }.max()!
        let width = max(side, min(1, (right - left) * 1.25))
        let height = max(width, min(1, (bottom - top) * 1.6))
        let size = min(1, max(width, height))
        guard size < 0.9 else { return nil }
        let cx = (left + right) / 2, cy = (top + bottom) / 2
        let x = min(1 - size, max(0, cx - size / 2))
        let y = min(1 - size, max(0, cy - size * 0.42))
        return CGRect(x: x, y: y, width: size, height: size)
    }

    /// Mean brightness of the lead faces, 0 to 1, or nil without faces.
    public static func faceBrightness(_ image: CIImage, faces: [FaceBox]) -> Double? {
        let leads = faces.sorted { $0.worth > $1.worth }.prefix(3)
        guard !leads.isEmpty else { return nil }
        let extent = image.extent
        var total = 0.0
        for face in leads {
            let box = CGRect(x: extent.minX + face.x * extent.width,
                             y: extent.minY + (1 - face.y - face.h) * extent.height,
                             width: face.w * extent.width, height: face.h * extent.height)
            guard let average = CIFilter(name: "CIAreaAverage", parameters: [
                kCIInputImageKey: image, kCIInputExtentKey: CIVector(cgRect: box),
            ])?.outputImage else { continue }
            var pixel = [UInt8](repeating: 0, count: 4)
            context.render(average, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                           format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
            total += (0.299 * Double(pixel[0]) + 0.587 * Double(pixel[1]) + 0.114 * Double(pixel[2])) / 255
        }
        return total / Double(leads.count)
    }

    /// Turns a photo level and cuts it back to a rectangle of its own shape.
    /// `degrees`: how far the phone was turned clockwise, seen from behind.
    public static func straighten(_ image: CIImage, degrees: Double) -> CIImage {
        let e = image.extent
        guard degrees != 0, e.width > 0, e.height > 0 else { return image }
        let s = Level.scale(width: e.width, height: e.height, degrees: degrees)
        let turn = CGAffineTransform(translationX: -e.midX, y: -e.midY)
            .concatenating(CGAffineTransform(rotationAngle: -degrees * .pi / 180))
        let rect = CGRect(x: -e.width * s / 2, y: -e.height * s / 2, width: e.width * s, height: e.height * s).integral
        return image.transformed(by: turn).cropped(to: rect)
            .transformed(by: CGAffineTransform(translationX: -rect.minX, y: -rect.minY))
    }

    /// Applies a look. `image` is upright; face boxes are 0 to 1, top left origin.
    /// `tilt`: how crooked the phone stood; taken out when the look crops.
    /// `frame`: where to cut, for a photo that knows it (comedian mode);
    /// without one the cut is worked out from the faces.
    public static func render(_ image: CIImage, faces: [FaceBox], iso: Double?, look: Look, tilt: Double? = nil,
                              frame: Frame? = nil) -> CIImage {
        var image = image, faces = faces
        let lean = look.crop ? Level.fix(tilt) : 0
        if lean != 0 {
            faces = Level.straighten(faces, degrees: lean, width: image.extent.width, height: image.extent.height)
            image = straighten(image, degrees: lean)
        }
        var out = image
        if look.crop, let cut = frame?.rect ?? cropRect(faces: faces) {
            let e = image.extent
            let rect = CGRect(x: e.minX + cut.minX * e.width, y: e.minY + (1 - cut.maxY) * e.height,
                              width: cut.width * e.width, height: cut.height * e.height).integral
            out = out.cropped(to: rect).transformed(by: CGAffineTransform(translationX: -rect.minX, y: -rect.minY))
        }
        guard look.preset != .none else {
            return look.exposure == 0 ? out : out.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: look.exposure])
        }
        let k = min(1, max(0, look.strength))

        // High ISO in a dark room: calm the colour speckle, keep some grain.
        let noisy = min(1, max(0, ((iso ?? 800) - 400) / 2800))
        out = out.applyingFilter("CINoiseReduction", parameters: [
            "inputNoiseLevel": 0.01 + 0.03 * noisy * k, "inputSharpness": 0.5,
        ])

        // Bring the faces to a readable level, never to daylight.
        var stops = look.exposure
        if let level = faceBrightness(image, faces: faces), level > 0.01, level < 0.26 || level > 0.45 {
            stops += min(1.2, max(-0.5, log2(0.33 / level))) * k
        }
        if stops != 0 { out = out.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: stops]) }

        switch look.preset {
        case .clean, .none:
            break
        case .club:
            // Warm stage light, deeper blacks, the edges fall away.
            out = out.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 1 + 0.035 * k, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: 1 + 0.01 * k, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 1 - 0.05 * k, w: 0),
            ])
            out = curve(out, k)
            out = out.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1 + 0.03 * k])
            out = vignette(out, 0.9 * k)
        case .mono:
            out = out.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1 - k])
            out = curve(out, k * 1.2)
            out = vignette(out, 0.8 * k)
        }
        return out.cropped(to: out.extent.intersection(CGRect(origin: .zero, size: out.extent.size)))
    }

    private static func curve(_ image: CIImage, _ k: Double) -> CIImage {
        image.applyingFilter("CIToneCurve", parameters: [
            "inputPoint0": CIVector(x: 0, y: 0),
            "inputPoint1": CIVector(x: 0.25, y: 0.25 - 0.045 * k),
            "inputPoint2": CIVector(x: 0.5, y: 0.5 + 0.01 * k),
            "inputPoint3": CIVector(x: 0.75, y: 0.75 + 0.03 * k),
            "inputPoint4": CIVector(x: 1, y: 1),
        ])
    }

    private static func vignette(_ image: CIImage, _ amount: Double) -> CIImage {
        let e = image.extent
        return image.applyingFilter("CIVignetteEffect", parameters: [
            kCIInputCenterKey: CIVector(x: e.midX, y: e.midY + e.height * 0.05),
            kCIInputRadiusKey: max(e.width, e.height) * 0.62,
            kCIInputIntensityKey: 0.45 * amount,
            "inputFalloff": 0.55,
        ])
    }

    /// The finished photo as a JPEG that carries where, when and what:
    /// keywords, a caption and the place, readable by Photos and Finder.
    public static func export(_ original: Data, photo: PhotoRecord, show: ShowRecord, longEdge: CGFloat? = nil) -> Data? {
        guard let source = CGImageSourceCreateWithData(original as CFData, nil),
              var image = CIImage(data: original, options: [.applyOrientationProperty: true]) else { return nil }
        let before = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
        let exif = before[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let iso = (exif?[kCGImagePropertyExifISOSpeedRatings] as? [Double])?.first
        image = render(image, faces: photo.faces, iso: iso, look: show.look(for: photo), tilt: photo.tilt, frame: photo.frame)
        if let longEdge, max(image.extent.width, image.extent.height) > longEdge {
            let scale = longEdge / max(image.extent.width, image.extent.height)
            image = image.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: scale])
        }
        guard let cg = context.createCGImage(image, from: image.extent, format: .RGBA8,
                                             colorSpace: CGColorSpace(name: CGColorSpace.sRGB)) else { return nil }

        var properties: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.92]
        if let exif { properties[kCGImagePropertyExifDictionary] = exif.filter {
            $0.key != kCGImagePropertyExifPixelXDimension && $0.key != kCGImagePropertyExifPixelYDimension
        } }
        let caption = Self.caption(photo: photo, show: show)
        var tiff = (before[kCGImagePropertyTIFFDictionary] as? [CFString: Any]) ?? [:]
        tiff[kCGImagePropertyTIFFOrientation] = 1
        tiff[kCGImagePropertyTIFFImageDescription] = caption
        tiff[kCGImagePropertyTIFFArtist] = "IN YOUR FACE Comedy"
        properties[kCGImagePropertyTIFFDictionary] = tiff
        properties[kCGImagePropertyOrientation] = 1
        properties[kCGImagePropertyIPTCDictionary] = [
            kCGImagePropertyIPTCKeywords: keywords(photo: photo, show: show),
            kCGImagePropertyIPTCCaptionAbstract: caption,
            kCGImagePropertyIPTCCredit: "IN YOUR FACE Comedy",
            kCGImagePropertyIPTCSubLocation: show.place ?? "",
        ] as [CFString: Any]
        if let lat = show.latitude, let lon = show.longitude {
            properties[kCGImagePropertyGPSDictionary] = [
                kCGImagePropertyGPSLatitude: abs(lat), kCGImagePropertyGPSLatitudeRef: lat >= 0 ? "N" : "S",
                kCGImagePropertyGPSLongitude: abs(lon), kCGImagePropertyGPSLongitudeRef: lon >= 0 ? "E" : "W",
            ] as [CFString: Any]
        }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, cg, properties as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    public static func keywords(photo: PhotoRecord, show: ShowRecord) -> [String] {
        var words = ["IN YOUR FACE Comedy", "Comedy Cam", show.kind.subject]
        if photo.laughing > 0 { words.append("laughing") }
        if photo.laughing >= 3 { words.append("big laugh") }
        if photo.byHand { words.append("by hand") }
        if show.kind == .comedian { words.append(Roster.label(photo)) }
        if let act = photo.act {
            words.append(act.name)
            if !act.handle.isEmpty { words.append("@" + act.handle) }
        }
        if let cut = photo.cut { words.append(cut.rawValue) }
        if let cue = photo.cue, cue != .hand { words.append(cue.rawValue) }
        if let position = photo.position { words.append("position \(position)") }
        if let place = show.place, !place.isEmpty { words.append(place) }
        if let title = show.title, !title.isEmpty { words.append(title) }
        return words
    }

    public static func caption(photo: PhotoRecord, show: ShowRecord) -> String {
        let time = DateFormatter()
        time.dateFormat = "d MMM yyyy HH:mm"
        var parts = [show.kind.captionLead]
        if let title = show.title, !title.isEmpty { parts.append(title) }
        if let place = show.place, !place.isEmpty { parts.append(place) }
        parts.append(time.string(from: photo.taken))
        if show.kind == .comedian {
            parts.append(([photo.act?.credit ?? Roster.label(photo.who)] + (photo.cut.map { [$0.rawValue] } ?? [])).joined(separator: " "))
        } else if !photo.byHand {
            parts.append("laugh \(photo.laugh), \(photo.laughing) laughing, score \(String(format: "%.2f", photo.score))")
        }
        if show.kind != .comedian, let act = photo.act { parts.append("on stage: " + act.credit) }
        return parts.joined(separator: ", ")
    }
}
