import Foundation
import UIKit

/// The app's own shelf of shows. Each show is a folder in Documents (visible
/// in the Files app): show.json, photos/, log.jsonl and the room sound.
/// Photos live here first, so weak ones can go without asking; the keepers
/// are copied to the Photos library when the show stops.
@MainActor
final class ShowStore: ObservableObject {
    @Published private(set) var shows: [ShowRecord] = []
    private let root: URL
    private var logs: [String: FileHandle] = [:]
    private let thumbs = NSCache<NSString, UIImage>()

    /// `root`: where the shows live; Documents unless the screenshot tour
    /// brings its own shelf.
    init(root: URL? = nil) {
        self.root = root ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        reload()
        // Share copies of an earlier run: the share sheet is long gone.
        let temp = FileManager.default.temporaryDirectory
        for item in (try? FileManager.default.contentsOfDirectory(at: temp, includingPropertiesForKeys: nil)) ?? []
        where item.lastPathComponent.hasPrefix("share-") {
            try? FileManager.default.removeItem(at: item)
        }
    }

    func reload() {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        shows = folders.compactMap { folder in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("show.json")) else { return nil }
            return try? decoder.decode(ShowRecord.self, from: data)
        }.sorted { $0.started > $1.started }
    }

    func folder(_ show: ShowRecord) -> URL { root.appendingPathComponent(show.id, isDirectory: true) }
    func file(_ photo: PhotoRecord, in show: ShowRecord) -> URL {
        folder(show).appendingPathComponent("photos/\(photo.id).heic")
    }

    /// Finished photos wait here while the share sheet is open.
    func shareFolder(_ show: ShowRecord) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("share-\(show.id)", isDirectory: true)
    }

    /// The show to record into. With a calendar event the folder carries the
    /// event's start and name, and starting again inside the same event goes
    /// on in the same folder. With none it is a new folder named by the
    /// date and time.
    /// `named` is the show loaded on the Stage Timer: its name wins over
    /// the calendar's, and a second Start the same night goes on in the
    /// same folder even with no calendar event.
    func begin(_ event: DiaryEvent?, named: String? = nil, mode: Mode = .crowd, now: Date = Date()) -> (show: ShowRecord, carriedOn: Bool) {
        var event = event
        if let named, !ShowName.clean(named).isEmpty {
            let start = event?.start ?? ShowName.carried(shows, title: ShowName.clean(named), mode: mode, now: now) ?? now
            event = DiaryEvent(title: named, start: start, end: event?.end ?? start)
        }
        let base = ShowName.folder(title: event?.title, start: event?.start ?? now) + mode.folderTail
        if event != nil, var old = show(base), old.kind == mode {
            old.ended = nil
            try? FileManager.default.createDirectory(at: folder(old).appendingPathComponent("photos"),
                                                     withIntermediateDirectories: true)
            save(old)
            return (old, true)
        }
        var id = base, n = 2
        while FileManager.default.fileExists(atPath: root.appendingPathComponent(id).path) {
            id = base + "-\(n)"; n += 1
        }
        var show = ShowRecord(id: id, started: now, mode: mode)
        if let event {
            show.title = ShowName.clean(event.title)
            show.showStart = event.start
        }
        try? FileManager.default.createDirectory(at: folder(show).appendingPathComponent("photos"),
                                                 withIntermediateDirectories: true)
        save(show)
        return (show, false)
    }

    func save(_ show: ShowRecord) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        if let data = try? encoder.encode(show) {
            try? data.write(to: folder(show).appendingPathComponent("show.json"), options: .atomic)
        }
        if let index = shows.firstIndex(where: { $0.id == show.id }) { shows[index] = show } else { shows.insert(show, at: 0) }
    }

    func show(_ id: String) -> ShowRecord? { shows.first { $0.id == id } }

    func write(_ data: Data, for photo: PhotoRecord, in show: ShowRecord) throws {
        try data.write(to: file(photo, in: show), options: .atomic)
    }

    /// Deletes photo files; the caller takes them out of the record.
    func erase(_ ids: [String], in show: ShowRecord) {
        for id in ids {
            try? FileManager.default.removeItem(at: folder(show).appendingPathComponent("photos/\(id).heic"))
        }
    }

    /// Removes a show from the phone: photos, log, sound and share copies.
    func delete(_ show: ShowRecord) {
        closeLog(show)
        try? FileManager.default.removeItem(at: folder(show))
        try? FileManager.default.removeItem(at: shareFolder(show))
        shows.removeAll { $0.id == show.id }
    }

    /// Megabytes a show takes on the phone.
    func size(_ show: ShowRecord) -> Int {
        let files = FileManager.default.enumerator(at: folder(show), includingPropertiesForKeys: [.fileSizeKey])
        var bytes = 0
        while let url = files?.nextObject() as? URL {
            bytes += (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        }
        return bytes / 1_000_000
    }

    func soundFile(_ show: ShowRecord) -> URL {
        var n = 1
        while FileManager.default.fileExists(atPath: folder(show).appendingPathComponent("room-\(n).m4a").path) { n += 1 }
        return folder(show).appendingPathComponent("room-\(n).m4a")
    }

    /// A numbered file of a show's notes, one per time the camera is opened.
    func studyFile(_ show: ShowRecord, _ stem: String, _ ext: String) -> URL {
        var n = 1
        while FileManager.default.fileExists(atPath: folder(show).appendingPathComponent("\(stem)-\(n).\(ext)").path) { n += 1 }
        return folder(show).appendingPathComponent("\(stem)-\(n).\(ext)")
    }

    /// Small copies of pictures, for the lab.
    func frames(_ show: ShowRecord) -> URL { folder(show).appendingPathComponent("frames", isDirectory: true) }

    /// What a show keeps for learning besides its log: the small pictures,
    /// the sound readings and the looks at the stage.
    private func studyItems(_ show: ShowRecord) -> [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder(show), includingPropertiesForKeys: nil)) ?? []
        return all.filter { item in
            let name = item.lastPathComponent
            return name == "frames" || (name.hasPrefix("sound-") && name.hasSuffix(".csv")) || (name.hasPrefix("looks-") && name.hasSuffix(".jsonl"))
        }
    }

    func hasStudy(_ show: ShowRecord) -> Bool { !studyItems(show).isEmpty }

    /// Lets go of the small pictures and readings. The log and the photos stay.
    func dropStudy(_ show: ShowRecord) {
        for item in studyItems(show) { try? FileManager.default.removeItem(at: item) }
        note(show, "study_dropped")
        objectWillChange.send()
    }

    /// A line in the log of a show that is not running, such as what was
    /// done with its photos in the review.
    func note(_ show: ShowRecord, _ kind: String, _ fields: [String: Any] = [:], live: Bool = false) {
        log(show, kind, fields)
        if !live { closeLog(show) }
    }

    /// One line in the show's log.jsonl, for tuning after the night.
    func log(_ show: ShowRecord, _ kind: String, _ fields: [String: Any] = [:]) {
        if logs[show.id] == nil {
            let url = folder(show).appendingPathComponent("log.jsonl")
            if !FileManager.default.fileExists(atPath: url.path) { FileManager.default.createFile(atPath: url.path, contents: nil) }
            let handle = try? FileHandle(forWritingTo: url)
            _ = try? handle?.seekToEnd()
            logs[show.id] = handle
        }
        var line = fields
        line["kind"] = kind
        line["at"] = ISO8601DateFormatter().string(from: Date())
        guard let data = try? JSONSerialization.data(withJSONObject: line, options: [.sortedKeys]) else { return }
        logs[show.id]?.write(data)
        logs[show.id]?.write(Data("\n".utf8))
    }

    func closeLog(_ show: ShowRecord) {
        try? logs[show.id]?.close()
        logs[show.id] = nil
    }

    /// A small finished picture for the grid, cached by photo and look.
    func thumbnail(_ photo: PhotoRecord, in show: ShowRecord, side: Int = 420) async -> UIImage? {
        let look = show.look(for: photo)
        let key = "\(show.id)/\(photo.id)/\(side)/\(look.preset.rawValue)/\(look.strength)/\(look.crop)/\(look.exposure)" as NSString
        if let hit = thumbs.object(forKey: key) { return hit }
        let url = file(photo, in: show)
        let image = await Task.detached(priority: .userInitiated) { Finisher.picture(url, photo: photo, look: look, side: side) }.value
        if let image { thumbs.setObject(image, forKey: key) }
        return image
    }
}

/// Renders a photo with its look at screen size.
enum Finisher {
    static func picture(_ url: URL, photo: PhotoRecord, look: Look, side: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        // Work from a copy big enough that the crop still fills `side`.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side * 2,
        ]
        guard let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let finished = LookEngine.render(CIImage(cgImage: small), faces: photo.faces, iso: nil, look: look, tilt: photo.tilt,
                                         frame: photo.frame)
        guard let cg = LookEngine.context.createCGImage(finished, from: finished.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}
