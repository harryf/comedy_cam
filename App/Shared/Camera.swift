import AVFoundation
import UIKit
import Vision

enum CameraError: Error {
    case noCamera, cannotAddInput, cannotAddOutput, noPhotoData, notRunning
}

/// Owns the capture session and takes stills on demand. Uses the phone's
/// combined back camera, so zoom runs from 0.5x to the telephoto on one
/// device and the phone picks the lens. All session work is on one queue.
final class Camera: NSObject, @unchecked Sendable, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let frames = AVCaptureVideoDataOutput()
    private let queue = DispatchQueue(label: "comedycam.session")
    private let frameQueue = DispatchQueue(label: "comedycam.frames")
    private var device: AVCaptureDevice?
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private var waiting: [Int64: PhotoWaiter] = [:]
    private var configured = false

    // Face sampling for the automatic zoom. Touched on frameQueue only.
    private var sampling = false
    /// Counts the looks at the crowd, so a look that was called off cannot
    /// switch off the one that followed it. Touched on `queue` only.
    private var look = 0
    private var seen: [CGRect] = []
    private var frameCount = 0

    // A mode that follows its subject looks at frames all through the show.
    /// Touched on frameQueue only.
    private var onFrame: (@Sendable (CVPixelBuffer, CGImagePropertyOrientation) -> Void)?
    private var every = 5
    /// Touched on `queue` only.
    private var watching = false

    // A small picture of the room now and then, for learning after the show.
    /// Touched on frameQueue only.
    private var onStill: (@Sendable (CVPixelBuffer, CGImagePropertyOrientation) -> Void)?
    private var stillEvery = 5.0
    private var lastStill = 0.0
    /// Touched on `queue` only.
    private var tapping = false

    /// The live picture on the screen, for turning taps into places in the
    /// picture and back. Main thread only.
    weak var preview: AVCaptureVideoPreviewLayer?

    private static func backCamera() -> AVCaptureDevice? {
        for type in [AVCaptureDevice.DeviceType.builtInTripleCamera, .builtInDualWideCamera, .builtInWideAngleCamera] {
            if let found = AVCaptureDevice.default(type, for: .video, position: .back) { return found }
        }
        return nil
    }

    /// Zoom factor of the device that the Camera app calls 1x.
    private static func base(_ device: AVCaptureDevice) -> CGFloat {
        guard device.constituentDevices.first?.deviceType == .builtInUltraWideCamera,
              let first = device.virtualDeviceSwitchOverVideoZoomFactors.first else { return 1 }
        return CGFloat(truncating: first)
    }

    /// What this phone's lenses can do, as the phone reports it.
    static func lenses() -> Lenses {
        guard let device = backCamera() else { return .plain }
        return Lenses(switches: device.virtualDeviceSwitchOverVideoZoomFactors.map { Double(truncating: $0) },
                      crops: device.activeFormat.secondaryNativeResolutionZoomFactors.map { Double($0) },
                      widest: device.constituentDevices.first?.deviceType == .builtInUltraWideCamera)
    }

    /// The zoom steps worth offering, as the Camera app would print them:
    /// every zoom that is sharp on this phone.
    static func zoomStops() -> [Double] {
        return lenses().stops
    }

    static func allowed() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }

    func start(zoom: Double) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    if !self.configured { try self.configure() }
                    if !self.session.isRunning { self.session.startRunning() }
                    self.applyZoom(zoom)
                    done.resume()
                } catch {
                    done.resume(throwing: error)
                }
            }
        }
    }

    /// How long the last stop of the session took, in seconds.
    private(set) var stopTook: Double?

    func stop() {
        queue.async {
            let from = Date()
            if self.session.isRunning { self.session.stopRunning() }
            self.stopTook = Date().timeIntervalSince(from)
        }
        // A shot the camera never answers must not keep Stop waiting.
        queue.asyncAfter(deadline: .now() + 1.5) {
            guard !self.session.isRunning else { return }
            let left = self.waiting.values
            self.waiting = [:]
            left.forEach { $0.give(.failure(CameraError.notRunning)) }
        }
    }

    /// The picture on the screen on or off. On the session's queue, behind
    /// a start or a stop: the screen's thread must never wait for those.
    func showPreview(_ live: Bool) {
        queue.async {
            guard let connection = self.preview?.connection, connection.isEnabled != live else { return }
            connection.isEnabled = live
        }
    }

    private func onQueue<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { done in queue.async { done.resume(returning: work()) } }
    }

    func setZoom(_ zoom: Double) {
        queue.async { self.applyZoom(zoom) }
    }

    /// How far the sensor's picture is turned clockwise to stand upright.
    var angle: Int { Int((rotation?.videoRotationAngleForHorizonLevelCapture ?? 90).rounded()) }

    /// A place on the screen as a place in the sensor's picture, 0 to 1.
    func native(fromScreen point: CGPoint) -> CGPoint? {
        preview.map { $0.captureDevicePointConverted(fromLayerPoint: point) }
    }

    /// A part of the sensor's picture as a rectangle on the screen.
    func screen(native rect: CGRect) -> CGRect? {
        preview.map { $0.layerRectConverted(fromMetadataOutputRect: rect) }
    }

    /// Focus and exposure follow this place in the sensor's picture.
    func pointAt(_ native: CGPoint) {
        queue.async {
            guard let device = self.device, (try? device.lockForConfiguration()) != nil else { return }
            if device.isFocusPointOfInterestSupported {
                device.focusPointOfInterest = native
                if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            }
            if device.isExposurePointOfInterestSupported {
                device.exposurePointOfInterest = native
                if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
            }
            device.unlockForConfiguration()
        }
    }

    /// The slowest shutter allowed: 60 is 1/60 s.
    func setShutter(_ part: Int32) {
        queue.async {
            guard let device = self.device, (try? device.lockForConfiguration()) != nil else { return }
            let quick = CMTime(value: 1, timescale: part)
            let format = device.activeFormat
            if quick >= format.minExposureDuration, quick <= format.maxExposureDuration {
                device.activeMaxExposureDuration = quick
            }
            device.unlockForConfiguration()
        }
    }

    /// The largest photo the camera gives that is no wider than `most`
    /// pixels. Photos stay as they were when the camera has nothing between.
    /// `then` hears the widths on offer and the one now in use, for the log.
    func setPhotoWidth(_ most: Int32, then: @escaping @Sendable (_ offered: [Int], _ used: Int) -> Void) {
        queue.async {
            guard let device = self.device else { return }
            let sizes = device.activeFormat.supportedMaxPhotoDimensions.sorted { $0.width < $1.width }
            if let size = sizes.last(where: { $0.width <= most }) ?? sizes.first,
               size.width != self.output.maxPhotoDimensions.width {
                self.session.beginConfiguration()
                self.output.maxPhotoDimensions = size
                self.session.commitConfiguration()
            }
            then(sizes.map { Int($0.width) }, Int(self.output.maxPhotoDimensions.width))
        }
    }

    /// Hands every `n`th frame of the live picture to `look`, on the
    /// camera's frame thread, until `unwatch`.
    func watch(every n: Int, _ look: @escaping @Sendable (CVPixelBuffer, CGImagePropertyOrientation) -> Void) {
        queue.async {
            self.watching = true
            self.frameQueue.sync { self.every = max(1, n); self.onFrame = look }
            self.frames.connection(with: .video)?.isEnabled = true
        }
    }

    func unwatch() {
        queue.async {
            self.watching = false
            let sampling = self.frameQueue.sync { () -> Bool in self.onFrame = nil; return self.sampling }
            if !sampling, !self.tapping { self.frames.connection(with: .video)?.isEnabled = false }
        }
    }

    /// Hands a frame of the live picture to `keep` every `seconds`, on the
    /// camera's frame thread, until `untap`.
    func tap(every seconds: Double, _ keep: @escaping @Sendable (CVPixelBuffer, CGImagePropertyOrientation) -> Void) {
        queue.async {
            self.tapping = true
            self.frameQueue.sync { self.stillEvery = seconds; self.lastStill = 0; self.onStill = keep }
            self.frames.connection(with: .video)?.isEnabled = true
        }
    }

    func untap() {
        queue.async {
            self.tapping = false
            let sampling = self.frameQueue.sync { () -> Bool in self.onStill = nil; return self.sampling }
            if !sampling, !self.watching { self.frames.connection(with: .video)?.isEnabled = false }
        }
    }

    private func applyZoom(_ zoom: Double) {
        guard let device else { return }
        let wanted = CGFloat(zoom) * Self.base(device)
        let factor = min(device.maxAvailableVideoZoomFactor, max(device.minAvailableVideoZoomFactor, wanted))
        do {
            try device.lockForConfiguration()
            device.videoZoomFactor = factor
            device.unlockForConfiguration()
        } catch {
            // Stays at the zoom it had.
        }
    }

    private func configure() throws {
        guard let device = Self.backCamera() else { throw CameraError.noCamera }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo

        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else { throw CameraError.cannotAddInput }
        session.addInput(input)
        guard session.canAddOutput(output) else { throw CameraError.cannotAddOutput }
        session.addOutput(output)
        output.maxPhotoQualityPrioritization = .balanced
        output.maxPhotoDimensions = Self.photoSize(for: device)
        if output.isZeroShutterLagSupported { output.isZeroShutterLagEnabled = true }
        if output.isResponsiveCaptureSupported { output.isResponsiveCaptureEnabled = true }
        if output.isFastCapturePrioritizationSupported { output.isFastCapturePrioritizationEnabled = true }

        // Frames are only looked at while the zoom is being worked out, or
        // all through the show in a mode that follows its subject.
        frames.alwaysDiscardsLateVideoFrames = true
        frames.setSampleBufferDelegate(self, queue: frameQueue)
        if session.canAddOutput(frames) {
            session.addOutput(frames)
            frames.connection(with: .video)?.isEnabled = false
        }

        tune(device)
        self.device = device
        rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
        configured = true
    }

    /// About 12 megapixels: sharp enough for a 1080 px card after a hard crop,
    /// quick enough for three shots a second.
    private static func photoSize(for device: AVCaptureDevice) -> CMVideoDimensions {
        let sizes = device.activeFormat.supportedMaxPhotoDimensions.sorted { $0.width < $1.width }
        return sizes.first { $0.width >= 4000 } ?? sizes.last ?? CMVideoDimensions(width: 4032, height: 3024)
    }

    /// A dark room and laughing people: keep the shutter quick so faces stay
    /// sharp, and run the sensor slower to spare the battery. Focus and
    /// exposure follow faces by themselves (the system default).
    private func tune(_ device: AVCaptureDevice) {
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            let quick = CMTime(value: 1, timescale: 60)
            let format = device.activeFormat
            if quick >= format.minExposureDuration, quick <= format.maxExposureDuration {
                device.activeMaxExposureDuration = quick
            }
            if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
            // A phone whose aperture moves: the system may close it for a
            // group of faces, a page of text or a point of light. Shows are
            // dark and want the light, so only the signals that help a
            // moving person under stage lamps stay on.
            if #available(iOS 27.0, *) {
                let offered = device.supportedExposureSignals
                if !offered.isEmpty {
                    device.automaticallyEnablesExposureSignals = false
                    device.enabledExposureSignals = offered.intersection([.subjectMotion, .flicker])
                }
            }
            if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            if format.videoSupportedFrameRateRanges.contains(where: { $0.minFrameRate <= 15 && $0.maxFrameRate >= 15 }) {
                let slow = CMTime(value: 1, timescale: 15)
                device.activeVideoMinFrameDuration = slow
                device.activeVideoMaxFrameDuration = slow
            }
        } catch {
            // The defaults still take pictures.
        }
    }

    /// What this phone's camera offers and what the app has set, for the
    /// self-test: a new phone may have lenses and controls we do not use.
    func gear() async -> [String] {
        await onQueue { [self] in
            guard let device else { return ["no camera open"] }
            func two(_ x: Double) -> String { "\((x * 100).rounded() / 100)" }
            var lines: [String] = []
            let format = device.activeFormat
            let size = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            lines.append("device \(device.deviceType.rawValue), base \(two(Double(Self.base(device)))), zoom \(two(Double(device.minAvailableVideoZoomFactor))) to \(two(Double(device.maxAvailableVideoZoomFactor))), now \(two(Double(device.videoZoomFactor))), lens switches at \(device.virtualDeviceSwitchOverVideoZoomFactors.map { two(Double(truncating: $0)) })")
            for lens in device.constituentDevices {
                let widest = lens.formats.flatMap { $0.supportedMaxPhotoDimensions }.map { Int($0.width) }.max() ?? 0
                var line = "lens \(lens.deviceType.rawValue): f/\(two(Double(lens.lensAperture))), photos up to \(widest) px wide"
                if #available(iOS 27.0, *) {
                    let stops = Set(lens.formats.flatMap { [$0.minLensAperture, $0.maxLensAperture] }).sorted()
                    line += ", aperture range \(stops.map { two(Double($0)) })"
                }
                lines.append(line)
            }
            lines.append("sharp crops: this format \(format.secondaryNativeResolutionZoomFactors.map { two(Double($0)) }), upscaled past \(two(Double(format.videoZoomFactorUpscaleThreshold))); per lens \(device.constituentDevices.map { lens in "\(lens.deviceType.rawValue.replacingOccurrences(of: "AVCaptureDeviceTypeBuiltIn", with: "")) \(Set(lens.formats.flatMap { $0.secondaryNativeResolutionZoomFactors }).sorted().map { two(Double($0)) })" })")
            lines.append("format \(size.width)x\(size.height), photo widths \(format.supportedMaxPhotoDimensions.map { Int($0.width) }), in use \(output.maxPhotoDimensions.width), ISO \(Int(format.minISO)) to \(Int(format.maxISO)), shutter \(two(format.minExposureDuration.seconds * 1000)) to \(two(format.maxExposureDuration.seconds * 1000)) ms, longest set \(two(device.activeMaxExposureDuration.seconds * 1000)) ms")
            lines.append("now: lens in use \(device.activePrimaryConstituent?.deviceType.rawValue ?? "?"), f/\(two(Double(device.lensAperture))), ISO \(Int(device.iso)), shutter \(two(device.exposureDuration.seconds * 1000)) ms")
            if #available(iOS 27.0, *) {
                lines.append("aperture: format \(two(Double(format.minLensAperture))) to \(two(Double(format.maxLensAperture))), default \(two(Double(format.defaultLensAperture))), moved by the system \(device.automaticallyAdjustsLensAperture)")
                lines.append("exposure signals: offered \(device.supportedExposureSignals.map(\.rawValue).sorted()), on \(device.enabledExposureSignals.map(\.rawValue).sorted()), active \(device.activeExposureSignals.map(\.rawValue).sorted()), chosen by the system \(device.automaticallyEnablesExposureSignals)")
            } else {
                lines.append("aperture: this iOS has no aperture control")
            }
            if #available(iOS 18.0, *) { lines.append("shutter sound: can be switched off \(output.isShutterSoundSuppressionSupported)") }
            lines.append("photo output: zero shutter lag \(output.isZeroShutterLagSupported)/\(output.isZeroShutterLagEnabled), responsive \(output.isResponsiveCaptureSupported)/\(output.isResponsiveCaptureEnabled), fast capture \(output.isFastCapturePrioritizationSupported)/\(output.isFastCapturePrioritizationEnabled), deferred \(output.isAutoDeferredPhotoDeliverySupported)/\(output.isAutoDeferredPhotoDeliveryEnabled), quality up to \(output.maxPhotoQualityPrioritization.rawValue)")
            lines.append("focus: face driven \(device.isFaceDrivenAutoFocusEnabled), exposure face driven \(device.isFaceDrivenAutoExposureEnabled), low light boost \(device.isLowLightBoostSupported)")
            return lines
        }
    }

    /// What this phone's camera can do and what the app set, for the
    /// show's settings line.
    var kit: [String: Any] {
        let lenses = Self.lenses()
        var facts: [String: Any] = ["zoom_stops": lenses.stops, "zoom_reach": lenses.reach]
        if #available(iOS 18.0, *) { facts["shutter_sound_off"] = output.isShutterSoundSuppressionSupported }
        guard let device else { return facts }
        facts["f_number"] = (Double(device.lensAperture) * 100).rounded() / 100
        if #available(iOS 27.0, *) {
            let format = device.activeFormat
            facts["f_range"] = [Double(format.minLensAperture), Double(format.maxLensAperture)].map { ($0 * 100).rounded() / 100 }
            facts["exposure_signals"] = device.enabledExposureSignals.map { $0.rawValue.replacingOccurrences(of: "AVCaptureDeviceExposureSignal", with: "") }.sorted()
        }
        return facts
    }

    /// The room's light as the camera sees it now.
    /// For the self-test: where the lens stands and how the exposure sits.
    var sight: String {
        guard let device else { return "no camera open" }
        let lens = device.activePrimaryConstituent?.deviceType.rawValue.replacingOccurrences(of: "AVCaptureDeviceTypeBuiltIn", with: "") ?? "?"
        return "lens \(lens), zoom factor \((Double(device.videoZoomFactor) * 100).rounded() / 100), f/\((Double(device.lensAperture) * 100).rounded() / 100), exposure off by \((Double(device.exposureTargetOffset) * 100).rounded() / 100) stops, bias \(device.exposureTargetBias), mode \(device.exposureMode.rawValue)"
    }

    var light: (iso: Double, shutter: Double) {
        guard let device else { return (0, 0) }
        return (Double(device.iso), device.exposureDuration.seconds)
    }

    /// Watches the picture for a while and returns every face box seen,
    /// 0 to 1 in the upright frame.
    /// Ends early when its task is cancelled; the caller then drops the result.
    func watchFaces(seconds: Double) async -> [CGRect] {
        let mine = await onQueue { () -> Int in
            self.look += 1
            self.frames.connection(with: .video)?.isEnabled = true
            self.frameQueue.sync { self.seen = []; self.frameCount = 0; self.sampling = true }
            return self.look
        }
        try? await Task.sleep(for: .seconds(seconds))
        return await onQueue { () -> [CGRect] in
            guard self.look == mine else { return [] }
            let found = self.frameQueue.sync { () -> [CGRect] in self.sampling = false; return self.seen }
            if !self.watching, !self.tapping { self.frames.connection(with: .video)?.isEnabled = false }
            return found
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard sampling || onFrame != nil || onStill != nil else { return }
        frameCount += 1
        guard let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let orientation: CGImagePropertyOrientation
        switch angle {
        case 0: orientation = .up
        case 180: orientation = .down
        case 270: orientation = .left
        default: orientation = .right
        }
        if let onFrame, frameCount % every == 0 { onFrame(pixels, orientation) }
        if let onStill {
            let now = CACurrentMediaTime()
            if now - lastStill >= stillEvery {
                lastStill = now
                onStill(pixels, orientation)
            }
        }
        // About one look a second at 15 frames a second.
        guard sampling, frameCount % 15 == 1 else { return }
        let request = VNDetectFaceRectanglesRequest()
        try? VNImageRequestHandler(cvPixelBuffer: pixels, orientation: orientation).perform([request])
        seen += (request.results ?? []).map(\.boundingBox)
    }

    /// Takes one still and hands back the HEIC data. `quick`: the camera
    /// is asked for speed before polish, for a burst on a lit stage.
    func shoot(quick: Bool = false) async throws -> Data {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Data, Error>) in
            queue.async {
                guard self.session.isRunning else { done.resume(throwing: CameraError.notRunning); return }
                let settings: AVCapturePhotoSettings
                if self.output.availablePhotoCodecTypes.contains(.hevc) {
                    settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc])
                } else {
                    settings = AVCapturePhotoSettings()
                }
                settings.flashMode = .off
                // A show must hear nothing from the phone, whatever the ring setting says.
                if #available(iOS 18.0, *), self.output.isShutterSoundSuppressionSupported {
                    settings.isShutterSoundSuppressionEnabled = true
                }
                settings.photoQualityPrioritization = quick ? .speed : .balanced
                settings.maxPhotoDimensions = self.output.maxPhotoDimensions
                if let connection = self.output.connection(with: .video), let rotation = self.rotation {
                    let angle = rotation.videoRotationAngleForHorizonLevelCapture
                    if connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
                }
                let id = settings.uniqueID
                let waiter = PhotoWaiter { [self] result in
                    self.queue.async { self.waiting[id] = nil }
                    done.resume(with: result)
                }
                self.waiting[id] = waiter
                self.output.capturePhoto(with: settings, delegate: waiter)
            }
        }
    }
}

/// One per shot: the photo output keeps its delegate only weakly.
/// Answers once, whoever asks first: the camera, or Stop giving up on it.
private final class PhotoWaiter: NSObject, AVCapturePhotoCaptureDelegate {
    private let finish: (Result<Data, Error>) -> Void
    private let lock = NSLock()
    private var answered = false
    private var data: Data?

    init(finish: @escaping (Result<Data, Error>) -> Void) { self.finish = finish }

    func give(_ result: Result<Data, Error>) {
        lock.lock()
        let first = !answered
        answered = true
        lock.unlock()
        if first { finish(result) }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if error == nil { data = photo.fileDataRepresentation() }
    }

    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        if let error {
            give(.failure(error))
        } else if let data {
            give(.success(data))
        } else {
            give(.failure(CameraError.noPhotoData))
        }
    }
}
