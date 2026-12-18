import AVFoundation
import CoreImage
import CamCore
import Foundation
import SoundAnalysis
import Vision

// camlab: runs the phone's logic on the Mac over real material.
//   camlab listen <audio file> [--window 1.0] [--overlap 0.75] [--csv out.csv]
//   camlab faces <image>...

final class Collector: NSObject, SNResultsObserving {
    var rows: [RoomSound] = []
    /// The two strongest labels of each reading, for looking at what else is in the room.
    var tops: [String] = []
    var failure: Error?
    func request(_ request: SNRequest, didProduce result: SNResult) {
        guard let r = result as? SNClassificationResult else { return }
        var table: [String: Double] = [:]
        for c in r.classifications { table[c.identifier] = c.confidence }
        rows.append(RoomSound(time: r.timeRange.start.seconds, confidences: table))
        tops.append(r.classifications.prefix(3).map { "\($0.identifier):\(Int(($0.confidence * 100).rounded()))" }.joined(separator: " "))
    }
    func request(_ request: SNRequest, didFailWithError error: Error) { failure = error }
}

func value(_ flag: String, in args: [String]) -> String? {
    guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
    return args[i + 1]
}

func listen(_ args: [String]) throws {
    guard let path = args.first else { throw LabError.usage("listen <audio file>") }
    let window = Double(value("--window", in: args) ?? "") ?? ListenSettings.windowSeconds
    let overlap = Double(value("--overlap", in: args) ?? "") ?? ListenSettings.overlap
    let request = try SNClassifySoundRequest(classifierIdentifier: .version1)
    request.windowDuration = CMTime(seconds: window, preferredTimescale: 48_000)
    request.overlapFactor = overlap
    let analyzer = try SNAudioFileAnalyzer(url: URL(fileURLWithPath: path))
    let collector = Collector()
    try analyzer.add(request, withObserver: collector)
    analyzer.analyze()
    if let failure = collector.failure { throw failure }

    if let csv = value("--csv", in: args) {
        let lines = ["time,laugh,cheer,speech,music,top"] + zip(collector.rows, collector.tops).map { row, top in
            String(format: "%.2f,%.3f,%.3f,%.3f,%.3f,", row.time, row.laugh, row.cheer, row.speech, row.music) + top
        }
        try lines.joined(separator: "\n").write(toFile: csv, atomically: true, encoding: .utf8)
    }

    var trigger = LaughTrigger()
    var laughs: [(start: Double, end: Double, peak: Double)] = []
    var open: (start: Double, peak: Double)?
    for row in collector.rows {
        for event in trigger.feed(row) {
            switch event {
            case .started(let t): open = (t, row.reaction)
            case .ended(let t):
                if let o = open { laughs.append((o.start, t, o.peak)) }
                open = nil
            }
        }
        if open != nil { open!.peak = max(open!.peak, row.reaction) }
    }
    if let o = open, let last = collector.rows.last { laughs.append((o.start, last.time, o.peak)) }

    let length = collector.rows.last?.time ?? 0
    print(String(format: "%d readings over %.0f s, %d laughs", collector.rows.count, length, laughs.count))
    for l in laughs {
        print(String(format: "%7.1f  %@  %4.1f s  peak %.2f", l.start, clock(l.start), l.end - l.start, l.peak))
    }
}

func clock(_ t: Double) -> String { String(format: "%02d:%02d", Int(t) / 60, Int(t) % 60) }

func faces(_ args: [String]) throws {
    guard !args.isEmpty else { throw LabError.usage("faces <image>...") }
    for path in args {
        let url = URL(fileURLWithPath: path)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            print("\(url.lastPathComponent): cannot read"); continue
        }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let raw = (props?[kCGImagePropertyOrientation] as? UInt32) ?? 1
        let orientation = CGImagePropertyOrientation(rawValue: raw) ?? .up
        let started = Date()
        let shot = try FaceScorer.score(image, orientation: orientation)
        let ms = Date().timeIntervalSince(started) * 1000
        print(String(format: "%@  score %.2f  faces %d  laughing %d  (%.0f ms)",
                     url.lastPathComponent, shot.score, shot.faces.count, shot.laughing, ms))
        if args.contains("--detail") {
            for f in shot.faces.sorted(by: { $0.worth > $1.worth }).prefix(8) {
                print(String(format: "    size %.3f  open %.2f  smile %.2f  quality %.2f  laugh %.2f  worth %.3f",
                             f.size, f.mouthOpen, f.smile, f.quality, f.laugh, f.worth))
            }
        }
    }
}

/// Crowd mode: how much of each kept picture of a pulled show had something
/// in front of it, by the rule of `Blockage`, from the small copies of
/// every burst. One line a photo: id, the part of its cut that is blocked.
func blocked(_ args: [String]) throws {
    guard let folder = args.first else { throw LabError.usage("blocked <show folder>") }
    let home = URL(fileURLWithPath: folder)
    let lines = try String(contentsOf: home.appendingPathComponent("log.jsonl"), encoding: .utf8).split(separator: "\n")
    var blockage = Blockage()
    var counted = 0, marked = 0
    for line in lines {
        guard let burst = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any], burst["kind"] as? String == "burst",
              let name = burst["frames"] as? String, !name.isEmpty, let shots = burst["shots"] as? Int else { continue }
        func grid(_ shot: Int) -> Blockage.Grid? {
            let file = home.appendingPathComponent("frames/\(name)-\(shot).jpg")
            guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1280] as CFDictionary) else { return nil }
            return Blockage.Grid(image)
        }
        let ids = burst["ids"] as? [String] ?? [], kept = burst["kept"] as? [Int] ?? [], cuts = burst["cuts"] as? [[Double]] ?? []
        for (n, id) in ids.enumerated() where n < kept.count && n < cuts.count && cuts[n].count == 3 {
            guard let grid = grid(kept[n]) else { continue }
            let cut = CGRect(x: cuts[n][0], y: cuts[n][1], width: cuts[n][2], height: cuts[n][2])
            let share = blockage.share(grid, in: cut)
            counted += 1
            if share > Blockage.little { marked += 1 }
            print("\(id)\t\((share * 1000).rounded() / 1000)\t\((Blockage.worth(share) * 100).rounded() / 100)")
        }
        // The burst teaches what is usual by its middle shot.
        if let grid = grid(shots / 2) { blockage.learn(grid) }
    }
    FileHandle.standardError.write("\(counted) kept pictures judged, \(marked) with something in the way\n".data(using: .utf8)!)
}

/// Crowd mode: the kept photos of a pulled show weeded again down to
/// `--keep` a half, without and with the least for each act.
func acts(_ args: [String]) throws {
    guard let folder = args.first else { throw LabError.usage("acts <show folder> [--keep 60] [--each 12]") }
    let limit = Int(value("--keep", in: args) ?? "") ?? 60, least = Int(value("--each", in: args) ?? "") ?? Budget.each
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let show = try decoder.decode(ShowRecord.self, from: Data(contentsOf: URL(fileURLWithPath: folder).appendingPathComponent("show.json")))
    for each in [0, least] {
        var kept: [PhotoRecord] = []
        for photo in show.photos.sorted(by: { $0.taken < $1.taken }) {
            kept.append(photo)
            let gone = Set(Budget.over(kept, limit: limit, each: each, worth: Room.values))
            kept.removeAll { gone.contains($0.id) }
        }
        var counts: [String: Int] = [:]
        for photo in kept { counts["\(photo.part ?? 1) \(photo.act?.tag ?? "nobody")", default: 0] += 1 }
        print("least \(each) an act, \(limit) a half: " + counts.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
    }
}

/// Crowd mode: what the show would have kept, by the faces in front (the
/// rule until 0.13) and by the whole room (since 0.14), from the photos of
/// a pulled show. `--keep` is the allowance per half.
func room(_ args: [String]) throws {
    guard let folder = args.first else { throw LabError.usage("room <show folder> [--keep 40] [--out dir]") }
    let home = URL(fileURLWithPath: folder)
    let limit = Int(value("--keep", in: args) ?? "") ?? 40
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let show = try decoder.decode(ShowRecord.self, from: Data(contentsOf: home.appendingPathComponent("show.json")))
    let all = show.photos.sorted { $0.taken < $1.taken }
    final class Box: @unchecked Sendable { var shots: [Int: (near: ScoredShot, far: ScoredShot)] = [:]; var ms: [Double] = []; let lock = NSLock() }
    let box = Box()
    DispatchQueue.concurrentPerform(iterations: all.count) { i in
        autoreleasepool {
            let file = home.appendingPathComponent("photos/\(all[i].id).heic")
            guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return }
            func copy(_ side: Int) -> CGImage? {
                CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: side] as CFDictionary)
            }
            guard let big = copy(4032), let small = copy(1800), let near = try? FaceScorer.score(small) else { return }
            let from = Date()
            guard let far = try? FaceScorer.everywhere(big, small: small) else { return }
            box.lock.lock(); box.shots[i] = (near, far); box.ms.append(Date().timeIntervalSince(from) * 1000); box.lock.unlock()
        }
    }
    // Photos of one laugh are one burst, in the order they were taken.
    var bursts: [[Int]] = []
    for i in all.indices where box.shots[i] != nil {
        if let last = bursts.last?.last, all[last].laugh == all[i].laugh, all[i].laugh > 0 { bursts[bursts.count - 1].append(i) } else { bursts.append([i]) }
    }
    let half = all.indices.map { i in i > 0 ? all[i].taken.timeIntervalSince(all[i - 1].taken) : 0 }
    var part = 1
    let parts = all.indices.map { i -> Int in if half[i] > 600 { part += 1 }; return part }
    for style in ["front", "room"] {
        var kept: [PhotoRecord] = []
        var seats = Seats()
        for burst in bursts {
            var fresh: [PhotoRecord] = []
            if style == "front" {
                let shots = burst.map { box.shots[$0]!.near }
                let places = shots.map { seats.place($0.faces.map(\.box), zoom: 1) }
                for pick in BurstPicker(keep: 2).pick(shots, seats: places, counts: Variety.counts(kept)) {
                    var photo = all[burst[pick.index]]
                    photo.score = shots[pick.index].score; photo.stars = pick.stars
                    photo.faces = shots[pick.index].faces.enumerated().map { n, face in var b = FaceBox(face); b.worth = pick.worths[n]; return b }
                    photo.frame = LookEngine.cropRect(faces: photo.faces).map(Frame.init)
                    fresh.append(photo)
                }
            } else {
                let shots = burst.map { box.shots[$0]!.far }
                let here = kept.filter { $0.part == parts[burst[0]] }.map(Room.Scene.init)
                for pick in Room.pick(shots, have: here, keep: 2) {
                    var photo = all[burst[pick.index]]
                    photo.score = pick.group.score; photo.frame = Frame(pick.group.cut)
                    photo.faces = Room.boxes(pick.group, in: shots[pick.index])
                    fresh.append(photo)
                }
            }
            for var photo in fresh {
                photo.part = parts[burst[0]]; photo.position = photo.part
                kept.append(photo)
                let gone = Set(style == "front" ? Budget.over(kept, limit: limit) : Budget.over(kept, limit: limit, worth: Room.values))
                kept.removeAll { gone.contains($0.id) }
            }
        }
        let full = CGRect(x: 0, y: 0, width: 1, height: 1)
        let cuts = kept.map { $0.frame?.rect ?? full }
        // How much of the set shows the same thing, and where the cuts sit.
        var same = 0.0, pairs = 0.0
        for a in cuts.indices { for b in cuts.indices where a < b && kept[a].part == kept[b].part { same += Room.same(cuts[a], cuts[b]); pairs += 1 } }
        // Who is seen largest, and how often it is the same few.
        var leads = Seats()
        var counts: [Int: Int] = [:]
        for photo in kept.sorted(by: { $0.taken < $1.taken }) {
            let i = all.firstIndex { $0.id == photo.id }!, cut = photo.frame?.rect ?? full
            guard let big = box.shots[i]!.far.faces.filter({ cut.contains(CGPoint(x: $0.box.midX, y: $0.box.midY)) }).max(by: { $0.size < $1.size }) else { continue }
            counts[leads.place([big.box], zoom: 1)[0] + 1000 * (photo.part ?? 1), default: 0] += 1
        }
        let five = counts.values.sorted(by: >).prefix(5).reduce(0, +)
        print("\(style): \(kept.count) photos, \(counts.count) different people seen largest, the top five in \(five * 100 / max(1, kept.count))%, likeness of the cuts \((same / max(1, pairs) * 100).rounded() / 100), cut width \(cuts.map { Int($0.width * 100) }.sorted()[cuts.count / 2])% in the middle, whole room \(cuts.filter { $0.width > 0.95 }.count)")
        guard let out = value("--out", in: args) else { continue }
        let to = URL(fileURLWithPath: out).appendingPathComponent(style)
        try FileManager.default.createDirectory(at: to, withIntermediateDirectories: true)
        var lab = show
        lab.look = Look(); lab.latitude = nil; lab.longitude = nil
        let frozen = lab
        let rows = kept.sorted { $0.score > $1.score }
        DispatchQueue.concurrentPerform(iterations: rows.count) { i in
            guard let data = try? Data(contentsOf: home.appendingPathComponent("photos/\(rows[i].id).heic")),
                  let jpeg = LookEngine.export(data, photo: rows[i], show: frozen, longEdge: 1200) else { return }
            try? jpeg.write(to: to.appendingPathComponent("\(i < 9 ? "0" : "")\(i + 1)_\(rows[i].id)_\(Int(rows[i].score * 100)).jpg"))
        }
    }
    let ms = box.ms.sorted()
    print("looking everywhere took \(Int(ms[ms.count / 2])) ms a photo in the middle, several at a time")
}

func look(_ args: [String]) throws {
    guard let path = args.first, let out = value("--out", in: args) else { throw LabError.usage("look <photo> --out <file> [--preset club] [--strength 0.7] [--nocrop]") }
    let data = try Data(contentsOf: URL(fileURLWithPath: path))
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, [
              kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
              kCGImageSourceThumbnailMaxPixelSize: 1800] as CFDictionary) else { throw LabError.usage("cannot read photo") }
    let shot = try FaceScorer.score(thumb)
    var show = ShowRecord(id: "lab", started: Date())
    show.place = "ROBIN's"; show.latitude = 47.3769; show.longitude = 8.5417
    show.look = Look(preset: Look.Preset(rawValue: value("--preset", in: args) ?? "club") ?? .club,
                     strength: Double(value("--strength", in: args) ?? "") ?? 0.7,
                     crop: !args.contains("--nocrop"))
    let photo = PhotoRecord(id: "lab", laugh: 7, taken: Date(), score: shot.score, laughing: shot.laughing,
                            faces: shot.faces.map(FaceBox.init), position: 1,
                            tilt: Double(value("--tilt", in: args) ?? ""))
    guard let jpeg = LookEngine.export(data, photo: photo, show: show) else { throw LabError.usage("export failed") }
    try jpeg.write(to: URL(fileURLWithPath: out))
    let level = CIImage(data: data, options: [.applyOrientationProperty: true]).flatMap { LookEngine.faceBrightness($0, faces: photo.faces) }
    let cut = LookEngine.cropRect(faces: photo.faces).map { "\($0)" } ?? "none"
    print("\(out): \(photo.faces.count) faces, face brightness \(((level ?? -1) * 100).rounded() / 100), crop \(cut)")
}

func auto(_ args: [String]) throws {
    guard let path = args.first else { throw LabError.usage("auto <csv from listen>") }
    let scale = Double(value("--scale", in: args) ?? "") ?? 1
    let rows = try readings(path).map { row -> RoomSound in
        var row = row
        row.laugh *= scale
        return row
    }
    var level = AutoLevel(), trigger = LaughTrigger(), fixed = LaughTrigger()
    var autoCount = 0, fixedCount = 0, lines: [String] = [], next = 0.0
    for row in rows {
        trigger.on = level.feed(row)
        for case .started in trigger.feed(row) { autoCount += 1 }
        for case .started in fixed.feed(row) { fixedCount += 1 }
        if row.time >= next { lines.append("\(clock(row.time)) \((trigger.on * 100).rounded() / 100)"); next += 300 }
    }
    print("fixed line: \(fixedCount) laughs, auto: \(autoCount) laughs")
    print("line every 5 min: " + lines.joined(separator: "  "))
}

/// Reads a csv written by `listen`. Older files have no music column.
func readings(_ path: String) throws -> [RoomSound] {
    try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n").dropFirst().map { line in
        let f = line.split(separator: ",", omittingEmptySubsequences: false)
        func n(_ i: Int) -> Double { i < f.count ? Double(f[i]) ?? 0 : 0 }
        return RoomSound(time: n(0), laugh: n(1), cheer: n(2), speech: n(3), music: n(4))
    }
}

/// Replays the app's listening over csv files: automatic line, music gate.
func replay(_ args: [String]) throws {
    let files = args.filter { $0.hasSuffix(".csv") }
    guard !files.isEmpty else { throw LabError.usage("replay <csv from listen>... [--quiet] [--memory 4] [--music 0.6] [--speech 0.3]") }
    var total = 0, totalBlocked = 0, totalLate = 0, musicSeconds = 0.0, seconds = 0.0
    for path in files {
        let rows = try readings(path)
        var gate = MusicGate(memory: Double(value("--memory", in: args) ?? "") ?? 8,
                             musicOn: Double(value("--music", in: args) ?? "") ?? 0.7,
                             speechOn: Double(value("--speech", in: args) ?? "") ?? 0.2,
                             talk: Double(value("--talk", in: args) ?? "") ?? 0.45,
                             longestHold: Double(value("--hold", in: args) ?? "") ?? 20)
        var level = AutoLevel(), open = LaughTrigger(), gated = LaughTrigger()
        var laughs = 0, blocked: [String] = [], gatedLaughs = 0, before = 0.0, late = 0
        for row in rows {
            let playing = gate.feed(row)
            if playing { musicSeconds += row.time - before }
            before = row.time
            // As in the app: music does not teach the line.
            let line = playing ? level.line : level.feed(row)
            open.on = line; gated.on = line
            for case .started in open.feed(row) {
                laughs += 1
                if playing { blocked.append(clock(row.time)); if row.time > 120 { late += 1 } }
            }
            for case .started in gated.feed(row, blocked: playing) { gatedLaughs += 1 }
        }
        seconds += rows.last?.time ?? 0
        total += laughs; totalBlocked += laughs - gatedLaughs; totalLate += late
        if !args.contains("--quiet") || laughs != gatedLaughs {
            let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
            var seen = Set<String>()
            let at = blocked.filter { seen.insert($0).inserted }.prefix(12).joined(separator: " ")
            print("\(name): \(laughs) laughs, \(gatedLaughs) with the music gate" + (at.isEmpty ? "" : "  held back at \(at)"))
        }
    }
    print("\(files.count) files, \(Int(seconds / 60)) min: \(total) laughs, \(total - totalBlocked) with the music gate (\(totalBlocked) held back, about \(totalLate) of them after the first two minutes); music or its tail for \(Int(musicSeconds)) s")
}

/// Reads shows pulled from the phone (`scripts/pull.sh`) and says what the
/// app did, what it turned down and how its scores sit with the verdicts
/// given in the review.
func learn(_ args: [String]) throws {
    let folders = args.filter { !$0.hasPrefix("--") }
    guard !folders.isEmpty else { throw LabError.usage("learn <show folder>...") }
    func pct(_ x: Double) -> String { "\(Int((x * 100).rounded()))%" }
    func two(_ x: Double) -> String { "\((x * 100).rounded() / 100)" }
    func mean(_ xs: [Double]) -> String { xs.isEmpty ? "none" : two(xs.reduce(0, +) / Double(xs.count)) }
    var allWanted: [Double] = [], allUnwanted: [Double] = []
    for folder in folders {
        let root = URL(fileURLWithPath: folder)
        guard let log = try? String(contentsOf: root.appendingPathComponent("log.jsonl"), encoding: .utf8) else {
            print("\(root.lastPathComponent): no log.jsonl"); continue
        }
        let events = Study.events(log)
        let settings = events.first { $0.kind == "settings" }
        let mode = settings?.text("mode") ?? events.first { $0.kind == "start" }?.text("mode") ?? "crowd"
        let version = settings.map { "\($0.text("version") ?? "?") (\($0.text("build") ?? "?")) on \($0.text("phone") ?? "?")" } ?? "before 0.9.0, no settings line"
        print("\n== \(root.lastPathComponent): \(mode), \(version)")
        let bursts = events.filter { $0.kind == "burst" }
        let shots = bursts.reduce(0) { $0 + Int($1.number("shots") ?? 0) }
        let laughs = events.filter { $0.kind == "laugh" }.count
        print("laughs \(laughs), bursts \(bursts.count), shots \(shots), starts \(events.filter { $0.kind == "start" }.count), moved \(events.filter { $0.kind == "moved" }.count)")
        let fates = Study.fates(events)
        if fates.isEmpty {
            print("no kept photos named in the log (a show from before 0.9.0 names none)")
        } else {
            print("cue        kept  weeded  deleted  liked  shared  stayed  mean score")
            for cue in ["laugh", "gesture", "face", "steady", "hand"] {
                let mine = fates.filter { $0.cue == cue }
                guard !mine.isEmpty else { continue }
                func n(_ test: (Study.Fate) -> Bool) -> String { "\(mine.filter(test).count)" }
                print([cue.padding(toLength: 10, withPad: " ", startingAt: 0), "\(mine.count)".padding(toLength: 5, withPad: " ", startingAt: 0),
                       n(\.pruned).padding(toLength: 7, withPad: " ", startingAt: 0), n(\.deleted).padding(toLength: 8, withPad: " ", startingAt: 0),
                       n(\.liked).padding(toLength: 6, withPad: " ", startingAt: 0), n(\.shared).padding(toLength: 7, withPad: " ", startingAt: 0),
                       n(\.stayed).padding(toLength: 7, withPad: " ", startingAt: 0), mean(mine.map(\.score))].joined(separator: " "))
            }
            // The person's word: liked, or shared when nothing was liked, against deleted by hand.
            let liked = fates.filter(\.liked)
            let wanted = (liked.isEmpty ? fates.filter { $0.shared && !$0.deleted } : liked).map(\.score)
            let unwanted = fates.filter(\.deleted).map(\.score)
            allWanted += wanted; allUnwanted += unwanted
            print("verdict: \(liked.isEmpty ? "shared" : "liked") \(wanted.count) (mean score \(mean(wanted))), deleted by hand \(unwanted.count) (mean score \(mean(unwanted)))")
            if let share = Study.agreement(wanted: wanted, unwanted: unwanted) {
                print("the score ranks a wanted photo over a deleted one in \(pct(share)) of pairs (50% is a coin)")
            }
        }
        let passed = Study.tally(events, kind: "passed", by: "why")
        if !passed.isEmpty { print("passed over: " + passed.map { "\($0.name) \($0.count)" }.joined(separator: ", ")) }
        let items = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
        var rows: [Study.Heard] = []
        for name in items.sorted() where name.hasPrefix("sound-") && name.hasSuffix(".csv") {
            rows += Study.heard((try? String(contentsOf: root.appendingPathComponent(name), encoding: .utf8)) ?? "")
        }
        if !rows.isEmpty {
            let held = rows.filter(\.held).count, moving = rows.filter(\.moving).count
            let lines = rows.map(\.line)
            print("sound: \(rows.count) readings, line \(two(lines.min() ?? 0)) to \(two(lines.max() ?? 0)), music held \(pct(Double(held) / Double(rows.count))), moving \(pct(Double(moving) / Double(rows.count)))")
            let near = Study.nearMisses(rows)
            if !near.isEmpty {
                print("near misses (a swell of 75% of the line or more, no laugh within 5 s): \(near.count)")
                print("  " + near.prefix(20).map { "\($0.clock) \(two($0.peak))/\(two($0.line))" }.joined(separator: "  "))
                print("  look at frames/w-<HHmmss>.jpg near those times")
            }
        }
        let frames = (try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("frames").path)) ?? []
        if !frames.isEmpty {
            print("frames: \(frames.filter { $0.hasPrefix("w-") }.count) of the room, \(frames.filter { $0.hasPrefix("b-") }.count) of shots (judge them again with camlab \(mode == "comedian" ? "stage" : "faces") <folder>/frames/b-*.jpg)")
        }
    }
    if folders.count > 1, let share = Study.agreement(wanted: allWanted, unwanted: allUnwanted) {
        print("\nall shows: the score ranks a wanted photo over a deleted one in \(pct(share)) of \(allWanted.count * allUnwanted.count) pairs")
    }
}

/// How alike the people in a set of pictures look to `Wear`: every pair,
/// whole and per part (head, chest, thighs).
func wear(_ paths: [String]) throws {
    var found: [(String, Wear)] = []
    for path in paths {
        let url = URL(fileURLWithPath: path)
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: 2000]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let shot = Optional(try StageScorer.score(image)), let body = shot.body,
              let wear = Wear.read(CIImage(cgImage: image), body: body, pose: shot.pose, context: LookEngine.context) else {
            print("\(url.lastPathComponent): nobody found"); continue
        }
        found.append((url.deletingPathExtension().lastPathComponent, wear))
    }
    func two(_ x: Double) -> String { "\((x * 100).rounded() / 100)" }
    // An experiment beside it: Vision's feature print of the person.
    var prints: [String: VNFeaturePrintObservation] = [:]
    for path in paths {
        let url = URL(fileURLWithPath: path)
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: 2000]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let body = try StageScorer.score(image).body else { continue }
        let w = Double(image.width), h = Double(image.height)
        let box = CGRect(x: body.minX * w, y: body.minY * h, width: body.width * w, height: body.height * h).integral
        guard let crop = image.cropping(to: box) else { continue }
        let request = VNGenerateImageFeaturePrintRequest()
        try VNImageRequestHandler(cgImage: crop).perform([request])
        if let print = request.results?.first { prints[url.deletingPathExtension().lastPathComponent] = print }
    }
    for (i, a) in found.enumerated() {
        for b in found.dropFirst(i + 1) {
            var far: Float = -1
            if let p = prints[a.0], let q = prints[b.0] { try? p.computeDistance(&far, to: q) }
            print("\(a.0) \(b.0) \(two(a.1.like(b.1))) parts \(a.1.parts(like: b.1).map(two).joined(separator: " ")) print \(two(Double(far)))")
        }
    }
}

/// Comedian mode on photos of a stage: who is found, what the photo is worth
/// as a close and as a wide picture, and with --out the two cuts as files.
func stage(_ args: [String]) throws {
    let out = value("--out", in: args)
    let paths = args.enumerated().filter {
        !$0.element.hasPrefix("--") && ($0.offset == 0 || !["--out", "--mark"].contains(args[$0.offset - 1]))
    }.map(\.element)
    guard !paths.isEmpty else { throw LabError.usage("stage <image>... [--out <folder>] [--mark x,y]") }
    // The place a tap would mark, 0 to 1 from the top left.
    var mark = Stage.middle
    if let given = value("--mark", in: args)?.split(separator: ",").compactMap({ Double($0) }), given.count == 2 {
        mark = Stage(x: given[0], y: given[1], zoom: 1)
    }
    if let out { try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true) }
    func two(_ x: Double) -> String { "\((x * 100).rounded() / 100)" }
    for path in paths {
        let url = URL(fileURLWithPath: path)
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: 6000]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            print("\(url.lastPathComponent): cannot read"); continue
        }
        let started = Date()
        let shot = try StageScorer.score(image, mark: mark)
        let ms = Int(Date().timeIntervalSince(started) * 1000)
        let name = url.deletingPathExtension().lastPathComponent
        print("\(name)  \(image.width)x\(image.height)  body \(shot.body == nil ? "no" : "yes")  face \(shot.face == nil ? "no" : "yes")  quality \(two(shot.faceQuality))  turned \(two(shot.turned))  mouth \(two(shot.mouthOpen))  energy \(two(shot.energy))  close \(two(shot.closeScore)) (\(Int(shot.closePixels)) px)  wide \(two(shot.wideScore))\(shot.whole ? "" : " cut off")  (\(ms) ms)")
        if let e = shot.expression {
            let parts = e.parts().sorted { $0.key < $1.key }.map { "\($0.key) \(two($0.value))" }.joined(separator: " ")
            print("    lively \(two(shot.lively)) against the stock rest: \(parts)  [open \(two(e.open)) wide \(two(e.wide)) brow \((e.brow * 1000).rounded() / 1000) eye \(two(e.eye)) roll \(two(e.roll))]")
        }
        if let pose = shot.pose {
            let parts = pose.parts.sorted { $0.key < $1.key }.map { "\($0.key) \(two($0.value))" }.joined(separator: " ")
            let have = Pose.Joint.allCases.filter { pose.joints[$0] != nil }.map(\.rawValue).joined(separator: ",")
            print("    pose \(parts)  joints \(have)")
            for j in [Pose.Joint.leftWrist, .rightWrist, .leftShoulder, .rightShoulder, .leftHip, .rightHip, .nose] {
                if let p = pose.joints[j] { print("      \(j.rawValue) \(two(p.x)),\(two(p.y))") }
            }
        }
        guard let out else { continue }
        let whole = CIImage(cgImage: image)
        if let body = shot.body, let wear = Wear.read(whole, body: body, context: LookEngine.context) {
            print("    wear " + wear.bins.map { "\(Int(($0 * 100).rounded()))" }.joined(separator: " "))
        }
        for cut in Cut.allCases {
            guard let frame = shot.frame(cut) else { continue }
            let e = whole.extent
            let rect = CGRect(x: frame.minX * e.width, y: (1 - frame.maxY) * e.height,
                              width: frame.width * e.width, height: frame.height * e.height).integral
            guard let cg = LookEngine.context.createCGImage(whole.cropped(to: rect), from: rect) else { continue }
            let file = URL(fileURLWithPath: out).appendingPathComponent("\(name)_\(cut.rawValue).jpg")
            guard let destination = CGImageDestinationCreateWithURL(file as CFURL, "public.jpeg" as CFString, 1, nil) else { continue }
            CGImageDestinationAddImage(destination, cg, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
            CGImageDestinationFinalize(destination)
        }
    }
}

/// Replays the zoom over a show's looks: the old rule against `StageZoom`.
func zoom(_ args: [String]) throws {
    let lens = value("--lens", in: args).flatMap(Double.init)
    let most = value("--most", in: args).flatMap(Double.init) ?? 8
    for path in args where path.hasSuffix(".jsonl") {
        let looks: [(time: Double, box: CGRect?)] = try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n").compactMap { line in
            guard let f = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let t = (f["t"] as? NSNumber)?.doubleValue, let z = (f["zoom"] as? NSNumber)?.doubleValue else { return nil }
            guard (f["near"] as? NSNumber)?.intValue != 1, let b = (f["box"] as? [NSNumber])?.map(\.doubleValue), b.count == 4 else { return (t, nil) }
            return (t, StageZoom.plain(CGRect(x: b[0], y: b[1], width: b[2], height: b[3]), zoom: z))
        }
        print(URL(fileURLWithPath: path).lastPathComponent, "\(looks.count) looks")
        for new in [false, true] {
            var now = 1.0, keeper = StageZoom(), boxes: [CGRect] = [], lastFit = 0.0
            var moves: [(time: Double, from: Double, to: Double)] = []
            var cut = 0, seen = 0, heights: [Double] = [], visits = 0, inVisit = 0
            for look in looks {
                // The body as the camera would have shown it at this zoom.
                let shown = look.box.flatMap { b -> CGRect? in
                    let r = CGRect(x: 0.5 + (b.minX - 0.5) * now, y: 0.5 + (b.minY - 0.5) * now, width: b.width * now, height: b.height * now)
                        .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                    return r.isNull || r.height < 0.02 ? nil : r
                }
                if let shown {
                    seen += 1
                    if keeper.visiting { inVisit += 1 } else {
                        if shown.minX < 0.005 || shown.maxX > 0.995 || shown.minY < 0.003 { cut += 1 }
                        heights.append(Double(shown.height))
                    }
                }
                var to: Double?
                if new {
                    let was = keeper.visiting
                    to = keeper.feed(time: look.time, box: shown, zoom: now, most: most, lens: lens)
                    if !was, keeper.visiting { visits += 1 }
                } else if let shown {
                    boxes.append(shown)
                    if boxes.count > 12 { boxes.removeFirst() }
                    if boxes.count >= 3, look.time - lastFit >= 1,
                       case let out = StageFraming.zoom(now: now, boxes: Array(boxes.suffix(3)), most: most), out < now * 0.95 { to = out }
                    else if boxes.count >= 6, look.time - lastFit >= 3,
                            case let fit = StageFraming.zoom(now: now, boxes: boxes, most: most), fit < now * 0.95 || fit > now * 1.25 { to = fit }
                }
                if let to, to != now { moves.append((look.time, now, to)); now = to; boxes = []; lastFit = look.time }
            }
            var undone = 0
            for (a, b) in zip(moves, moves.dropFirst()) where b.time - a.time < 5 && (a.to > a.from) != (b.to > b.from) { undone += 1 }
            let tall = heights.sorted()
            print("  \(new ? "new" : "old"): \(moves.count) moves, \(undone) undone within 5 s, cut off in \((Double(cut) / Double(max(1, seen)) * 1000).rounded() / 10)% of looks, middle body height \((tall.isEmpty ? 0 : tall[tall.count / 2] * 100).rounded() / 100), \(visits) close visits (\(inVisit * 100 / max(1, seen))% of looks)")
        }
    }
}

enum LabError: Error { case usage(String) }

let arguments = Array(CommandLine.arguments.dropFirst())
do {
    switch arguments.first {
    case "listen": try listen(Array(arguments.dropFirst()))
    case "faces": try faces(Array(arguments.dropFirst()))
    case "room": try room(Array(arguments.dropFirst()))
    case "blocked": try blocked(Array(arguments.dropFirst()))
    case "acts": try acts(Array(arguments.dropFirst()))
    case "look": try look(Array(arguments.dropFirst()))
    case "auto": try auto(Array(arguments.dropFirst()))
    case "replay": try replay(Array(arguments.dropFirst()))
    case "stage": try stage(Array(arguments.dropFirst()))
    case "wear": try wear(Array(arguments.dropFirst()))
    case "zoom": try zoom(Array(arguments.dropFirst()))
    case "learn": try learn(Array(arguments.dropFirst()))
    default: throw LabError.usage("listen <audio> | replay <csv>... | auto <csv> | faces <image>... | look <photo> --out <file> | stage <image>... [--out <folder>] [--mark x,y] | zoom <looks.jsonl>... [--lens 4] [--most 8] | learn <show folder>... | blocked <show folder> | acts <show folder> [--keep 60] [--each 12]")
    }
} catch LabError.usage(let text) {
    FileHandle.standardError.write("usage: camlab \(text)\n".data(using: .utf8)!)
    exit(2)
} catch {
    FileHandle.standardError.write("camlab: \(error)\n".data(using: .utf8)!)
    exit(1)
}
