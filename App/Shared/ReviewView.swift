import SwiftUI

/// Every show on the phone, newest first, then the galleries on Google
/// Drive whose show is gone from the phone.
struct ShowsView: View {
    @EnvironmentObject private var store: ShowStore
    @EnvironmentObject private var gallery: Gallery
    @EnvironmentObject private var running: Show
    @Environment(\.dismiss) private var dismiss
    @State private var doomed: ShowRecord?
    @State private var opened: String?
    @State private var sizes: [String: Int] = [:]

    var body: some View {
        NavigationStack {
            Group {
                if store.shows.isEmpty, away.isEmpty {
                    EmptyState(icon: "photo.stack", title: "No shows yet",
                               text: "Start a show and the photos of every laugh land here.")
                } else {
                    list
                }
            }
            .background(Brand.ink)
            .navigationDestination(item: $opened) { id in ReviewView(showID: id) }
            .confirmationDialog(doomed.map(Farewell.question) ?? "", isPresented: Binding(
                get: { doomed != nil }, set: { if !$0 { doomed = nil } }), titleVisibility: .visible) {
                Button("Delete show", role: .destructive) {
                    if let doomed { store.delete(doomed) }
                    doomed = nil
                }
            } message: {
                Text(doomed.map(Farewell.detail) ?? "")
            }
            .navigationTitle("Galleries")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task(id: store.shows.map { "\($0.id) \($0.photos.count)" }) {
                for show in store.shows {
                    sizes[show.id] = store.size(show)
                    await Task.yield()
                }
            }
        }
    }

    /// Galleries with no show on this phone any more.
    private var away: [Gallery.Entry] {
        let here = Set(store.shows.compactMap { $0.drive?.folder })
        return gallery.book.filter { !here.contains($0.id) }
    }

    private func line(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(Brand.muted)
            .listRowSeparator(.hidden).listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 8, leading: Brand.pad, bottom: 2, trailing: Brand.pad))
    }

    private var list: some View {
        List {
            if !store.shows.isEmpty { line(summary) }
            ForEach(store.shows) { show in
                Button { opened = show.id } label: {
                    ShowCard(show: show, megabytes: sizes[show.id], live: running.current == show.id)
                }
                .buttonStyle(Press())
                .listRowSeparator(.hidden).listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 6, leading: Brand.pad, bottom: 6, trailing: Brand.pad))
                .swipeActions {
                    if running.current != show.id {
                        Button("Delete") { doomed = show }.tint(Brand.red)
                    }
                }
                .contextMenu {
                    Button { opened = show.id } label: { Label("Open", systemImage: "photo.on.rectangle") }
                    if running.current != show.id {
                        Button(role: .destructive) { doomed = show } label: { Label("Delete show", systemImage: "trash") }
                    }
                }
            }
            if !away.isEmpty { line("Only on Google Drive") }
            ForEach(away) { entry in
                GalleryCard(entry: entry)
                    .listRowSeparator(.hidden).listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 6, leading: Brand.pad, bottom: 6, trailing: Brand.pad))
                    .swipeActions { Button("Forget") { gallery.forget(entry) } }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private var summary: String {
        let photos = store.shows.reduce(0) { $0 + $1.photos.count }
        let megabytes = store.shows.reduce(0) { $0 + (sizes[$1.id] ?? 0) }
        return "\(Plural.of(store.shows.count, "show")) · \(Plural.of(photos, "photo")) · \(Plural.megabytes(megabytes)) on this phone"
    }
}

/// Counts with the right word behind them.
enum Plural {
    static func of(_ count: Int, _ word: String) -> String { "\(count) \(word)\(count == 1 ? "" : "s")" }
    static func megabytes(_ count: Int?) -> String {
        guard let count else { return "… MB" }
        return count < 1 ? "<1 MB" : "\(count) MB"
    }
}

/// One show in the list: its best photo, its name, and where it stands.
struct ShowCard: View {
    let show: ShowRecord
    let megabytes: Int?
    let live: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            cover
            VStack(alignment: .leading, spacing: 5) {
                Text(show.heading).font(Brand.display(.title3)).textCase(.uppercase).kerning(0.4)
                    .foregroundStyle(Brand.cream).lineLimit(2).multilineTextAlignment(.leading)
                Text(show.whenLine).font(.subheadline).foregroundStyle(Brand.muted).lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text("\(Plural.of(show.photos.count, "photo")) · \(Plural.of(show.laughs, "laugh")) · \(Plural.megabytes(megabytes))")
                    .font(.footnote.monospacedDigit()).foregroundStyle(Brand.muted).lineLimit(1).minimumScaleFactor(0.8)
                StateLine(show: show, live: live)
            }
            Spacer(minLength: 0)
        }
        .card()
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .contentShape(Rectangle())
    }

    @ViewBuilder private var cover: some View {
        if let best = show.photos.max(by: { $0.score < $1.score }) {
            Thumb(show: show, photo: best, side: 240)
                .frame(width: 80, height: 80)
                .clipShape(RoundedRectangle(cornerRadius: Brand.tileRadius, style: .continuous))
        } else {
            RoundedRectangle(cornerRadius: Brand.tileRadius, style: .continuous).fill(Brand.raised)
                .frame(width: 84, height: 84)
                .overlay { Image(systemName: "photo").font(.title2).foregroundStyle(Brand.muted) }
        }
    }
}

/// Where a show's photos are: still only here, sent on, in Photos.
struct StateLine: View {
    let show: ShowRecord
    let live: Bool

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { marks }
            VStack(alignment: .leading, spacing: 3) { marks }
        }
        .font(.footnote.weight(.semibold))
    }

    @ViewBuilder private var marks: some View {
        if live {
            mark("record.circle.fill", "Recording now", .bad)
        } else if show.shared != nil {
            mark("checkmark.circle.fill", "Shared", .good)
        } else if show.drive == nil {
            mark("circle.dashed", "Only on this phone", .wait)
        }
        if show.drive != nil { mark("link", "Gallery", .good) }
        if !show.saved.isEmpty { mark("photo.fill.on.rectangle.fill", "In Photos", .good) }
    }

    private func mark(_ icon: String, _ text: String, _ tone: Tone) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
            Text(text)
        }
        .foregroundStyle(tone.color).lineLimit(1).fixedSize()
    }
}

/// What the phone asks before a show is deleted.
enum Farewell {
    static func question(_ show: ShowRecord) -> String {
        "Delete this show and its \(show.photos.count) photos from the phone?"
    }

    static func detail(_ show: ShowRecord) -> String {
        var parts: [String] = []
        if let shared = show.shared {
            parts.append("Shared on \(shared.formatted(date: .abbreviated, time: .shortened)).")
        } else {
            parts.append("Not shared from this phone yet.")
        }
        if show.saved.isEmpty {
            parts.append(show.shared == nil && show.drive == nil ? "Not in Photos either: these are the only copies." : "Not copied to Photos.")
        } else {
            parts.append("Copies in Photos stay.")
        }
        if let drive = show.drive {
            parts.append("The gallery on Google Drive stays, with \(Plural.of(drive.count, "photo")); its link stays under Galleries.")
        }
        return parts.joined(separator: " ")
    }
}

/// After the show: the photos first, then the way out by the share sheet
/// (AirDrop and the rest) or into Photos, and one look for all of them.
struct ReviewView: View {
    let showID: String
    /// Shown by itself after a show, so it needs its own way out.
    var closes = false
    @EnvironmentObject private var store: ShowStore
    @EnvironmentObject private var handover: Handover
    @EnvironmentObject private var running: Show
    @Environment(\.dismiss) private var dismiss
    /// Compact means the phone is held on its side.
    @Environment(\.verticalSizeClass) private var tallness
    @State private var byScore = true
    @State private var sharing: Shared?
    @State private var askDelete = false
    @State private var askDeletePicked = false
    @State private var askDropStudy = false
    @State private var place = ""
    @State private var lookOpen = false
    @State private var picking = false
    @State private var picked: Set<String> = []
    @State private var opened: String?

    struct Shared: Identifiable { let id = UUID(); let urls: [URL]; let whole: Bool; var ids: [String] = []; var study = false }

    private var show: ShowRecord? { store.show(showID) }

    var body: some View {
        Group {
            if let show {
                Group {
                    if tallness == .compact {
                        // On its side: the show on the left, its photos on the right.
                        HStack(alignment: .top, spacing: 0) {
                            ScrollView { about(show).padding(Brand.pad) }.frame(width: 300)
                            ScrollView { photos(show).padding(Brand.pad) }
                        }
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 14) {
                                about(show)
                                photos(show)
                            }
                            .padding(Brand.pad)
                        }
                    }
                }
                .safeAreaInset(edge: .bottom) { if picking { pickBar(show) } }
                .navigationTitle("")
                .onAppear { place = show.place ?? "" }
            } else {
                EmptyState(icon: "trash", title: "Gone", text: "This show is no longer on the phone.")
            }
        }
        .background(Brand.ink)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $opened) { id in PhotoPager(showID: showID, start: id, byScore: byScore) }
        .toolbar {
            if closes {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            ToolbarItem(placement: closes ? .cancellationAction : .primaryAction) {
                Menu {
                    if let show, store.hasStudy(show), running.current != showID {
                        Button {
                            Task {
                                if let zip = await handover.study(showID) { sharing = Shared(urls: [zip], whole: false, study: true) }
                            }
                        } label: { Label("Send learning data", systemImage: "chart.xyaxis.line") }
                            .disabled(handover.busy)
                        Button(role: .destructive) { askDropStudy = true } label: {
                            Label("Delete learning data", systemImage: "eraser")
                        }
                    }
                    Button(role: .destructive) { askDelete = true } label: { Label("Delete show", systemImage: "trash") }
                        .disabled(running.current == showID)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("More")
            }
        }
        .confirmationDialog(show.map(Farewell.question) ?? "", isPresented: $askDelete, titleVisibility: .visible) {
            Button("Delete show", role: .destructive) {
                if let show { store.delete(show) }
                dismiss()
            }
        } message: {
            Text(show.map(Farewell.detail) ?? "")
        }
        .confirmationDialog("Delete this show's learning data?", isPresented: $askDropStudy, titleVisibility: .visible) {
            Button("Delete learning data", role: .destructive) { if let show { store.dropStudy(show) } }
        } message: {
            Text("The small copies of every shot, the pictures of the room and the readings go. The photos and the log stay.")
        }
        .confirmationDialog("Delete \(Plural.of(picked.count, "photo")) from this show?", isPresented: $askDeletePicked,
                            titleVisibility: .visible) {
            Button("Delete \(Plural.of(picked.count, "photo"))", role: .destructive) {
                if let show { remove(picked, from: show) }
                picked = []
                picking = false
            }
        } message: {
            Text("They go from the phone. Copies already shared or in Photos stay. A gallery on Google Drive loses them at its next update.")
        }
        .sheet(item: $sharing) { shared in
            ShareSheet(items: shared.urls) { sent in
                guard sent else { return }
                if shared.study {
                    if let show { store.note(show, "study_sent") }
                } else {
                    handover.sent(showID, whole: shared.whole, ids: shared.ids)
                }
            }
        }
    }

    // MARK: parts

    private func about(_ show: ShowRecord) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            header(show)
            actions(show)
            details(show)
        }
    }

    private func photos(_ show: ShowRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            gridHeader(show)
            if show.photos.isEmpty {
                Text("No photos in this show.").font(.subheadline).foregroundStyle(Brand.muted)
            } else {
                grid(show)
            }
        }
    }

    private func header(_ show: ShowRecord) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(show.heading).font(Brand.display(.largeTitle)).textCase(.uppercase).kerning(0.5)
                .foregroundStyle(Brand.cream).lineLimit(2).minimumScaleFactor(0.7)
            Text("\(show.whenLine) · \(Plural.of(show.photos.count, "photo")) · \(Plural.of(show.laughs, "laugh"))")
                .font(.subheadline.monospacedDigit()).foregroundStyle(Brand.muted)
            StateLine(show: show, live: running.current == show.id).padding(.top, 2)
        }
    }

    private func actions(_ show: ShowRecord) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                BigButton(title: "Share all", icon: "square.and.arrow.up", height: 50) {
                    Task {
                        let urls = await handover.files(show.id)
                        if !urls.isEmpty { sharing = Shared(urls: urls, whole: true, ids: show.photos.map(\.id)) }
                    }
                }
                BigButton(title: show.saved.isEmpty ? "To Photos" : "Again", icon: "square.and.arrow.down",
                          kind: .quiet, height: 50) {
                    Task { await handover.saveToPhotos(show.id) }
                }
                .accessibilityLabel(show.saved.isEmpty ? "Copy to Photos" : "Copy to Photos again")
            }
            .disabled(handover.busy || show.photos.isEmpty)
            .opacity(handover.busy || show.photos.isEmpty ? 0.5 : 1)
            if handover.busy {
                ProgressView(value: Double(handover.done), total: Double(max(1, handover.total))) {
                    Text("Finishing photo \(handover.done) of \(handover.total)").font(.footnote).monospacedDigit()
                }
            } else if !handover.message.isEmpty {
                Text(handover.message).font(.footnote).foregroundStyle(Brand.muted)
            } else if show.shared == nil, show.saved.isEmpty {
                Text("Share all sends the finished photos by AirDrop or to Files.")
                    .font(.footnote).foregroundStyle(Brand.muted)
            }
            GalleryPanel(show: show)
            if let shared = show.shared, !handover.busy, running.current != show.id {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Brand.green)
                    Text("Shared \(shared.formatted(date: .abbreviated, time: .shortened))").font(.subheadline)
                    Spacer(minLength: 0)
                    Button("Free the space") { askDelete = true }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Brand.redSoft)
                        .frame(minHeight: Brand.touch)
                }
                .padding(.horizontal, 14)
                .background(Brand.panel, in: RoundedRectangle(cornerRadius: Brand.cardRadius, style: .continuous))
            }
        }
    }

    /// The look and the venue: one line each until opened.
    private func details(_ show: ShowRecord) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.easeOut(duration: 0.2)) { lookOpen.toggle() } } label: {
                HStack(spacing: 10) {
                    Image(systemName: "wand.and.stars").foregroundStyle(Brand.yellow).frame(width: 24)
                    Text("Look").foregroundStyle(Brand.cream)
                    Spacer(minLength: 0)
                    Text(show.look.summary).foregroundStyle(Brand.muted).lineLimit(1)
                    Image(systemName: "chevron.down").font(.footnote.weight(.bold)).foregroundStyle(Brand.muted)
                        .rotationEffect(.degrees(lookOpen ? 180 : 0))
                }
                .frame(minHeight: Brand.touch)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if lookOpen {
                LookControls(look: Binding(get: { show.look }, set: { change in
                    var edited = show; edited.look = change; store.save(edited)
                }))
                .padding(.vertical, 10)
            }
            Divider().overlay(Brand.faint)
            HStack(spacing: 10) {
                Image(systemName: "mappin.and.ellipse").foregroundStyle(Brand.yellow).frame(width: 24)
                TextField("Venue", text: $place)
                    .submitLabel(.done)
                    .onSubmit {
                        var edited = show
                        edited.place = place.isEmpty ? nil : place
                        store.save(edited)
                        if let lat = show.latitude, let lon = show.longitude, !place.isEmpty {
                            Locator.remember(place, latitude: lat, longitude: lon)
                        }
                    }
            }
            .frame(minHeight: Brand.touch)
        }
        .padding(.horizontal, 14).padding(.vertical, 2)
        .background(Brand.panel, in: RoundedRectangle(cornerRadius: Brand.cardRadius, style: .continuous))
    }

    private func gridHeader(_ show: ShowRecord) -> some View {
        HStack(spacing: 14) {
            Text(picking ? "\(picked.count) chosen" : "Photos").font(Brand.display(.title3)).textCase(.uppercase)
                .kerning(0.4).foregroundStyle(Brand.cream).monospacedDigit()
            Spacer(minLength: 0)
            Menu {
                Picker("Order", selection: $byScore) {
                    Text("Best first").tag(true)
                    Text("In show order").tag(false)
                }
            } label: {
                Label(byScore ? "Best first" : "Show order", systemImage: "arrow.up.arrow.down")
                    .font(.subheadline.weight(.semibold)).frame(minHeight: Brand.touch)
            }
            Button(picking ? "Done" : "Select") {
                picking.toggle()
                picked = []
            }
            .font(.subheadline.weight(.semibold)).frame(minHeight: Brand.touch)
            .disabled(show.photos.isEmpty)
        }
    }

    private func ordered(_ show: ShowRecord) -> [PhotoRecord] {
        byScore ? show.photos.sorted { $0.score > $1.score } : show.photos.sorted { $0.taken < $1.taken }
    }

    private func grid(_ show: ShowRecord) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 6)], spacing: 6) {
            ForEach(ordered(show)) { photo in
                Button {
                    if picking {
                        if picked.contains(photo.id) { picked.remove(photo.id) } else { picked.insert(photo.id) }
                    } else {
                        opened = photo.id
                    }
                } label: {
                    Tile(show: show, photo: photo, picking: picking, picked: picked.contains(photo.id))
                }
                .buttonStyle(Press())
            }
        }
    }

    /// What to do with the chosen photos.
    private func pickBar(_ show: ShowRecord) -> some View {
        HStack(spacing: 10) {
            BigButton(title: "Share", icon: "square.and.arrow.up", on: !picked.isEmpty && !handover.busy, height: 46) {
                Task {
                    let urls = await handover.files(show.id, only: picked)
                    if !urls.isEmpty { sharing = Shared(urls: urls, whole: picked.count == show.photos.count, ids: Array(picked)) }
                }
            }
            BigButton(title: "Delete", icon: "trash", kind: .danger, on: !picked.isEmpty && !handover.busy, height: 46) {
                askDeletePicked = true
            }
        }
        .padding(.horizontal, Brand.pad).padding(.vertical, 10)
        .background(.bar)
    }

    private func remove(_ ids: Set<String>, from show: ShowRecord) {
        var edited = show
        let gone = show.photos.filter { ids.contains($0.id) }
        edited.photos.removeAll { ids.contains($0.id) }
        store.erase(Array(ids), in: show)
        store.save(edited)
        store.note(show, "deleted", ["ids": gone.map(\.id), "scores": gone.map { ($0.score * 100).rounded() / 100 }],
                   live: running.current == show.id)
    }
}

extension Look {
    /// The look in a few words, for the closed line.
    var summary: String {
        var parts = [preset == .none ? preset.title : "\(preset.title) \(Int((strength * 100).rounded()))%"]
        if crop { parts.append("cropped") }
        return parts.joined(separator: ", ")
    }
}

/// One photo in the grid, with what is worth knowing at a glance.
struct Tile: View {
    let show: ShowRecord
    let photo: PhotoRecord
    let picking: Bool
    let picked: Bool

    var body: some View {
        Thumb(show: show, photo: photo)
            .overlay(alignment: .bottomLeading) {
                HStack(spacing: 3) {
                    if let cut = photo.cut {
                        Image(systemName: cut == .close ? "person.crop.square" : "figure.stand")
                        if let who = photo.who { Text("\(who)") }
                    } else {
                        Image(systemName: photo.byHand ? "hand.tap.fill" : "face.smiling")
                        if !photo.byHand { Text("\(photo.laughing)") }
                    }
                }
                .font(.caption2.weight(.bold).monospacedDigit()).foregroundStyle(Brand.cream)
                .padding(.horizontal, 6).padding(.vertical, 3)
                .background(Brand.glass, in: Capsule()).padding(5)
            }
            .overlay(alignment: .bottomTrailing) {
                if photo.look != nil {
                    Image(systemName: "wand.and.stars").font(.caption2.weight(.bold)).foregroundStyle(Brand.yellow)
                        .padding(5).background(Brand.glass, in: Circle()).padding(5)
                }
            }
            .overlay(alignment: .topLeading) {
                if photo.liked == true {
                    Image(systemName: "heart.fill").font(.caption2.weight(.bold)).foregroundStyle(Brand.redSoft)
                        .padding(5).background(Brand.glass, in: Circle()).padding(5)
                }
            }
            .overlay(alignment: .topTrailing) {
                if picking {
                    Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(picked ? Brand.yellow : Brand.cream)
                        .background(Brand.glass, in: Circle()).padding(5)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Brand.tileRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Brand.tileRadius, style: .continuous)
                    .strokeBorder(Brand.yellow, lineWidth: picked ? 3 : 0)
            }
            .opacity(picking && !picked ? 0.7 : 1)
            .accessibilityLabel(photo.byHand ? "Photo taken by hand" : "Photo, \(photo.laughing) laughing")
            .accessibilityAddTraits(picked ? .isSelected : [])
    }
}

/// The controls of a look, used for a whole show and for one photo.
struct LookControls: View {
    @Binding var look: Look

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                ForEach(Look.Preset.allCases, id: \.self) { preset in
                    Button { look.preset = preset } label: {
                        Text(preset.short).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .foregroundStyle(look.preset == preset ? Brand.ink : Brand.cream)
                            .background(look.preset == preset ? Brand.yellow : Brand.raised,
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(Press())
                    .accessibilityLabel(preset.title)
                    .accessibilityAddTraits(look.preset == preset ? .isSelected : [])
                }
            }
            if look.preset != .none {
                slider("Strength", value: $look.strength, in: 0...1)
            }
            slider("Brightness", value: $look.exposure, in: -1...1)
            Toggle("Crop in on the laughing faces", isOn: $look.crop)
                .font(.subheadline)
        }
    }

    private func slider(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>) -> some View {
        HStack(spacing: 12) {
            Text(title).font(.subheadline).frame(width: 84, alignment: .leading)
            Slider(value: value, in: range, step: 0.1)
        }
    }
}

extension Look.Preset {
    /// A name short enough for four in a row.
    var short: String { self == .mono ? "B & W" : title }
}

/// The photos of a show one at a time, large. Swipe for the next.
struct PhotoPager: View {
    let showID: String
    let byScore: Bool
    @State private var at: String
    @State private var lookOpen = false
    @State private var sharing: ReviewView.Shared?
    @EnvironmentObject private var store: ShowStore
    @EnvironmentObject private var handover: Handover
    @EnvironmentObject private var running: Show
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var tallness

    init(showID: String, start: String, byScore: Bool) {
        self.showID = showID
        self.byScore = byScore
        _at = State(initialValue: start)
    }

    var body: some View {
        if let show = store.show(showID), !show.photos.isEmpty {
            let photos = byScore ? show.photos.sorted { $0.score > $1.score } : show.photos.sorted { $0.taken < $1.taken }
            let index = photos.firstIndex { $0.id == at } ?? 0
            let photo = photos[index]
            TabView(selection: $at) {
                ForEach(photos) { photo in
                    Thumb(show: show, photo: photo, side: 1200, square: false)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .padding(.horizontal, 4)
                        .tag(photo.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .background(Color.black)
            .safeAreaInset(edge: .bottom) { bar(show, photo, photos, index) }
            .navigationTitle("\(index + 1) of \(photos.count)")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $lookOpen) { lookSheet(show, photo) }
            .sheet(item: $sharing) { shared in
                ShareSheet(items: shared.urls) { sent in if sent { handover.sent(showID, whole: shared.whole, ids: shared.ids) } }
            }
        } else {
            EmptyState(icon: "photo", title: "Gone", text: "This photo is no longer on the phone.")
        }
    }

    private func bar(_ show: ShowRecord, _ photo: PhotoRecord, _ photos: [PhotoRecord], _ index: Int) -> some View {
        VStack(spacing: 6) {
            if tallness != .compact { factLine(photo, in: show) }
            HStack {
                RoundIcon(icon: "square.and.arrow.up", label: "Share this photo") {
                    Task {
                        let urls = await handover.files(show.id, only: [photo.id])
                        if !urls.isEmpty { sharing = .init(urls: urls, whole: show.photos.count == 1, ids: [photo.id]) }
                    }
                }
                .disabled(handover.busy)
                RoundIcon(icon: photo.liked == true ? "heart.fill" : "heart",
                          label: photo.liked == true ? "Take the like back" : "Like this photo",
                          tone: photo.liked == true ? .bad : .plain) {
                    let liked = photo.liked != true
                    change(show, photo) { $0.liked = liked ? true : nil }
                    store.note(show, liked ? "liked" : "unliked", ["ids": [photo.id], "score": (photo.score * 100).rounded() / 100],
                               live: running.current == show.id)
                }
                Spacer()
                if tallness == .compact {
                    factLine(photo, in: show)
                    Spacer()
                }
                Button { lookOpen = true } label: {
                    Label(photo.look == nil ? "Look" : "Own look", systemImage: "wand.and.stars")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(photo.look == nil ? Brand.cream : Brand.yellow)
                        .padding(.horizontal, 16).frame(minHeight: Brand.touch)
                        .background(Brand.glass, in: Capsule())
                        .overlay { Capsule().strokeBorder(Brand.faint, lineWidth: 1) }
                }
                .buttonStyle(Press())
                Spacer()
                RoundIcon(icon: "trash", label: "Delete this photo", tone: .bad) {
                    let next = index + 1 < photos.count ? photos[index + 1].id : (index > 0 ? photos[index - 1].id : nil)
                    var edited = show
                    edited.photos.removeAll { $0.id == photo.id }
                    store.erase([photo.id], in: show)
                    store.save(edited)
                    store.note(show, "deleted", ["ids": [photo.id], "scores": [(photo.score * 100).rounded() / 100]],
                               live: running.current == show.id)
                    if let next { at = next } else { dismiss() }
                }
            }
        }
        .padding(.horizontal, Brand.pad).padding(.vertical, tallness == .compact ? 4 : 8)
        .background(Color.black)
    }

    private func factLine(_ photo: PhotoRecord, in show: ShowRecord) -> some View {
        Text(facts(photo, in: show)).font(.footnote.monospacedDigit()).foregroundStyle(Brand.muted)
            .lineLimit(1).minimumScaleFactor(0.7)
    }

    /// The few facts about a photo, short enough for one line.
    private func facts(_ photo: PhotoRecord, in show: ShowRecord) -> String {
        var parts: [String] = []
        if show.kind == .comedian {
            parts.append(photo.act?.name ?? photo.who.map { "Comedian \($0)" } ?? "Stage")
            if let cut = photo.cut { parts.append(cut.rawValue) }
            if let cue = photo.cue { parts.append(cue == .hand ? "by hand" : cue.rawValue) }
        } else {
            parts.append(photo.byHand ? "By hand" : "Laugh \(photo.laugh)")
            if !photo.byHand { parts.append("\(photo.laughing) laughing") }
        }
        parts.append(photo.taken.formatted(date: .omitted, time: .shortened))
        if let position = photo.position, show.photos.contains(where: { ($0.position ?? 1) != 1 }) {
            parts.append("position \(position)")
        }
        parts.append("score \(Int((min(0.99, max(0, photo.score)) * 100).rounded()))")
        return parts.joined(separator: " · ")
    }

    private func lookSheet(_ show: ShowRecord, _ photo: PhotoRecord) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle("Own look for this photo", isOn: Binding(
                get: { photo.look != nil },
                set: { own in change(show, photo) { $0.look = own ? show.look : nil } }))
                .font(.headline)
            if photo.look != nil {
                LookControls(look: Binding(get: { photo.look ?? show.look },
                                           set: { look in change(show, photo) { $0.look = look } }))
            } else {
                Text("This photo has the show's look: \(show.look.summary). Turn this on to give it its own.")
                    .font(.subheadline).foregroundStyle(Brand.muted)
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .presentationDetents([.height(340)])
        .presentationBackground(Brand.panel)
        .presentationDragIndicator(.visible)
    }

    private func change(_ show: ShowRecord, _ photo: PhotoRecord, _ edit: (inout PhotoRecord) -> Void) {
        var edited = show
        guard let index = edited.photos.firstIndex(where: { $0.id == photo.id }) else { return }
        edit(&edited.photos[index])
        store.save(edited)
    }
}

/// A finished picture, loaded off the main thread.
struct Thumb: View {
    let show: ShowRecord
    let photo: PhotoRecord
    var side = 420
    /// Square tile for the grid, or the whole picture.
    var square = true
    @EnvironmentObject private var store: ShowStore
    @State private var image: UIImage?

    var body: some View {
        Group {
            if square {
                Brand.raised
                    .aspectRatio(1, contentMode: .fit)
                    .overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } }
                    .clipped()
            } else if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Brand.panel.aspectRatio(4.0 / 3.0, contentMode: .fit)
                    .overlay { ProgressView() }
            }
        }
        .task(id: "\(photo.id)\(show.look(for: photo))") {
            image = await store.thumbnail(photo, in: show, side: side)
        }
    }
}
