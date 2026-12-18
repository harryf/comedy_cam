import AVFoundation
import Combine
import SwiftUI

/// The show screen: the picture, three buttons, and a black screen once the
/// show runs. Everything else is behind the two icons at the top.
///
/// The screen is three fixed bands (top bar, status with the meter, buttons)
/// and one middle that takes what is left. Things come and go inside their
/// band, so nothing pushes the buttons around.
struct ShowView: View {
    @EnvironmentObject private var show: Show
    @EnvironmentObject private var timer: StageTimer
    @EnvironmentObject private var store: ShowStore
    @EnvironmentObject private var handover: Handover
    @State private var dark = false
    @State private var lastTouch = Date()
    @State private var brightnessBefore: CGFloat?
    @State private var settingsOpen = false
    @State private var showsOpen = false
    @State private var review: Shown?
    /// The picture before a show was switched off to spare the battery.
    @State private var napping = false
    @Environment(\.scenePhase) private var scene
    private let tick = Timer.publish(every: 5, on: .main, in: .common).autoconnect()

    struct Shown: Identifiable { let id: String }

    var body: some View {
        GeometryReader { room in
            let inset = room.safeAreaInsets
            let width = room.size.width + inset.leading + inset.trailing
            let height = room.size.height + inset.top + inset.bottom
            let wide = width > height
            // On its side the whole picture stands on the left and the
            // controls beside it: nothing covers what the camera sees.
            let side = min(height * 4 / 3, width * 0.66)
            ZStack(alignment: .leading) {
                Color.black
                CameraPreview(camera: show.camera, live: (show.active || show.aiming) && !dark)
                    .opacity(pictured ? 1 : 0.2)
                    .frame(width: wide ? side : width)
                if show.marks, !dark {
                    // A tap on the picture marks the stage.
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture(coordinateSpace: .global) { point in
                            lastTouch = Date()
                            show.mark(at: point)
                        }
                        .accessibilityLabel("The live picture. Tap the stage.")
                    SightMarks(box: show.subjectBox, mark: show.stageMark, line: show.middleLine)
                }
                if wide {
                    if show.phase == .idle, !show.aiming { chooser.frame(width: side) }
                    beside
                        .frame(width: width - side - 12 - max(Brand.pad, inset.trailing))
                        .padding(.vertical, 10)
                        .offset(x: side + 12)
                } else {
                    VStack(spacing: 10) {
                        topBar.frame(height: Brand.touch)
                        middle.frame(maxWidth: .infinity, maxHeight: .infinity)
                        statusRow.frame(minHeight: 34)
                        meter.opacity(meterShown ? 1 : 0)
                        buttons
                    }
                    .padding(.horizontal, Brand.pad)
                    .padding(.top, 10 + inset.top).padding(.bottom, 12 + inset.bottom)
                }
                if dark { darkScreen }
            }
            .frame(width: width, height: height)
            .ignoresSafeArea()
        }
        .background(Color.black.ignoresSafeArea())
        .statusBarHidden()
        .simultaneousGesture(TapGesture().onEnded { lastTouch = Date() })
        .onReceive(tick) { _ in
            let quiet = Date().timeIntervalSince(lastTouch)
            let alone = !settingsOpen && !showsOpen && review == nil
            // Waiting for the tablet, or resting in the break, is as dark
            // as the show itself.
            let waits = show.armed && (show.phase == .idle || show.phase == .paused)
            if !dark, alone, quiet > 30, show.phase == .running || waits { setDark(true) }
            // Nobody has touched it for a while: the picture costs battery.
            if show.phase == .idle, !waits, !napping, quiet > 180 { napping = true }
        }
        .onChange(of: show.phase) { _, phase in
            lastTouch = Date()
            // Started and stopped by the tablet, the screen stays as it was:
            // it must not light up in the room.
            if phase != .running, !show.autopilot { setDark(false) }
        }
        .onChange(of: show.finished) { _, id in
            guard let id else { return }
            show.finished = nil
            review = Shown(id: id)
            if show.saveToPhotos { Task { await handover.saveToPhotos(id) } }
        }
        // Each mode has one way up. Settings and photos may be read either way.
        .onChange(of: settingsOpen || showsOpen || review != nil) { _, reading in
            Turning.allow(reading ? .allButUpsideDown : turns)
        }
        .onChange(of: show.mode) { _, _ in Turning.allow(turns) }
        .onChange(of: wantsPicture, initial: true) { _, wanted in
            if wanted { Task { await show.aim() } } else if show.phase == .idle { show.endAim() }
        }
        // A locked or left phone gets its brightness back.
        .onChange(of: scene) { _, now in
            // Asleep first: the picture coming on would keep the phone from
            // locking after a show that ended by itself.
            napping = now != .active
            if now != .active { setDark(false) } else { lastTouch = Date() }
        }
        .onAppear { Turning.allow(turns) }
        .sheet(isPresented: $settingsOpen) { SettingsView() }
        .sheet(isPresented: $showsOpen) { ShowsView() }
        .sheet(item: $review) { shown in NavigationStack { ReviewView(showID: shown.id, closes: true) } }
    }

    /// Before a show the screen shows what the camera sees.
    private var wantsPicture: Bool {
        show.phase == .idle && !napping && !dark && !settingsOpen && !showsOpen && review == nil
            && !Tour.wanted && !(SelfTest.wanted && !SelfTest.looking)
    }

    private var pictured: Bool {
        switch show.phase {
        case .running, .framing: return true
        case .countdown, .opening, .idle: return show.aiming
        case .paused, .stopping: return false
        }
    }

    /// Crowd photos are shot with the phone on its side. A comedian is
    /// tall, so that phone stands upright, and only upright.
    private var turns: UIInterfaceOrientationMask {
        Mode.ready(show.mode).upright ? .portrait : .landscape
    }

    private var status: (text: String, tone: Tone) {
        switch show.phase {
        case .idle:
            if show.aiming, show.stage == nil, Mode.ready(show.mode).aims {
                return ("Tap the stage: banner, mic stand or back wall", .loud)
            }
            // Badly aimed is worth saying even with Auto on: nobody will be
            // there to see it later.
            if show.armed, show.aiming, !show.aimWord.isEmpty, !show.aimWord.hasSuffix("Well aimed.") { return (show.aimWord, .loud) }
            if show.armed { return timer.live ? ("Auto: starts with the show", .good) : ("Auto: looking for the tablet", .wait) }
            guard show.aiming else { return ("", .quiet) }
            guard Mode.ready(show.mode).aims else { return ("This is what the camera sees", .quiet) }
            if !show.aimWord.isEmpty { return (show.aimWord, show.aimWord.hasSuffix("Well aimed.") ? .good : .loud) }
            return ("Stage marked. \(show.stageWord.isEmpty ? "Looking" : show.stageWord). Then Start.", .good)
        case .countdown: return ("Put the phone in place. It starts once it stands still.", .loud)
        case .opening: return ("Starting", .wait)
        case .framing: return show.moving ? ("Moved, waiting", .wait) : (Mode.ready(show.mode).finding, .wait)
        case .paused: return (show.armed ? "Break. Goes on with the show" : "Paused", .quiet)
        case .stopping: return ("Stopping", .quiet)
        case .running:
            if show.moving { return ("Moved, waiting", .wait) }
            if show.music { return ("Music, waiting", .wait) }
            if !show.onStage { return (show.stageWord, .wait) }
            if show.learning, show.stageWord.isEmpty { return ("Learning the room", .wait) }
            if show.laughing { return ("Laugh", .loud) }
            return (show.stageWord.isEmpty ? "Listening" : show.stageWord, .good)
        }
    }

    // MARK: top band

    private var topBar: some View {
        HStack(spacing: Brand.gap) {
            if show.active, show.phase != .countdown {
                // An upright phone is narrow: the laugh count gives way.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Brand.gap) { laughChip; factChips }
                    HStack(spacing: Brand.gap) { factChips }
                }
            } else if show.phase == .idle {
                back
                if show.aiming { zoomMenu }
            }
            Spacer(minLength: 0)
            tools
        }
    }

    private var back: some View {
        RoundIcon(icon: "chevron.left", label: "Choose crowd or comedian") { show.leave() }
    }

    @ViewBuilder private var tools: some View {
        if show.phase == .running || show.phase == .framing {
            RoundIcon(icon: "camera.fill", label: "Take a photo now") { show.shootNow() }
        }
        RoundIcon(icon: "photo.stack", label: "Shows and photos") { showsOpen = true }
        RoundIcon(icon: "gearshape.fill", label: "Settings") { settingsOpen = true }
    }

    // MARK: beside the picture

    /// The controls of a phone on its side, in one column. The same bands
    /// as upright; the buttons stand at the bottom and never move.
    private var beside: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: Brand.gap) {
                if show.phase == .idle { back }
                Spacer(minLength: 0)
                tools
            }
            .frame(height: Brand.touch)
            if show.active, show.phase != .countdown {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { laughChip; factChips }
                    HStack(spacing: 6) { factChips }
                }
            }
            statusRow
            if show.phase == .countdown {
                CountRing(count: show.count, from: max(show.countdown, show.count, 1)).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Spacer(minLength: 0)
            }
            if show.phase == .idle || show.phase == .paused {
                if show.phase == .idle, show.aiming { zoomMenu }
                autoSwitch
            }
            if meterShown, show.phase != .paused { meter }
            startButton(height: 52)
            HStack(spacing: 8) { pauseButton(height: 52); stopButton(height: 52) }
        }
    }

    /// Auto mode, where the Stage Timer is in use.
    @ViewBuilder private var autoSwitch: some View {
        if timer.on {
            Toggle(isOn: Binding(get: { show.armed }, set: { show.setAuto($0) })) {
                Text("Auto").font(Brand.poster(18)).textCase(.uppercase).kerning(0.5).foregroundStyle(Brand.cream)
            }
            .tint(Brand.yellow)
            .padding(.horizontal, 12).frame(height: Brand.touch)
            .background(Brand.glass, in: Capsule())
            .overlay { Capsule().strokeBorder(Brand.faint, lineWidth: 1) }
            .accessibilityHint("The Stage Timer starts, pauses and stops the camera")
        }
    }

    private var laughChip: some View {
        Chip(icon: "face.smiling", text: "\(show.laughs)").accessibilityLabel("\(show.laughs) laughs")
    }

    @ViewBuilder private var factChips: some View {
        Chip(icon: "photo.on.rectangle", text: "\(show.kept)")
            .accessibilityLabel("\(show.kept) photos")
        Chip(icon: batteryIcon, text: "\(Int((show.battery * 100).rounded()))%",
             tone: show.battery < 0.2 && !show.charging ? .bad : .plain)
            .accessibilityLabel("Battery \(Int((show.battery * 100).rounded())) percent")
        if show.hot { Chip(icon: "thermometer.high", text: "Hot", tone: .wait) }
    }

    private func zoomName(_ stop: Double) -> String {
        stop == stop.rounded() ? "\(Int(stop))x" : "\((stop * 10).rounded() / 10)x"
    }

    /// The zoom while aiming: left to the app, or one of the lenses.
    private var zoomMenu: some View {
        Menu {
            Button("Automatic") { show.setZoom(0) }
            ForEach(show.zoomStops, id: \.self) { stop in Button(zoomName(stop)) { show.setZoom(stop) } }
        } label: {
            Chip(icon: "plus.magnifyingglass",
                 text: show.zoom == 0 ? "Zoom auto, \(zoomName(show.zoomNow))" : "Zoom \(zoomName(show.zoom))")
        }
        .accessibilityLabel("Zoom")
    }

    private var batteryIcon: String {
        if show.charging { return "battery.100percent.bolt" }
        switch show.battery {
        case ..<0.13: return "battery.0percent"
        case ..<0.38: return "battery.25percent"
        case ..<0.63: return "battery.50percent"
        case ..<0.88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    // MARK: middle

    /// The part that gives: the count before a show, the name of the app
    /// when nothing runs, and the bare picture during a show.
    @ViewBuilder private var middle: some View {
        switch show.phase {
        case .countdown: CountRing(count: show.count, from: max(show.countdown, show.count, 1))
        case .idle:
            VStack {
                autoSwitch.frame(maxWidth: 200)
                Spacer(minLength: 0)
                if !show.aiming { chooser; Spacer(minLength: 0) }
            }
        default: Color.clear.allowsHitTesting(false)
        }
    }

    /// In the picture's place while the camera is off before a show.
    private var chooser: some View {
        VStack(spacing: 18) {
            lockup(full: true)
            if napping {
                BigButton(title: "Show the picture", icon: "eye.fill", kind: .quiet, height: 44) {
                    lastTouch = Date()
                    napping = false
                }
                .frame(maxWidth: 308)
            }
        }
    }

    private func lockup(full: Bool) -> some View {
        HStack(spacing: 14) {
            Image("Logo").resizable().scaledToFit().frame(width: 64, height: 64).clipShape(Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(Mode.ready(show.mode).title + " mode").font(Brand.poster(36)).textCase(.uppercase).kerning(0.8)
                    .foregroundStyle(Brand.cream)
                if full {
                    Text(Mode.ready(show.mode).promise).font(.subheadline).foregroundStyle(Brand.muted)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.6)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: status band

    private var statusRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { statusWord; Spacer(minLength: 0); bill }
            VStack(alignment: .leading, spacing: 6) { statusWord; bill }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .animation(.easeOut(duration: 0.2), value: status.text)
    }

    @ViewBuilder private var statusWord: some View {
        if !show.note.isEmpty {
            NoteBanner(text: show.note)
        } else if show.phase == .idle, !show.word.isEmpty {
            StatusPill(text: show.word, tone: .good)
        } else if !status.text.isEmpty {
            StatusPill(text: status.text, tone: status.tone)
        } else {
            Text(Mode.ready(show.mode).hint)
                .font(.subheadline).foregroundStyle(Brand.muted).lineLimit(4).minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var bill: some View {
        if !billed.isEmpty {
            Text(billed).font(Brand.poster(17)).textCase(.uppercase).kerning(0.5)
                .foregroundStyle(Brand.cream).lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Brand.glass, in: Capsule())
        }
    }

    /// The show's name: while it runs the one it was started under, before
    /// that the one the Stage Timer has loaded.
    private var billed: String {
        if show.active { return show.showTitle }
        return timer.showName.map(ShowName.clean) ?? ""
    }

    private var meterShown: Bool { show.phase == .running || show.phase == .framing || show.phase == .paused }

    /// The room's laugh level against the line that sets the camera off.
    private var meter: some View {
        GeometryReader { box in
            ZStack(alignment: .leading) {
                Capsule().fill(Brand.glass).overlay { Capsule().strokeBorder(Brand.faint, lineWidth: 1) }
                    .frame(height: 8)
                Capsule().fill(show.laughing ? Brand.yellow : Brand.cream)
                    .frame(width: max(8, box.size.width * show.level), height: 8)
                RoundedRectangle(cornerRadius: 1.5).fill(Brand.red).frame(width: 3, height: 14)
                    .offset(x: box.size.width * show.line - 1.5)
            }
            .frame(height: 14)
        }
        .frame(height: 14)
        .animation(.linear(duration: 0.2), value: show.level)
        .accessibilityLabel("Laugh level")
    }

    // MARK: buttons

    private var buttons: some View {
        HStack(spacing: 12) { startButton(); pauseButton(); stopButton() }
    }

    private func startButton(height: CGFloat = 56) -> some View {
        BigButton(title: "Start", icon: "play.fill", on: show.phase == .idle, height: height) { Task { await show.press(.start) } }
    }

    @ViewBuilder private func pauseButton(height: CGFloat = 56) -> some View {
        if show.phase == .paused {
            BigButton(title: "Resume", icon: "play.fill", height: height) { Task { await show.press(.resume) } }
        } else {
            BigButton(title: "Pause", icon: "pause.fill", kind: .quiet,
                      on: show.phase == .running || show.phase == .framing, height: height) { Task { await show.press(.pause) } }
        }
    }

    private func stopButton(height: CGFloat = 56) -> some View {
        BigButton(title: "Stop", icon: "stop.fill", kind: .danger,
                  on: show.active && show.phase != .stopping && show.phase != .opening, height: height) { Task { await show.press(.stop) } }
    }

    /// Black screen for the show: saves the battery and does not light the room.
    private var darkScreen: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 6) {
                Text(darkWord).font(Brand.poster(22)).textCase(.uppercase).kerning(0.6)
                Text("Tap to wake").font(.footnote)
            }
            .monospacedDigit()
            .foregroundStyle(Brand.cream.opacity(0.28))
        }
        .onTapGesture {
            lastTouch = Date()
            setDark(false)
        }
    }

    /// Seen from a few steps away: is all well?
    private var darkWord: String {
        switch show.phase {
        case .idle where show.armed: return timer.live ? "Auto: waiting for the show" : "Auto: no tablet"
        case .idle: return show.word
        case .paused: return "Break. \(show.kept) photos"
        default: return "\(show.laughs) laughs, \(show.kept) photos"
        }
    }

    private func setDark(_ on: Bool) {
        guard on != dark else { return }
        dark = on
        guard let screen = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen else { return }
        if on {
            brightnessBefore = screen.brightness
            screen.brightness = 0.02
        } else if let before = brightnessBefore {
            screen.brightness = before
            brightnessBefore = nil
        }
    }
}

/// The count before a show, with a ring that empties. It sizes itself to
/// the room it is given, so it can never push its neighbours away.
struct CountRing: View {
    let count: Int
    let from: Int

    var body: some View {
        GeometryReader { box in
            let side = min(box.size.width, box.size.height)
            ZStack {
                Circle().stroke(Brand.faint, lineWidth: 6)
                Circle().trim(from: 0, to: CGFloat(count) / CGFloat(max(1, from)))
                    .stroke(Brand.yellow, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 1), value: count)
                Text("\(count)").font(Brand.poster(side * 0.56)).monospacedDigit()
                    .foregroundStyle(Brand.cream)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.easeOut(duration: 0.25), value: count)
            }
            .padding(3)
            .frame(width: side, height: side)
            .position(x: box.size.width / 2, y: box.size.height / 2)
        }
        .accessibilityElement()
        .accessibilityLabel("Starting in \(count) seconds")
    }
}

struct SettingsView: View {
    @EnvironmentObject private var show: Show
    @EnvironmentObject private var diary: Diary
    @EnvironmentObject private var timer: StageTimer
    @State private var typed = ""
    @State private var scanning = false
    @Environment(\.dismiss) private var dismiss
    @AppStorage("keepEach") private var keepEach = 4
    @AppStorage("steadyEvery") private var steadyEvery = 20
    @AppStorage("aroundRoom") private var aroundRoom = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Laugh level", selection: Binding(get: { show.sensitivity }, set: { show.setSensitivity($0) })) {
                        Text("Automatic").tag(Sensitivity.auto)
                        Text("Only big laughs").tag(Sensitivity.low)
                        Text("Medium").tag(Sensitivity.medium)
                        Text("Every chuckle").tag(Sensitivity.high)
                    }
                    Picker("Zoom", selection: Binding(get: { show.zoom }, set: { show.setZoom($0) })) {
                        Text("Automatic").tag(0.0)
                        ForEach(show.zoomStops, id: \.self) { stop in
                            Text(stop == stop.rounded() ? "\(Int(stop))x" : "\(stop, specifier: "%.1f")x").tag(stop)
                        }
                    }
                } header: { Text("Listening and framing") } footer: {
                    Text("Automatic learns the room for two minutes and keeps adjusting, so a cold first half and a loud second half both give photos. Automatic zoom in crowd mode looks at the crowd for 12 seconds at the start and after each pause; in comedian mode it follows the performer all through the show. Each mode keeps its own zoom.")
                }
                Section {
                    Stepper("Keep \(keepEach) close and \(keepEach) wide of each", value: $keepEach, in: 2...10)
                    Stepper(steadyEvery == 0 ? "Only on laughs and act-outs" : "Also a photo every \(steadyEvery) s",
                            value: $steadyEvery, in: 0...120, step: 5)
                } header: { Text("Comedian mode") } footer: {
                    Text("The phone stands upright at the back of the room. The screen shows what the camera sees: tap where the comedian stands. Photos are taken when the crowd laughs, on a big gesture and in between; of each performer the best close and the best wide pictures are kept, from different moments. Performers are told apart by what they wear, and numbered comedian-01, comedian-02 from their first kept photo.")
                }
                Section {
                    Stepper(show.countdown == 0 ? "No wait" : "Wait at most \(show.countdown) s",
                            value: $show.countdown, in: 0...Countdown.longest, step: 5)
                } header: { Text("Start and Resume") } footer: {
                    Text("After a tap on Start or Resume the app waits for the phone to be put in its place: it begins once the phone has stood still for 3 seconds, or when the count runs out. Stop during the count calls it off. If the phone is knocked or moved during a show, photos wait until it stands again; at a new angle the app finds the crowd again and counts it as a new position.")
                }
                Section {
                    Stepper("Keep \(show.keepPerLaugh) per laugh", value: $show.keepPerLaugh, in: 1...6)
                    Stepper("At most \(show.photoLimit) per half", value: $show.photoLimit, in: 50...500, step: 25)
                    Toggle("Look all round the room", isOn: $aroundRoom)
                } header: { Text("How many photos") } footer: {
                    Text("Crowd mode keeps this many for each half, so a loud second half does not push out the first. Comedian mode keeps this many for the whole show. Past the limit the photo the show can best do without goes. 150 photos are about 400 MB. Looking all round the room finds the rows behind as well and spreads the photos over everybody; off, the people nearest the camera win. It takes effect at the next Start.")
                }
                Section {
                    if diary.allowed {
                        Picker("Calendar", selection: Binding(get: { diary.chosen }, set: { diary.choose($0) })) {
                            Text("None").tag("")
                            ForEach(diary.calendars) { calendar in
                                Text(calendar.account.isEmpty ? calendar.title : "\(calendar.title) (\(calendar.account))")
                                    .tag(calendar.id)
                            }
                            if !diary.chosen.isEmpty, !diary.calendars.contains(where: { $0.id == diary.chosen }) {
                                Text(diary.chosenTitle.isEmpty ? "Chosen calendar" : diary.chosenTitle).tag(diary.chosen)
                            }
                        }
                    } else if diary.refused {
                        Text("Calendar access is off. Settings, IYF Cam, Calendars: Full Access.")
                            .foregroundStyle(.secondary)
                    } else {
                        Button("Choose a calendar") { Task { await diary.open() } }
                    }
                } header: { Text("Show names") } footer: {
                    Text("With the Stage Timer linked, its show name wins. With a calendar chosen, a show started from 1 hour before an event to 2 hours after it takes the event's name and start time. Starting again in that time adds to the same show. With no event near, the show is named by date and time. The calendar is only read.")
                }
                Section {
                    Toggle("Use the Stage Timer", isOn: Binding(get: { timer.on }, set: { timer.turn($0) }))
                    if timer.on {
                        LabeledContent("Tablet", value: timer.status)
                        Toggle("Auto: the tablet runs the camera", isOn: Binding(get: { show.autopilot }, set: { show.setAuto($0) }))
                        if CodeScanner.possible, !show.active, !show.aiming {
                            Button("Scan the tablet's QR code") { scanning = true }
                        }
                        HStack {
                            TextField(timer.address.isEmpty ? "Address, like 192.168.1.20" : timer.address, text: $typed)
                                .keyboardType(.numbersAndPunctuation).autocorrectionDisabled().textInputAutocapitalization(.never)
                            Button("Use") { if timer.use(typed) { typed = "" } }
                                .disabled(TimerAddress.parse(typed) == nil)
                        }
                    }
                } header: { Text("Stage Timer") } footer: {
                    Text("With Auto on, put the phone in its place on the crowd or comedian screen and leave the app open. It starts with the first set, rests from one minute after the break screen, goes on with the second half and stops two minutes after the end card. The buttons still work; Stop ends Auto for that show. If the tablet cannot be reached for three minutes while the phone waits, it starts by itself. The tablet with the stage clock knows the show and who is on stage. On the same WiFi the app finds it by itself and only reads from it. Shows take the timer's show name, a comedian's photos carry their name, and crowd photos note who was on stage. If the WiFi hides the tablet, scan the QR code in its drawer or type its address; only the address is kept. Photos taken with no answer get their names once the timer answers again, up to 36 hours later.")
                }
                GallerySettings()
                Section {
                    Toggle("Copy to Photos when the show stops", isOn: $show.saveToPhotos)
                    Toggle("Record the room sound", isOn: $show.recordSound)
                } footer: {
                    Text("Off, the photos stay in the app until you share or delete them. On, they are also copied into the folder Comedy Cam in Photos, one album per show. The sound is kept in the Files app for tuning.")
                }
                Section {
                    Toggle("Keep learning data", isOn: $show.study)
                } header: { Text("Learning") } footer: {
                    Text("On, a show also keeps a small copy of every shot, a small picture of the room every 5 seconds and every reading, so the app can be tuned from real shows. It stays on the phone until you send it from the show's menu or delete it, and goes when the show is deleted.")
                }
                Section {
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .task { diary.list() }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(isPresented: $scanning) {
                CodeScanner { text in
                    if timer.use(text) { scanning = false }
                }
                .ignoresSafeArea()
            }
        }
    }
}

/// The live picture. Switched off while the screen is dark.
struct CameraPreview: UIViewRepresentable {
    let camera: Camera
    let live: Bool

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.layer.session = camera.session
        view.layer.videoGravity = .resizeAspect
        view.await(camera.session)
        camera.preview = view.layer
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {
        // Not here: a change to the connection waits for the session, and a
        // session that is just stopping kept the screen waiting 9 seconds.
        camera.showPreview(live)
        view.follow(camera.session)
    }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        override var layer: AVCaptureVideoPreviewLayer { super.layer as! AVCaptureVideoPreviewLayer }
        private var coordinator: AVCaptureDevice.RotationCoordinator?
        private var watch: NSKeyValueObservation?
        private weak var device: AVCaptureDevice?
        private var begun: NSObjectProtocol?

        /// The first picture ever comes before the layer has a connection:
        /// turning it then does nothing. So it is turned again once the
        /// camera says it runs, and whenever the screen changes shape.
        func await(_ session: AVCaptureSession) {
            begun = NotificationCenter.default.addObserver(forName: AVCaptureSession.didStartRunningNotification, object: session, queue: .main) { [weak self, weak session] _ in
                MainActor.assumeIsolated {
                    guard let self, let session else { return }
                    self.follow(session)
                    self.turn()
                }
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            turn()
        }

        deinit { if let begun { NotificationCenter.default.removeObserver(begun) } }

        /// Keeps the picture upright when the phone is turned.
        func follow(_ session: AVCaptureSession) {
            guard let current = (session.inputs.first as? AVCaptureDeviceInput)?.device, current !== device else { return }
            device = current
            let coordinator = AVCaptureDevice.RotationCoordinator(device: current, previewLayer: layer)
            self.coordinator = coordinator
            turn()
            watch = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.new]) { [weak self] c, _ in
                DispatchQueue.main.async { self?.turn() }
            }
        }

        /// May be called at any time and as often as wanted.
        private func turn() {
            guard let angle = coordinator?.videoRotationAngleForHorizonLevelPreview, let connection = layer.connection,
                  connection.videoRotationAngle != angle, connection.isVideoRotationAngleSupported(angle) else { return }
            connection.videoRotationAngle = angle
        }
    }
}

/// Drawn over the live picture in a mode that follows its subject: a frame
/// round the person the camera follows, and the place marked as the stage.
/// Both come in screen points.
struct SightMarks: View {
    let box: CGRect?
    let mark: CGPoint?
    /// The middle of the picture, top to bottom: the zoom grows from here.
    var line: CGRect?

    var body: some View {
        GeometryReader { _ in
            ZStack(alignment: .topLeading) {
                Color.clear
                if let line {
                    Rectangle().fill(Brand.cream.opacity(0.55))
                        .frame(width: max(1.5, line.width), height: line.height)
                        .offset(x: line.midX - 0.75, y: line.minY)
                }
                if let box {
                    RoundedRectangle(cornerRadius: Brand.tileRadius, style: .continuous)
                        .strokeBorder(Brand.yellow, lineWidth: 2)
                        .frame(width: box.width, height: box.height)
                        .offset(x: box.minX, y: box.minY)
                }
                if let mark {
                    Image(systemName: "scope").font(.title2.weight(.semibold)).foregroundStyle(Brand.cream)
                        .shadow(color: Brand.ink, radius: 2)
                        .position(mark)
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
