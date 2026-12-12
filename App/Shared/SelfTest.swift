import AVFoundation
import CoreImage
import Foundation
import UIKit

/// A run without hands, for checks from the Mac: launch the app with
/// `-selftest` and it starts a show, stops it a few seconds in and prints how
/// long the screen stood still. The console of `devicectl ... launch
/// --console` shows the lines.
@MainActor
enum SelfTest {
    static var wanted: Bool { CommandLine.arguments.contains("-selftest") }

    /// What the live picture's layer is doing, for when the screen is black.
    static func look(_ show: Show) -> String {
        guard let layer = show.camera.preview else { return "no preview layer" }
        var link = "none"
        if let wire = layer.connection {
            link = "enabled \(wire.isEnabled) active \(wire.isActive) angle \(Int(wire.videoRotationAngle))"
        }
        let size = "\(Int(layer.bounds.width)) x \(Int(layer.bounds.height))"
        let running = layer.session?.isRunning ?? false
        // Every layer above it: one that is hidden or see-through hides the picture.
        var chain: [String] = []
        var up = layer.superlayer
        while let current = up {
            if current.isHidden || current.opacity < 1 { chain.append("\(type(of: current)) hidden \(current.isHidden) opacity \(current.opacity)") }
            up = current.superlayer
        }
        return "layer \(size), hidden \(layer.isHidden), opacity \(layer.opacity), in a view \(layer.superlayer != nil), session set \(layer.session != nil), running \(running), drawing \(layer.isPreviewing), link \(link), dimmed above: \(chain), light \(show.camera.light)"
    }

    static func run(_ show: Show) async {
        let dog = Watchdog()
        dog.start()
        try? await Task.sleep(for: .seconds(1))
        // `-selftest probe`: no show at all, one camera call at a time.
        if CommandLine.arguments.contains("probe") {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let filmed = scenes.contains { $0.screen.isCaptured }
            let front = UIApplication.shared.applicationState == .active
            say("probe app in front \(front), screen being recorded or mirrored \(filmed), camera allowed \(AVCaptureDevice.authorizationStatus(for: .video) == .authorized), protected data open \(UIApplication.shared.isProtectedDataAvailable)")
            if CommandLine.arguments.contains("cams") {
                await Probe.cams()
                say("done")
                exit(0)
            }
            await Probe.go()
            say("done")
            exit(0)
        }
        // `-selftest timer [address]`: no show; looks for the Stage Timer on
        // the WiFi, asks it once and prints what came back.
        if let at = CommandLine.arguments.firstIndex(of: "timer") {
            let timer = show.timer
            say("timer switched on \(timer.on), link \(timer.link.rawValue), an address is stored \(!timer.address.isEmpty)")
            var place = CommandLine.arguments.dropFirst(at + 1).first.flatMap(TimerAddress.parse)
            switch await Finder.find(seconds: 8) {
            case .found(let found):
                say("timer on the WiFi: found at \(found)")
                place = place ?? found
            case .refused: say("timer on the WiFi: iOS refused (local network access is off)")
            case .nothing: say("timer on the WiFi: nothing found in 8 s")
            }
            if let place = place ?? (timer.address.isEmpty ? nil : timer.address) {
                say("timer asked at \(place): \(await timer.probe(place))")
            } else {
                say("timer: no address to ask")
            }
            say("done")
            exit(0)
        }
        // `-selftest comedian` runs the other mode; the setting is put back.
        let usual = show.mode
        if CommandLine.arguments.contains("comedian") { show.mode = .comedian }
        if CommandLine.arguments.contains("crowd") { show.mode = .crowd }
        // `-selftest comedian aim`: aim first, then Start with the usual
        // count, the way a hand does it. Prints what the screen is in.
        if CommandLine.arguments.contains("aim") {
            // Through the welcome screen, the way a hand does it.
            say("welcome: chosen \(show.chosen)")
            // `back`: in as crowd, aim-less, out again, in as comedian: the
            // way round that makes a second show screen.
            if CommandLine.arguments.contains("back") {
                show.enter(.crowd)
                try? await Task.sleep(for: .seconds(1.5))
                show.leave()
                try? await Task.sleep(for: .seconds(1.5))
                show.enter(.comedian)
                try? await Task.sleep(for: .seconds(1.5))
                await show.aim()
                try? await Task.sleep(for: .seconds(2))
                say("first aim: \(look(show))")
                show.leave()
                try? await Task.sleep(for: .seconds(1.5))
                say("left: aiming \(show.aiming), chosen \(show.chosen)")
            }
            show.enter(.comedian)
            try? await Task.sleep(for: .seconds(1.5))
            say("before aim: \(look(show))")
            if CommandLine.arguments.contains("mic") {
                let audio = AVAudioSession.sharedInstance()
                try? audio.setCategory(.record, mode: .measurement, options: [])
                try? audio.setActive(true)
                say("mic: audio session on")
            }
            await show.aim()
            try? await Task.sleep(for: .seconds(2))
            say("while aiming: \(look(show))")
            say("lens: \(show.camera.sight), zoom setting \(show.zoom), zoom now \(show.zoomNow)")
            // One frame of what the camera sees, for the Mac to look at.
            let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("sharp")
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appendingPathComponent("aim.jpg")
            try? FileManager.default.removeItem(at: file)
            show.camera.tap(every: 0.5) { pixels, orientation in
                let image = CIImage(cvPixelBuffer: pixels).oriented(orientation)
                if let space = CGColorSpace(name: CGColorSpace.sRGB), let data = CIContext().jpegRepresentation(of: image, colorSpace: space) {
                    try? data.write(to: file)
                }
            }
            try? await Task.sleep(for: .seconds(1.5))
            show.camera.untap()
            say("frame saved: \(FileManager.default.fileExists(atPath: file.path))")
            if let photo = try? await show.camera.shoot(quick: true) {
                try? photo.write(to: folder.appendingPathComponent("aim-photo.heic"))
                say("photo: \(photo.count / 1000) KB")
            } else { say("photo failed") }
            // `lenses`: the same frame at each zoom stop, to tell a dark room from a dead picture.
            if CommandLine.arguments.contains("lenses") {
                for (n, stop) in (Camera.zoomStops() + [1]).enumerated() {
                    show.camera.setZoom(stop)
                    try? await Task.sleep(for: .seconds(2))
                    let one = folder.appendingPathComponent("aim-\(n).jpg")
                    try? FileManager.default.removeItem(at: one)
                    show.camera.tap(every: 0.5) { pixels, orientation in
                        let image = CIImage(cvPixelBuffer: pixels).oriented(orientation)
                        if let space = CGColorSpace(name: CGColorSpace.sRGB), let data = CIContext().jpegRepresentation(of: image, colorSpace: space) {
                            try? data.write(to: one)
                        }
                    }
                    try? await Task.sleep(for: .seconds(1.2))
                    show.camera.untap()
                    say("lenses \(n): asked \(stop)x, \(show.camera.sight), light \(show.camera.light)")
                }
            }
            say("aiming \(show.aiming), phase \(show.phase), note '\(show.note)'")
            Task { await show.start() }
            for step in 0..<28 {
                try? await Task.sleep(for: .milliseconds(500))
                if step == 20, let photo = try? await show.camera.shoot(quick: true) {
                    try? photo.write(to: folder.appendingPathComponent("aim-show.heic"))
                    say("photo in the show: \(photo.count / 1000) KB, \(show.camera.sight)")
                }
                say("\(Double(step + 1) / 2) s after Start: phase \(show.phase), aiming \(show.aiming), count \(show.count), note '\(show.note)', word '\(show.word)', \(show.motionWord)")
            }
            await show.stop()
            show.mode = usual
            say("done")
            exit(0)
        }
        show.chosen = true
        say("start, \(show.mode.rawValue) mode")
        Task { await show.start(wait: 0) }
        try? await Task.sleep(for: .seconds(4))
        say("4 s in: phase \(show.phase), note '\(show.note)', longest stall \(dog.take()) ms")
        if CommandLine.arguments.contains("grab") {
            let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("sharp")
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            say("grab: \(show.camera.sight)")
            for (name, quick) in [("show-quick", true), ("show-balanced", false)] {
                if let photo = try? await show.camera.shoot(quick: quick) {
                    try? photo.write(to: folder.appendingPathComponent("\(name).heic"))
                    say("grab \(name): \(photo.count / 1000) KB")
                } else { say("grab \(name) failed") }
            }
        }
        say("motion: \(show.motionWord)")
        say("stage: \(show.sightWord)")
        say("notes: \(notes(show))")
        say("phone: \(Build.facts)")
        for line in await show.camera.gear() { say("gear: \(line)") }
        say("zoom stops offered: \(Camera.zoomStops()), reach \(Camera.lenses().reach); kit \(show.camera.kit)")
        // `-selftest sharp`: is the longest sharp zoom truly sharper than
        // the lens before it, enlarged? Photos go into Documents/sharp for
        // the Mac to compare. Point the phone at something with detail.
        if CommandLine.arguments.contains("sharp") {
            let stops = Camera.zoomStops()
            let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("sharp")
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for stop in Array(stops.suffix(2)) + [(stops.last ?? 1) * 2] {
                show.camera.setZoom(stop)
                try? await Task.sleep(for: .seconds(2.5))
                if let photo = try? await show.camera.shoot() {
                    try? photo.write(to: folder.appendingPathComponent("z\(Int(stop * 10)).heic"))
                    say("sharp: \(stop)x, \(photo.count / 1000) KB, light \(show.camera.light)")
                } else {
                    say("sharp: \(stop)x failed")
                }
            }
        }
        // How long one photo takes, both ways of asking.
        for quick in [false, true, false, true] {
            var times: [Int] = []
            for _ in 0..<3 {
                let from = Date()
                guard (try? await show.camera.shoot(quick: quick)) != nil else { break }
                times.append(Int(Date().timeIntervalSince(from) * 1000))
            }
            say("photo \(quick ? "quick" : "balanced"): \(times) ms")
        }
        let before = Date()
        await show.stop()
        say("stop returned after \(Int(Date().timeIntervalSince(before) * 1000)) ms, phase \(show.phase)")
        try? await Task.sleep(for: .seconds(2))
        say("2 s after stop: longest stall \(dog.take()) ms")
        try? await Task.sleep(for: .seconds(12))
        say("14 s after stop: longest stall \(dog.take()) ms, phase \(show.phase)")
        show.mode = usual
        say("done")
        exit(0)
    }

    /// What the running show has written for learning so far.
    private static func notes(_ show: Show) -> String {
        guard let id = show.current, let record = show.store.show(id) else { return "no show" }
        let folder = show.store.folder(record)
        func text(_ name: String) -> String { (try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)) ?? "" }
        let kinds = Study.events(text("log.jsonl")).map(\.kind).joined(separator: " ")
        let settings = Study.events(text("log.jsonl")).first { $0.kind == "settings" }?.fields.count ?? 0
        let frames = (try? FileManager.default.contentsOfDirectory(atPath: show.store.frames(record).path)) ?? []
        let bytes = frames.compactMap { name in
            (try? FileManager.default.attributesOfItem(atPath: show.store.frames(record).appendingPathComponent(name).path)[.size]) as? Int
        }.reduce(0, +)
        let sizes = text("log.jsonl").split(separator: "\n").first { $0.contains("\"photo_size\"") }.map(String.init) ?? "no photo_size line"
        return "\(sizes); log [\(kinds)], settings line with \(settings) fields, sound-1.csv \(Study.heard(text("sound-1.csv")).count) readings, "
            + "looks-1.jsonl \(text("looks-1.jsonl").split(separator: "\n").count) lines, \(frames.count) pictures of the room (\(bytes / 1000) KB)"
    }

    private static func say(_ text: String) {
        print("selftest: \(text)")
        fflush(stdout)
    }
}

/// Measures how long the main thread fails to answer.
final class Watchdog: @unchecked Sendable {
    private let lock = NSLock()
    private var worst = 0.0
    private var asked: Date?

    func start() {
        let thread = Thread { [self] in
            while true {
                lock.lock()
                // Still waiting for the last answer: count the wait so far.
                if let asked { worst = max(worst, Date().timeIntervalSince(asked)) }
                let free = asked == nil
                if free { asked = Date() }
                lock.unlock()
                if free {
                    DispatchQueue.main.async { [self] in
                        lock.lock()
                        if let asked { worst = max(worst, Date().timeIntervalSince(asked)) }
                        asked = nil
                        lock.unlock()
                    }
                }
                Thread.sleep(forTimeInterval: 0.02)
            }
        }
        thread.start()
    }

    /// The longest stall since the last call, in milliseconds.
    func take() -> Int {
        lock.lock()
        defer { lock.unlock() }
        let value = worst
        worst = 0
        return Int(value * 1000)
    }
}
