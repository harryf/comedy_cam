import CoreLocation
import SwiftUI
import UIKit

/// Gets a finished show off the app: into Photos, or as files for AirDrop.
@MainActor
final class Handover: ObservableObject {
    @Published var busy = false
    @Published var done = 0
    @Published var total = 0
    @Published var message = ""

    private let store: ShowStore
    init(store: ShowStore) { self.store = store }

    /// Renders one photo with its look and its labels.
    private func finished(_ photo: PhotoRecord, in show: ShowRecord) async -> Data? {
        let url = store.file(photo, in: show)
        return await Task.detached(priority: .userInitiated) {
            guard let original = try? Data(contentsOf: url) else { return nil }
            return LookEngine.export(original, photo: photo, show: show)
        }.value
    }

    /// Copies the show into Photos, folder "Comedy Cam", one album per
    /// show. Saving again replaces the earlier copies.
    func saveToPhotos(_ id: String) async {
        guard !busy, var show = store.show(id), !show.photos.isEmpty else { return }
        guard await PhotoAlbum.allowed() else { message = "Photos access is off. Settings, IYF Cam."; return }
        busy = true; done = 0; total = show.photos.count; message = ""
        defer { busy = false }
        if !show.saved.isEmpty {
            await PhotoAlbum.remove(Array(show.saved.values))
            show.saved = [:]
        }
        let album = await PhotoAlbum.album(titled: show.albumTitle)
        var location: CLLocation?
        if let lat = show.latitude, let lon = show.longitude { location = CLLocation(latitude: lat, longitude: lon) }
        var failed = 0
        for photo in show.photos {
            if let jpeg = await finished(photo, in: show),
               let asset = try? await PhotoAlbum.add(jpeg, taken: photo.taken, location: location, to: album) {
                show.saved[photo.id] = asset
            } else {
                failed += 1
            }
            done += 1
        }
        store.save(show)
        store.note(show, "to_photos", ["ids": Array(show.saved.keys)])
        message = failed == 0 ? "\(show.saved.count) photos in Photos, album \(show.albumTitle)"
                              : "\(show.saved.count) saved, \(failed) failed"
    }

    /// The share sheet reported that the photos went somewhere. Only a
    /// whole show counts as shared; a few chosen photos do not.
    func sent(_ id: String, whole: Bool = true, ids: [String] = []) {
        if let show = store.show(id), !ids.isEmpty { store.note(show, "shared", ["ids": ids, "whole": whole]) }
        guard whole else { message = "Shared."; return }
        guard var show = store.show(id) else { return }
        show.shared = Date()
        store.save(show)
        message = "Shared. The photos are still on the phone until you delete the show."
    }

    /// The show's notes for learning as one zip file: the log, the sound
    /// readings, the looks at the stage, the small pictures and the room
    /// sound. The photos themselves are not in it.
    func study(_ id: String) async -> URL? {
        guard !busy, let show = store.show(id) else { return nil }
        busy = true; done = 0; total = 1; message = ""
        defer { busy = false }
        let source = store.folder(show)
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("share-study-\(show.id)", isDirectory: true)
        let name = "\(show.id)-learning"
        let zip = await Task.detached(priority: .userInitiated) { () -> URL? in
            let files = FileManager.default
            try? files.removeItem(at: temp)
            let inner = temp.appendingPathComponent(name, isDirectory: true)
            try? files.createDirectory(at: inner, withIntermediateDirectories: true)
            for item in (try? files.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)) ?? []
            where item.lastPathComponent != "photos" {
                try? files.copyItem(at: item, to: inner.appendingPathComponent(item.lastPathComponent))
            }
            // Reading a folder "for uploading" hands back a zip of it.
            var out: URL?
            var failure: NSError?
            NSFileCoordinator().coordinate(readingItemAt: inner, options: .forUploading, error: &failure) { zipped in
                let place = temp.appendingPathComponent(name + ".zip")
                if (try? files.copyItem(at: zipped, to: place)) != nil { out = place }
            }
            try? files.removeItem(at: inner)
            return out
        }.value
        done = 1
        if zip == nil { message = "Could not pack the learning data." }
        return zip
    }

    /// Finished photos as files in a temporary folder, for the share sheet.
    /// Nothing goes into the Photos library on this way out. `only`: these
    /// photos and no others; each keeps its number in the show.
    func files(_ id: String, only: Set<String>? = nil) async -> [URL] {
        guard !busy, let show = store.show(id) else { return [] }
        busy = true; done = 0; total = only?.count ?? show.photos.count; message = ""
        defer { busy = false }
        let folder = store.shareFolder(show)
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var urls: [URL] = []
        let ordered = show.photos.sorted { $0.taken < $1.taken }
        for (index, photo) in ordered.enumerated() where only?.contains(photo.id) ?? true {
            if let jpeg = await finished(photo, in: show) {
                let number = String(index + 1).leftPadded(3)
                let score = String(Int((min(0.99, photo.score) * 100).rounded())).leftPadded(2)
                // A comedian's photo says who, when and which cut.
                let day = DateFormatter()
                day.dateFormat = "yyyy-MM-dd"
                let name = show.kind == .comedian
                    ? "\(day.string(from: photo.taken))_\(Roster.stem(photo)).jpg"
                    : "\(show.id)_\(number)_score\(score).jpg"
                let url = folder.appendingPathComponent(name)
                if (try? jpeg.write(to: url)) != nil { urls.append(url) }
            }
            done += 1
        }
        return urls
    }
}

private extension String {
    func leftPadded(_ width: Int) -> String { String(repeating: "0", count: max(0, width - count)) + self }
}

/// The system share sheet: AirDrop is its first row, Save to Files and the
/// rest follow. `done` hears whether something was sent.
struct ShareSheet: UIViewControllerRepresentable {
    let items: [URL]
    var done: (Bool) -> Void = { _ in }

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        sheet.completionWithItemsHandler = { _, completed, _, _ in done(completed) }
        return sheet
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
