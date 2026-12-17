import SwiftUI
import UIKit

/// Puts a show on Google Drive: one folder per show inside "Comedy Cam",
/// open to anyone with the link. Sending again brings the folder in line
/// with the show on the phone.
@MainActor
final class Gallery: ObservableObject {
    /// The show being sent.
    @Published private(set) var busy: String?
    @Published private(set) var done = 0
    @Published private(set) var total = 0
    @Published private(set) var message = ""
    /// Which show the message is about.
    @Published private(set) var about = ""
    /// Links outlive the show on the phone.
    @Published private(set) var book: [Entry] = Gallery.stored()

    struct Entry: Codable, Identifiable, Equatable {
        var id: String
        var name: String
        var link: String
        var photos: Int
        var updated: Date
    }

    let account: GoogleAccount
    private let store: ShowStore
    /// True while a show runs: nothing is sent then.
    private let show: () -> Bool
    /// False for a self-test, which keeps no links.
    private let keeps: Bool
    private var halted = false

    init(store: ShowStore, account: GoogleAccount, keeps: Bool = true, running show: @escaping () -> Bool) {
        self.store = store; self.account = account; self.keeps = keeps; self.show = show
    }

    func stop() { halted = true }

    // MARK: what the screens ask for

    /// Sends what is missing, replaces what was changed, takes out what was
    /// deleted on the phone. Safe to call again after a break.
    func send(_ id: String) async {
        await work(id) { [self] in
            let copy = try await folder(id)
            let plan = DrivePlan(store.show(id) ?? ShowRecord(id: id, started: Date()))
            total = plan.count
            for gone in plan.drop {
                try check()
                if let file = copy.sent[gone]?.file {
                    do { _ = try await call(DriveCall.trash(file)) } catch DriveFault.missing {}
                }
                edit(id) { $0.sent[gone] = nil }
                done += 1
            }
            // Three at a time: finishing a photo and sending one overlap.
            var queue = plan.add + plan.change
            queue.reverse()
            let line = Line(queue)
            try await withThrowingTaskGroup(of: Void.self) { group in
                for _ in 0..<3 {
                    group.addTask { @MainActor [self] in
                        while let next = line.next() {
                            try check()
                            try await photo(next, of: id)
                            done += 1
                        }
                    }
                }
                try await group.waitForAll()
            }
            edit(id) { $0.updated = Date() }
            guard var show = store.show(id), let drive = show.drive else { return }
            if DrivePlan(show).count == 0 {
                show.shared = Date()
                store.save(show)
            }
            store.note(show, "to_drive", ["added": plan.add.count, "changed": plan.change.count, "dropped": plan.drop.count,
                                          "in_gallery": drive.count, "public": drive.open])
            message = drive.open ? "\(Plural.of(drive.count, "photo")) in the gallery. Share the link."
                                 : "\(Plural.of(drive.count, "photo")) in Drive, but not public. " + DriveFault.notShareable.words
        }
    }

    /// Lets everybody with the link in, or nobody.
    func set(_ id: String, open: Bool) async {
        await work(id) { [self] in
            guard let copy = store.show(id)?.drive else { return }
            if open {
                try await openUp(copy.folder)
            } else {
                do { _ = try await call(DriveCall.close(copy.folder)) } catch DriveFault.missing {}
            }
            edit(id) { $0.open = open }
            if let show = store.show(id) { store.note(show, "drive_public", ["on": open]) }
            message = open ? "Anyone with the link can see it." : "The link no longer opens for others."
        }
    }

    func forget(_ entry: Entry) {
        book.removeAll { $0.id == entry.id }
        write()
    }

    // MARK: steps

    private func work(_ id: String, _ steps: @escaping () async throws -> Void) async {
        guard busy == nil else { return }
        busy = id; about = id; done = 0; total = 0; message = ""; halted = false
        UIApplication.shared.isIdleTimerDisabled = true
        // A short look at another app does not break the upload off.
        let grace = UIApplication.shared.beginBackgroundTask(withName: "drive")
        defer {
            busy = nil
            if !show() { UIApplication.shared.isIdleTimerDisabled = false }
            UIApplication.shared.endBackgroundTask(grace)
        }
        do {
            if !account.signedIn { try await account.signIn() }
            try await steps()
        } catch is CancellationError {
            message = show() ? "Paused: a show is running. Send the rest afterwards." : "Stopped. Tap again to carry on."
        } catch {
            let fault = (error as? DriveFault) ?? .other(error.localizedDescription)
            message = fault.words
            if let show = store.show(id) { store.note(show, "drive_fault", ["why": fault.words, "done": done, "of": total]) }
        }
        remember(id)
    }

    private func check() throws {
        if halted || show() { throw CancellationError() }
    }

    /// The show's folder, made and opened up when it is not there, with the
    /// record brought in line with what the folder really holds.
    private func folder(_ id: String) async throws -> DriveCopy {
        guard let show = store.show(id) else { throw DriveFault.missing }
        var copy = show.drive
        if let old = copy {
            do {
                let seen: DriveCall.File = try await read(DriveCall.look(at: old.folder))
                if seen.trashed == true { copy = nil }
            } catch DriveFault.missing { copy = nil }
        }
        if copy == nil {
            let made: DriveCall.File = try await read(DriveCall.makeFolder(DriveCopy.folderName(show), in: try await home(), kind: "gallery"), again: false)
            copy = DriveCopy(folder: made.id, link: made.webViewLink ?? "https://drive.google.com/drive/folders/\(made.id)")
            keep(copy, for: id)
        }
        guard var now = copy else { throw DriveFault.missing }
        if !now.open {
            do { try await openUp(now.folder); now.open = true } catch DriveFault.notShareable { now.open = false }
        }
        var there: [String: DriveCopy.Sent] = [:]
        var page: String?
        repeat {
            let part: DriveCall.Page = try await read(DriveCall.inside(now.folder, page: page))
            for file in part.files {
                guard let photo = file.appProperties?["photo"], let mark = file.appProperties?["mark"] else { continue }
                there[photo] = .init(file: file.id, mark: mark)
            }
            page = part.nextPageToken
        } while page != nil
        for (photo, sent) in now.sent where there[photo] == nil {
            there[photo] = .init(file: sent.file, mark: sent.mark, gone: true)
        }
        now.sent = there
        keep(now, for: id)
        return now
    }

    /// "Comedy Cam" in My Drive. Found by its mark, so it may be renamed or
    /// moved, and both phones use the same one.
    private func home() async throws -> String {
        let found: DriveCall.Page = try await read(DriveCall.findHome())
        if let first = found.files.first { return first.id }
        let made: DriveCall.File = try await read(DriveCall.makeFolder("Comedy Cam", in: nil, kind: "home"), again: false)
        return made.id
    }

    private func openUp(_ folder: String) async throws {
        do { _ = try await call(DriveCall.open(folder)) } catch DriveFault.other { throw DriveFault.notShareable }
    }

    private func photo(_ photoID: String, of id: String) async throws {
        guard let show = store.show(id), let photo = show.photos.first(where: { $0.id == photoID }) else { return }
        let source = store.file(photo, in: show)
        let jpeg = await Task.detached(priority: .userInitiated) { () -> Data? in
            guard let original = try? Data(contentsOf: source) else { return nil }
            return LookEngine.export(original, photo: photo, show: show)
        }.value
        guard let jpeg else { throw DriveFault.other("photo \(photo.id) could not be finished") }
        let mark = DriveCopy.mark(photo, in: show)
        let old = show.drive?.sent[photoID]
        guard let folder = show.drive?.folder else { throw DriveFault.missing }
        do {
            let file = try await upload(jpeg, DriveCall.upload(name: DriveCopy.fileName(photo), photo: photoID, mark: mark,
                                                               bytes: jpeg.count, into: folder, replacing: old?.file))
            edit(id) { $0.sent[photoID] = .init(file: file, mark: mark) }
        } catch DriveFault.missing where old != nil {
            edit(id) { $0.sent[photoID]?.gone = true }
        }
    }

    /// One photo, carried on where it stopped when the connection breaks,
    /// so a lost answer never makes a second copy.
    private func upload(_ data: Data, _ opening: URLRequest) async throws -> String {
        let (_, opened) = try await call(opening)
        guard let place = opened.value(forHTTPHeaderField: "Location"), let session = URL(string: place) else {
            throw DriveFault.other("no place to upload to")
        }
        var from = 0, tries = 0, broken = false
        while true {
            try check()
            do {
                let answer: (Data, HTTPURLResponse)
                if broken {
                    answer = try await once(DriveCall.ask(session, of: data.count), body: Data())
                } else {
                    answer = try await once(DriveCall.send(to: session, from: from, of: data.count), body: Data(data[from...]))
                }
                if answer.1.statusCode == 308 {
                    from = min(DriveCall.arrived(answer.1.value(forHTTPHeaderField: "Range")), data.count - 1)
                    broken = false
                    continue
                }
                guard let file = try? JSONDecoder().decode(DriveCall.File.self, from: answer.0) else { throw DriveFault.other("unreadable answer") }
                return file.id
            } catch let fault as DriveFault where fault.passing && tries < 6 {
                broken = true; tries += 1
                try await Task.sleep(for: .seconds(min(32, pow(2, Double(tries - 1))) + .random(in: 0...1)))
            }
        }
    }

    // MARK: the wire

    private func read<T: Decodable>(_ request: URLRequest, again: Bool = true) async throws -> T {
        let (data, _) = try await call(request, again: again)
        guard let value = try? JSONDecoder().decode(T.self, from: data) else { throw DriveFault.other("unreadable answer") }
        return value
    }

    /// Asks, and asks again after a pause when Google is busy or the
    /// connection hiccups. `again`: false where a second try could make a
    /// second folder.
    private func call(_ request: URLRequest, again: Bool = true) async throws -> (Data, HTTPURLResponse) {
        var tries = 0
        while true {
            do { return try await once(request) } catch let fault as DriveFault where fault.passing && again && tries < 4 {
                tries += 1
                try await Task.sleep(for: .seconds(pow(2, Double(tries - 1)) + .random(in: 0...1)))
                try check()
            }
        }
    }

    private func once(_ request: URLRequest, body: Data? = nil) async throws -> (Data, HTTPURLResponse) {
        var refused: String?
        while true {
            let token = try await account.token(stale: refused)
            var signed = request
            signed.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let data: Data, response: URLResponse
            do {
                if let body { (data, response) = try await URLSession.shared.upload(for: signed, from: body) }
                else { (data, response) = try await URLSession.shared.data(for: signed) }
            } catch { throw DriveFault.offline }
            guard let answer = response as? HTTPURLResponse else { throw DriveFault.offline }
            if (200..<300).contains(answer.statusCode) || answer.statusCode == 308 { return (data, answer) }
            if answer.statusCode == 401, refused == nil { refused = token; continue }
            throw DriveCall.fault(answer.statusCode, data)
        }
    }

    // MARK: the record

    /// The show may be edited in the review meanwhile, or deleted: always
    /// change the newest record, and never bring a deleted one back.
    private func edit(_ id: String, _ change: (inout DriveCopy) -> Void) {
        guard var show = store.show(id), var copy = show.drive else { return }
        change(&copy)
        show.drive = copy
        store.save(show)
    }
    private func keep(_ copy: DriveCopy?, for id: String) {
        guard var show = store.show(id) else { return }
        show.drive = copy
        store.save(show)
    }

    private func remember(_ id: String) {
        guard keeps, let show = store.show(id), let copy = show.drive else { return }
        book.removeAll { $0.id == copy.folder }
        book.insert(Entry(id: copy.folder, name: DriveCopy.folderName(show), link: copy.link, photos: copy.count, updated: copy.updated), at: 0)
        write()
    }
    private func write() {
        if let data = try? JSONEncoder().encode(book) { UserDefaults.standard.set(data, forKey: "galleries") }
    }
    private static func stored() -> [Entry] {
        UserDefaults.standard.data(forKey: "galleries").flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
    }

    /// The photos still to send, handed out one by one.
    @MainActor private final class Line {
        private var rest: [String]
        init(_ rest: [String]) { self.rest = rest }
        func next() -> String? { rest.popLast() }
    }

    // MARK: self-test

    /// `-selftest drive`: says what is there; with `show <id>`, sends a real one; with `send`, puts a made-up
    /// show on Drive, changes it, sends again, looks at the link as a
    /// stranger, and trashes it.
    static func test(_ say: (String) -> Void) async {
        let account = GoogleAccount()
        say("drive client ID in the build \(account.ready), signed in \(account.signedIn)")
        // `show <start of its id>`: a real show on the phone, as by a tap.
        if let at = CommandLine.arguments.firstIndex(of: "show"), CommandLine.arguments.count > at + 1 {
            let store = ShowStore(), wanted = CommandLine.arguments[at + 1]
            guard account.signedIn, let show = store.shows.first(where: { $0.id.hasPrefix(wanted) }) else {
                say("drive: not signed in, or no show \(wanted)"); return
            }
            let gallery = Gallery(store: store, account: account) { false }
            let start = Date()
            await gallery.send(show.id)
            UserDefaults.standard.synchronize()
            let now = store.show(show.id)
            say("drive \(show.id): \(gallery.message) \(Int(Date().timeIntervalSince(start))) s, still to do: \(now.flatMap { DrivePlan($0).words } ?? "nothing")")
            say("drive link \(now?.drive?.link ?? "none")")
            return
        }
        guard CommandLine.arguments.contains("send") else { return }
        let store = ShowStore(root: Tour.shelf())
        guard var show = store.shows.first else { return }
        show.title = "Self-test"; show.drive = nil; show.shared = nil
        store.save(show)
        let gallery = Gallery(store: store, account: account, keeps: false) { false }
        let start = Date()
        await gallery.send(show.id)
        say("drive sent in \(Int(Date().timeIntervalSince(start))) s: \(gallery.message)")
        guard let copy = store.show(show.id)?.drive else { return }
        func stranger() async -> String {
            let session = URLSession(configuration: .ephemeral)
            guard let url = URL(string: copy.link), let (data, response) = try? await session.data(from: url) else { return "no answer" }
            let inside = String(decoding: data, as: UTF8.self).contains("Self-test")
            return "\((response as? HTTPURLResponse)?.statusCode ?? 0) at \(response.url?.host ?? "-"), names the show \(inside)"
        }
        say("drive link seen by a stranger: \(await stranger())")
        var changed = store.show(show.id)!
        changed.photos[0].look = Look(preset: .mono)
        changed.photos.removeLast()
        store.save(changed)
        say("drive plan after one change and one delete: \(DrivePlan(changed).words ?? "nothing")")
        await gallery.send(show.id)
        say("drive sent again: \(gallery.message) plan now: \(DrivePlan(store.show(show.id)!).words ?? "nothing")")
        let held: DriveCall.Page? = try? await gallery.read(DriveCall.inside(copy.folder, page: nil))
        say("drive folder holds \(held?.files.count ?? -1) files for \(changed.photos.count) photos")
        await gallery.set(show.id, open: false)
        say("drive closed: \(gallery.message) A stranger now: \(await stranger())")
        let gone = (try? await gallery.call(DriveCall.trash(copy.folder))) != nil
        say("drive test gallery put in the trash \(gone)")
    }
}

/// A show's gallery in the review: the way to Drive, then the link.
struct GalleryPanel: View {
    let show: ShowRecord
    @EnvironmentObject private var gallery: Gallery
    @EnvironmentObject private var running: Show
    @State private var ask = false
    @State private var askClose = false

    private var locked: Bool { running.active || gallery.busy != nil || show.photos.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let copy = show.drive { panel(copy) } else if gallery.busy != show.id {
                BigButton(title: "Google Drive", icon: "link", kind: .quiet, height: 50) { ask = true }
                    .accessibilityLabel("Make a public gallery on Google Drive")
                    .disabled(locked).opacity(locked ? 0.5 : 1)
            }
            if gallery.busy == show.id {
                HStack(spacing: 12) {
                    ProgressView(value: Double(gallery.done), total: Double(max(1, gallery.total))) {
                        Text(gallery.total == 0 ? "Asking Google Drive" : "\(gallery.done) of \(gallery.total) sent")
                            .font(.footnote).monospacedDigit()
                    }
                    Button("Stop") { gallery.stop() }.font(.subheadline.weight(.semibold)).frame(minHeight: Brand.touch)
                }
            } else if gallery.about == show.id, !gallery.message.isEmpty {
                Text(gallery.message).font(.footnote).foregroundStyle(Brand.muted)
            }
        }
        .confirmationDialog("Put \(Plural.of(show.photos.count, "photo")) in a public gallery?", isPresented: $ask, titleVisibility: .visible) {
            Button("Make the gallery") { Task { await gallery.send(show.id) } }
        } message: {
            Text("They go into a folder of their own on Google Drive. Anyone who has the link can see and download them.")
        }
        .confirmationDialog("Close the public link?", isPresented: $askClose, titleVisibility: .visible) {
            Button("Close the link", role: .destructive) { Task { await gallery.set(show.id, open: false) } }
        } message: {
            Text("The photos stay in your Drive. People you sent the link to can no longer open it.")
        }
    }

    private func panel(_ copy: DriveCopy) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: copy.open ? "link" : "lock.fill").foregroundStyle(copy.open ? Brand.green : Brand.amber)
                Text("\(copy.open ? "Public gallery" : "Gallery, not public") · \(copy.count)").font(.subheadline.monospacedDigit())
                Spacer(minLength: 0)
                Menu {
                    if let url = URL(string: copy.link) {
                        Link(destination: url) { Label("Open in Google Drive", systemImage: "arrow.up.right.square") }
                    }
                    if copy.open {
                        Button(role: .destructive) { askClose = true } label: { Label("Close the public link", systemImage: "lock") }
                            .disabled(locked)
                    } else {
                        Button { Task { await gallery.set(show.id, open: true) } } label: { Label("Make it public", systemImage: "link") }
                            .disabled(locked)
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: Brand.touch, height: Brand.touch).contentShape(Rectangle())
                }
                .accessibilityLabel("More about the gallery")
            }
            if copy.open, let url = URL(string: copy.link) {
                LinkButtons(url: url)
            }
            if let words = DrivePlan(show).words, gallery.busy != show.id {
                HStack(spacing: 10) {
                    Text(words).font(.footnote).foregroundStyle(Brand.muted)
                    Spacer(minLength: 0)
                    Button("Update") { Task { await gallery.send(show.id) } }
                        .font(.subheadline.weight(.semibold)).frame(minHeight: Brand.touch).disabled(locked)
                }
            }
        }
        .padding(.horizontal, 14).padding(.bottom, 10).padding(.top, 2)
        .background(Brand.panel, in: RoundedRectangle(cornerRadius: Brand.cardRadius, style: .continuous))
    }
}

/// Send a gallery's link on, or copy it.
struct LinkButtons: View {
    let url: URL
    @State private var copied = false

    var body: some View {
        HStack(spacing: 10) {
            ShareLink(item: url) { BigLabel(title: "Send link", icon: "square.and.arrow.up", kind: .quiet, height: 46) }
                .buttonStyle(Press())
            BigButton(title: copied ? "Copied" : "Copy", icon: copied ? "checkmark" : "doc.on.doc", kind: .quiet, height: 46) {
                UIPasteboard.general.url = url
                copied = true
                Task { try? await Task.sleep(for: .seconds(2)); copied = false }
            }
            .accessibilityLabel("Copy the link")
        }
    }
}

/// A gallery whose show is no longer on the phone: its name and its link.
struct GalleryCard: View {
    let entry: Gallery.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                Text(entry.name).font(Brand.display(.title3)).textCase(.uppercase).kerning(0.4)
                    .foregroundStyle(Brand.cream).lineLimit(3)
                Text("\(Plural.of(entry.photos, "photo")) · sent \(entry.updated.formatted(date: .abbreviated, time: .shortened))")
                    .font(.footnote.monospacedDigit()).foregroundStyle(Brand.muted)
            }
            if let url = URL(string: entry.link) { LinkButtons(url: url) }
        }
        .card()
    }
}

/// Google Drive in the settings: whose Drive.
struct GallerySettings: View {
    @EnvironmentObject private var gallery: Gallery
    @EnvironmentObject private var account: GoogleAccount
    @State private var trouble = ""

    var body: some View {
        Section {
            if account.signedIn {
                LabeledContent("Signed in", value: account.who.isEmpty ? "Yes" : account.who)
                Button("Sign out on this phone", role: .destructive) { account.signOut() }.disabled(gallery.busy != nil)
            } else {
                Button("Sign in to Google") {
                    Task {
                        trouble = ""
                        do { try await account.signIn() } catch { trouble = (error as? DriveFault)?.words ?? error.localizedDescription }
                    }
                }
            }
            if !trouble.isEmpty { Text(trouble).foregroundStyle(.secondary) }
        } header: { Text("Google Drive") } footer: {
            Text("A show can go to your Google Drive as a gallery: a folder of its own inside Comedy Cam, open to anyone who has the link. The app sees only the files it made. The links are under Galleries, also after a show is deleted from the phone.")
        }
    }
}
