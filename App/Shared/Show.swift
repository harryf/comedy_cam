import CoreLocation
import ImageIO
import SwiftUI
import UIKit

/// Runs a show: learns the room, hears a laugh, takes a burst, keeps the best.
/// What is the same in every mode lives here; what depends on the subject
/// is asked of the mode's `Director`.
@MainActor
final class Show: ObservableObject {
    enum Phase { case idle, countdown, opening, framing, running, paused, stopping }

    @Published var phase = Phase.idle { didSet { keepAwake() } }
    @Published var level = 0.0
    @Published var line = Sensitivity.auto.on
    @Published var learning = false
    @Published var laughing = false
    /// Music is playing, or just was: no photos until somebody talks again.
    @Published var music = false
    @Published var laughs = 0
    @Published var kept = 0
    @Published var battery = 1.0
    @Published var charging = false
    /// A plain word after a show, such as "no photos this time".
    @Published var word = ""
    /// The show's name from the calendar, while it runs.
    @Published var showTitle = ""
    @Published var hot = false
    @Published var note = ""
    @Published var zoomNow = 1.0
    /// Set when a show stops, so the screen can open its photos.
    @Published var finished: String?
    /// Seconds left before the show begins, while the phone is being placed.
    @Published var count = 0
    /// The phone was knocked or picked up and has not come to rest yet: no
    /// photos meanwhile.
    @Published var moving = false
    /// The camera is on before a show, so the stage can be marked.
    @Published var aiming = false { didSet { keepAwake() } }
    /// What a mode that follows its subject says it sees.
    @Published var stageWord = ""
    @Published var onStage = true
    /// The subject and the marked place, on the screen.
    @Published var subjectBox: CGRect?
    /// Before the show: how well the phone is pointed, and the middle of
    /// the picture as a line on the screen, where the stage belongs.
    @Published var aimWord = ""
    @Published var middleLine: CGRect?
    @Published var stageMark: CGPoint?
    /// The place marked with a tap. Nil: the middle of the picture.
    @Published var stage: Stage?

    /// Auto mode: the Stage Timer presses Start, Pause, Resume and Stop.
    @AppStorage("autopilot") var autopilot = false
    /// Goes up when the autopilot changes its mind about being armed.
    @Published private var pilot = Autopilot()
    private var pilotClock: Timer?

    /// What the camera is pointed at. Takes effect at the next Start.
    @AppStorage("mode") var mode = Mode.crowd
    @AppStorage("sensitivity") var sensitivity: Sensitivity = .auto
    /// 0 means work it out from what is seen. Each mode keeps its own.
    var zoom: Double {
        get { UserDefaults.standard.double(forKey: Mode.ready(mode).key("zoom")) }
        set {
            objectWillChange.send()
            UserDefaults.standard.set(newValue, forKey: Mode.ready(mode).key("zoom"))
        }
    }
    @AppStorage("keepPerLaugh") var keepPerLaugh = 2
    @AppStorage("photoLimit") var photoLimit = 150
    @AppStorage("recordSound") var recordSound = true
    /// Off unless asked for: the photos leave by the share sheet, and a copy
    /// in Photos is one more thing to clean up.
    @AppStorage("saveToPhotos") var saveToPhotos = false
    /// Keep what the lab needs to learn from the show: small copies of
    /// every shot, a small picture of the room every few seconds, every
    /// sound reading and every look at the stage.
    @AppStorage("study") var study = true
    /// Seconds between the tap on Start and the show beginning. 0 for none.
    @AppStorage("countdown") var countdown = Countdown.usual

    let camera = Camera()
    let store: ShowStore
    let diary: Diary
    let timer: StageTimer
    /// What the timer last said, to log only a change.
    private var timerSaid = ""
    private var timerAsked = Date.distantPast
    let zoomStops = Camera.zoomStops()
    private let listener = Listener()
    private let locator = Locator()
    private var trigger = LaughTrigger()
    private var auto = AutoLevel()
    private var gate = MusicGate()
    private var director: Director = CrowdDirector()
    private let mover = Mover()
    private var steady = Steady()
    /// Which place the phone stands in, counted per show from 1.
    private var position = 1 { didSet { (director as? CrowdDirector)?.position = position } }
    /// Which part of the evening: each half has its own photo allowance.
    private var part = 1
    private var closedAt = Date()
    /// Goes up whenever the picture before a show is switched on or off.
    private var glance = 0
    /// The phone was moved while the show was paused.
    private var movedInPause = false
    private var lastFelt = Date()
    private var record: ShowRecord?
    private var burst: Task<Void, Never>?
    private var framing: Task<Void, Never>?
    private var batteryWatch: [NSObjectProtocol] = []
    private var healthTimer: Timer?
    private var clockStart = Date()
    /// Photos kept since the last Start.
    private var added = 0
    /// Goes up with every countdown, so a called off one knows it is over.
    private var wave = 0
    /// Looks at the stage a following mode has reported, for the self-test.
    private var sights = 0
    // The show's notes for learning, while the camera is open.
    private var soundTape: Tape?
    private var looksTape: Tape?
    private var stills: Stills?
    private var passed = Passed()
    /// When the last laugh began, for the autopilot: a room that still
    /// laughs is not at its break or its end yet.
    private var lastLaugh: Double?
    /// When the last few laughs began, for a mode that holds photos back
    /// by the tablet's card: a laughing room is believed over the card.
    private var laughTimes: [Double] = []
    private var lively: Int {
        let now = Date().timeIntervalSinceReferenceDate
        return laughTimes.filter { now - $0 <= Offstage.window }.count
    }
    private var bursts = 0

    /// Shots in one laugh: at least `fewest` even if the laugh is short,
    /// at most `most`, one every `gap`.
    private let fewest = 3
    private var most: Int { hot ? 3 : 6 }
    private let gap: Duration = .milliseconds(280)

    init(store: ShowStore, diary: Diary, timer: StageTimer) {
        self.store = store; self.diary = diary; self.timer = timer
        timer.changed = { [weak self] in self?.heardTimer() }
        if !SelfTest.wanted, !Tour.wanted { watchTablet() }
    }

    func watchTablet() {
        pilotClock = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.steer() }
        }
    }

    // MARK: by the Stage Timer

    /// Auto mode is on and waits for, or runs, tonight's show.
    var armed: Bool { autopilot && timer.on && chosen && !pilot.done }

    /// The switch on the screen. Switching it on again after a show arms it
    /// for the next one.
    func setAuto(_ on: Bool) {
        autopilot = on
        pilot.arm()
        word = ""
        if on, active { pilot.byHand(tabletSays, time: Date().timeIntervalSinceReferenceDate) }
        keepAwake()
        // Ask now: nobody will be there to answer when the show starts.
        if on { Task { if await !Listener.allowed() { note = "Microphone access is off. Settings, IYF Cam." } } }
    }

    private var tabletSays: Autopilot.Want? {
        guard timer.live, let answer = timer.answer else { return nil }
        return Autopilot.want(answer, at: Date().timeIntervalSince1970 * 1000 + timer.offset)
    }

    /// Once a second: does the tablet want something else than we do?
    private func steer() {
        guard armed else { return }
        keepAwake()
        let doing: Autopilot.Doing
        switch phase {
        case .idle: doing = .idle
        case .framing, .running: doing = .running
        case .paused: doing = .paused
        case .countdown, .opening, .stopping: doing = .busy
        }
        let now = Date().timeIntervalSinceReferenceDate
        let was = pilot.putOff
        let order = pilot.next(tabletSays, doing: doing, time: now, laughed: lastLaugh)
        // Putting a pause or a stop off is a decision too.
        if let off = pilot.putOff, off != was, let show = record {
            store.log(show, "auto", ["order": "put_off", "what": off.rawValue, "why": "laughing", "screen": timer.answer?.screen ?? ""])
        }
        guard let order else { return }
        let why: [String: Any] = ["order": order.rawValue, "screen": timer.answer?.screen ?? "", "link": timer.link.rawValue]
        if let show = record { store.log(show, "auto", why) }
        Task {
            switch order {
            case .start:
                await start(wait: 0)
                if let show = record { store.log(show, "auto", why) }
                if phase == .idle { pilot.failed(at: now) }
            case .resume:
                await resume(wait: 0)
                if phase == .paused { pilot.failed(at: now) }
            case .pause: pause()
            case .stop:
                await stop(quiet: true)
                pilot.stopped()
                keepAwake()
            }
        }
    }

    enum Press { case start, pause, resume, stop }

    /// A button pressed by hand. Auto mode leaves it at that until the
    /// evening moves on; a Stop by hand ends it for tonight.
    func press(_ button: Press) async {
        let now = Date().timeIntervalSinceReferenceDate
        switch button {
        case .start:
            if pilot.done { pilot.arm() }
            pilot.byHand(tabletSays, time: now)
            await start()
        case .pause:
            pilot.byHand(tabletSays, time: now)
            pause()
        case .resume:
            pilot.byHand(tabletSays, time: now)
            await resume()
        case .stop:
            let ran = record != nil && phase != .countdown
            await stop()
            if ran { pilot.stopped() }
            keepAwake()
        }
    }

    /// The phone must not lock itself during a show, while the picture is
    /// on, or while it waits for the tablet: a locked phone cannot start.
    private func keepAwake() {
        let wanted = active || aiming || armed
        if UIApplication.shared.isIdleTimerDisabled != wanted { UIApplication.shared.isIdleTimerDisabled = wanted }
    }

    /// The Stage Timer said something new: who is on stage goes to the
    /// mode and into the log. Between shows, a show whose photos have no
    /// names yet gets them from the timer's log.
    private func heardTimer() {
        tellDirector()
        guard record != nil else {
            if timer.live { nameLate() }
            return
        }
        noteTimer()
    }

    /// Who is on changes with the clock too, not only with an answer: the
    /// end of a set can lie a moment ahead of the answer that brought it.
    /// So this runs once a second during a show as well.
    private func tellDirector() {
        timerAsked = Date()
        director.heard(on: timer.onStage(), off: timer.offStage(), screen: timer.live ? timer.answer?.screen : nil)
    }

    private func noteTimer() {
        guard let show = record else { return }
        let act = timer.onStage()
        let name = director.onStage
        let said = "\(timer.link.rawValue)/\(act?.slot ?? "")/\(name?.slot ?? "")"
        guard said != timerSaid else { return }
        timerSaid = said
        store.log(show, "timer", ["link": timer.link.rawValue, "slot": act?.slot ?? "", "on": act?.tag ?? "",
                                  "photos_for": name?.tag ?? "",
                                  "role": act?.role ?? "", "screen": timer.answer?.screen ?? "",
                                  "offset_ms": Int(timer.offset)])
    }

    /// Shows of the last day and a half (as long as the timer keeps its
    /// log) whose photos have no names yet get them now.
    private func nameLate() {
        guard let answer = timer.answer, !answer.log.isEmpty else { return }
        for var show in store.shows where show.id != record?.id && Date().timeIntervalSince(show.started) < 36 * 3600
            && show.photos.contains(where: { $0.act == nil }) {
            let named = Onstage.fill(&show.photos, log: answer.log, offset: timer.offset, echo: echo(show))
            guard named > 0 else { continue }
            store.save(show)
            store.note(show, "timer_named", ["photos": named, "late": true, "offset_ms": Int(timer.offset)])
        }
    }

    /// Only a crowd photo may be named after a set that is over: on a
    /// stage somebody else may be standing there by then.
    private func echo(_ show: ShowRecord) -> Double { show.kind == .crowd ? Onstage.echo : 0 }

    var active: Bool { phase != .idle }
    /// The show being recorded into; it cannot be deleted meanwhile.
    var current: String? { record?.id }

    // MARK: start, pause, stop

    /// `wait`: seconds to count down first; nil takes the setting.
    func start(wait: Int? = nil) async {
        guard phase == .idle else { return }
        note = ""
        word = ""
        guard await Camera.allowed() else { note = "Camera access is off. Settings, IYF Cam."; return }
        guard await Listener.allowed() else { note = "Microphone access is off. Settings, IYF Cam."; return }
        guard phase == .idle else { return }
        steady = Steady()
        moving = false
        mover.start { [weak self] sample in Task { @MainActor in self?.felt(sample) } }
        // Time to put the phone in its place. Nothing is opened and no
        // folder is made until the count is over.
        // After aiming the picture stays on under the count, so Start never
        // looks like a step back to the first screen.
        guard await countDown(Countdown.clamp(wait ?? countdown)) else { return }
        // Camera and microphone take up to a second to open. The screen
        // says so and Start cannot be tapped a second time meanwhile.
        phase = .opening
        endAim()
        // A show from the calendar goes on in its own folder if it was
        // started before; laughs and seats count on from there.
        director = Directors.make(Mode.ready(mode))
        director.stage = stage ?? .middle
        // A self-test gets a folder of its own, gone at Stop. With the
        // timer's name it would carry on in the last real show.
        let testing = CommandLine.arguments.contains("-selftest")
        let fromTimer = testing ? nil : timer.showName
        tellDirector()
        timerSaid = ""
        let begun = store.begin(testing ? nil : diary.show(), named: fromTimer, mode: director.mode)
        let show = begun.show
        record = show
        laughs = show.laughs; kept = show.photos.count; added = 0
        showTitle = show.title ?? ""
        clockStart = Date()
        auto = AutoLevel()
        gate = MusicGate()
        director.reset(after: show.photos)
        // A new Start may be a new place: its photos get their own number.
        position = Position.next(after: show.photos)
        let before = show.photos.map(\.taken).max()
        part = Part.next(after: show.photos, rested: before.map { Date().timeIntervalSince(max($0, show.ended ?? $0)) } ?? 0)
        trigger = LaughTrigger(on: sensitivity.on)
        line = trigger.on
        guard await open() else {
            if show.photos.isEmpty { store.delete(show) }
            record = nil; showTitle = ""
            mover.stop()
            phase = .idle
            return
        }

        watchBattery()
        readHealth()
        healthTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.readHealth() }
        }
        store.log(show, "start", ["sensitivity": sensitivity.rawValue, "zoom": zoom, "keep": keepPerLaugh,
                                  "limit": photoLimit, "battery": battery,
                                  "show": show.title ?? "", "carried_on": begun.carriedOn,
                                  "name_from": fromTimer != nil ? "timer" : (show.title == nil ? "none" : "calendar"),
                                  "position": position, "part": part, "auto": armed, "mode": director.mode.rawValue])
        logSettings(show)
        Task { await self.findPlace() }
        frame()
    }

    /// Everything a later reader needs to know how this show decided: the
    /// app, the phone, the settings and the lines in the code.
    private func logSettings(_ show: ShowRecord) {
        var lines: [String: Any] = Build.facts
        lines.merge(["mode": director.mode.rawValue, "study": study, "sensitivity": sensitivity.rawValue,
                     "zoom_setting": zoom, "keep_per_laugh": keepPerLaugh, "photo_limit": photoLimit,
                     "countdown": countdown, "record_sound": recordSound, "shutter": Int(director.shutter),
                     "auto_rest_after": Autopilot.restAfter, "auto_over_after": Autopilot.overAfter,
                     "auto_rest_quiet": Autopilot.restQuiet, "auto_over_quiet": Autopilot.overQuiet,
                     "auto_rest_longest": Autopilot.restLongest, "auto_over_longest": Autopilot.overLongest,
                     "burst_fewest": fewest, "burst_most": most, "burst_gap_ms": 280,
                     "trigger_on": trigger.on, "trigger_confirm": trigger.confirm, "trigger_hold": trigger.hold,
                     "trigger_longest": trigger.longest, "trigger_rest": trigger.rest,
                     "auto_share": auto.share, "auto_memory": auto.memory, "auto_warm_up": auto.warmUp,
                     "auto_floor": auto.floor, "auto_ceiling": auto.ceiling,
                     "gate_memory": gate.memory, "gate_music_on": gate.musicOn, "gate_speech_on": gate.speechOn,
                     "gate_music_off": gate.musicOff, "gate_speech_off": gate.speechOff, "gate_talk": gate.talk,
                     "gate_longest_hold": gate.longestHold,
                     "moving_turn": steady.rough.turn, "moving_push": steady.rough.push, "calm": steady.calm,
                     "calm_after_knock": steady.calmAfterKnock,
                     "timer_on": timer.on, "timer_link": timer.link.rawValue, "timer_offset_ms": Int(timer.offset),
                     "still_every": Study.stillEvery, "still_side": Study.stillSide, "shot_side": Study.shotSide]) { _, new in new }
        lines.merge(director.lines) { _, new in new }
        lines.merge(camera.kit) { _, new in new }
        store.log(show, "settings", lines)
    }

    /// Counts down from the phase it is called in (idle or paused) and comes
    /// back to it. The count is the longest wait: once the phone has stood
    /// still for a few seconds after the tap, the wait is over. False when
    /// Stop called it off meanwhile.
    private func countDown(_ seconds: Int) async -> Bool {
        guard seconds > 0 else { return true }
        wave += 1
        let mine = wave
        let before = phase
        let tapped = Date()
        let end = tapped.addingTimeInterval(Double(seconds))
        phase = .countdown
        while true {
            let left = Countdown.left(until: end, now: Date())
            if left == 0 { break }
            if steady.still >= Countdown.settle, Date().timeIntervalSince(tapped) >= Countdown.settle { break }
            count = left
            try? await Task.sleep(for: .milliseconds(100))
            guard phase == .countdown, wave == mine else { return false }
        }
        count = 0
        phase = before
        return true
    }

    func pause() {
        guard phase == .running || phase == .framing, let show = record else { return }
        close()
        phase = .paused
        movedInPause = false
        store.log(show, "pause", ["battery": battery])
    }

    /// `wait`: seconds to count down first; nil takes the setting.
    func resume(wait: Int? = nil) async {
        guard phase == .paused else { return }
        guard await countDown(Countdown.clamp(wait ?? countdown)), phase == .paused, let show = record else { return }
        // The phone may stand somewhere else now and the room has changed:
        // what was learned before the pause is not trusted. The line starts
        // where it was and is learned again, seats get new numbers, and
        // `frame` below finds the crowd again.
        if sensitivity == .auto { auto = AutoLevel(start: trigger.on) }
        gate = MusicGate()
        director.reset(after: show.photos)
        if movedInPause { nextPosition() }
        movedInPause = false
        part = Part.next(after: show.photos, rested: Date().timeIntervalSince(closedAt))
        phase = .opening
        guard await open() else { phase = .paused; return }
        store.log(show, "resume", ["battery": battery, "line": trigger.on, "position": position, "part": part, "auto": armed])
        logSettings(show)
        frame()
    }

    /// `quiet`: nobody is there to look at the photos now.
    func stop(quiet: Bool = false) async {
        if phase == .countdown {
            // Nothing is open, so there is nothing to put away. Before a
            // show that is back to the start; after a pause, back to paused.
            count = 0
            if record == nil {
                phase = .idle
                mover.stop()
                moving = false
                word = "Start called off."
            } else {
                phase = .paused
            }
            return
        }
        guard phase != .idle, phase != .stopping, phase != .opening, var show = record else { return }
        let wasPaused = phase == .paused
        // The screen answers at once; the last burst may still be judged.
        phase = .stopping
        if !wasPaused { close() }
        await burst?.value
        show = record ?? show
        phase = .idle
        mover.stop()
        moving = false
        healthTimer?.invalidate()
        batteryWatch.forEach(NotificationCenter.default.removeObserver)
        batteryWatch = []
        readHealth()
        show.ended = Date()
        show.laughs = laughs
        // Photos taken while the timer did not answer get their names from
        // its log as last heard. No waiting for the tablet here.
        if let answer = timer.answer {
            let named = Onstage.fill(&show.photos, log: answer.log, offset: timer.offset, echo: echo(show))
            if named > 0 { store.log(show, "timer_named", ["photos": named, "late": false, "offset_ms": Int(timer.offset)]) }
        }
        store.save(show)
        store.log(show, "stop", ["laughs": laughs, "kept": show.photos.count, "battery": battery])
        store.closeLog(show)
        record = nil
        showTitle = ""
        let ran = show.ended.map { $0.timeIntervalSince(show.started) } ?? 0
        if show.photos.isEmpty, study, ran >= Study.worthKeeping {
            // A long show without one photo is what most needs a look.
            word = "Stopped. No photos this time. The show's notes are kept."
        } else if show.photos.isEmpty {
            // Nothing to look at, so no folder is left behind.
            word = "Stopped. No photos this time."
            store.delete(show)
        } else if added == 0 {
            word = "Stopped. No new photos."
        } else if quiet {
            word = "Show over. \(show.photos.count) photos."
        } else {
            finished = show.id
        }
    }

    /// Camera and microphone on.
    private func open() async -> Bool {
        guard let show = record else { return false }
        do {
            try await camera.start(zoom: zoom > 0 ? zoom : 1)
            zoomNow = zoom > 0 ? zoom : 1
            director.zoom = zoomNow
            camera.setShutter(director.shutter)
            camera.setPhotoWidth(director.photoWidth) { [weak self] offered, used in
                Task { @MainActor in
                    guard let self, let show = self.record else { return }
                    self.store.log(show, "photo_size", ["offered": offered, "used": used])
                }
            }
            director.watch(with: camera) { [weak self] sight in self?.saw(sight) }
            try await listener.start(record: recordSound ? store.soundFile(show) : nil,
                               onSound: { [weak self] sound in Task { @MainActor in self?.heard(sound) } },
                               onFailure: { [weak self] text in Task { @MainActor in self?.note = text } })
            passed = Passed()
            if study {
                soundTape = Tape(store.studyFile(show, "sound", "csv"), header: Study.soundHeader)
                if director.mode.aims { looksTape = Tape(store.studyFile(show, "looks", "jsonl")) }
                let stills = Stills(folder: store.frames(show))
                self.stills = stills
                camera.tap(every: Study.stillEvery) { pixels, orientation in stills.keep(pixels, orientation) }
            } else {
                stills = nil
            }
            return true
        } catch {
            note = "Could not start: \(error.localizedDescription)"
            director.unwatch(camera)
            camera.stop()
            return false
        }
    }

    /// Camera and microphone off.
    private func close() {
        closedAt = Date()
        framing?.cancel()
        framing = nil
        listener.stop()
        director.unwatch(camera)
        camera.untap()
        camera.stop()
        soundTape?.close()
        soundTape = nil
        looksTape?.close()
        looksTape = nil
        subjectBox = nil
        aimWord = ""
        middleLine = nil
        stageMark = nil
        stageWord = ""
        onStage = true
        laughing = false
        music = false
        level = 0
    }

    /// Lets the mode look through the camera and zoom in to fit. Runs at the
    /// start, after every pause and in a new place, because people move.
    private func frame() {
        framing?.cancel()
        phase = .framing
        framing = Task {
            if zoom == 0 {
                let found = await director.frame(with: camera)
                // Stopped, paused or started again meanwhile: not ours any more.
                guard !Task.isCancelled, phase == .framing else { return }
                let fit = found.zoom
                zoomTo(fit)
                if let show = record { store.log(show, "framing", ["faces": found.faces, "zoom": fit]) }
            }
            guard !Task.isCancelled, phase == .framing else { return }
            phase = .running
        }
    }

    private func findPlace() async {
        guard let found = await locator.find(), var show = record else { return }
        show.latitude = found.location.coordinate.latitude
        show.longitude = found.location.coordinate.longitude
        show.place = found.place
        // Photos taken meanwhile are already in `record`; keep them.
        show.photos = record?.photos ?? show.photos
        record = show
        store.save(show)
    }

    private func zoomTo(_ value: Double) {
        zoomNow = value
        director.zoom = value
        camera.setZoom(value)
    }

    // MARK: aiming and following

    /// Camera on before the show: the screen shows what the photos will
    /// show, and in comedian mode the stage is marked with a tap. Nothing
    /// is recorded.
    func aim() async {
        guard phase == .idle, !aiming else { return }
        note = ""
        glance += 1
        let mine = glance
        guard await Camera.allowed() else { note = "Camera access is off. Settings, IYF Cam."; return }
        guard phase == .idle, !aiming, glance == mine else { return }
        director = Directors.make(Mode.ready(mode))
        director.stage = stage ?? .middle
        do {
            try await camera.start(zoom: zoom > 0 ? zoom : 1)
        } catch {
            note = "Could not start: \(error.localizedDescription)"
            return
        }
        // Switched off, or a show begun, while the camera was opening.
        guard glance == mine, phase == .idle || phase == .countdown else {
            if phase == .idle, !aiming { camera.stop() }
            return
        }
        zoomNow = zoom > 0 ? zoom : 1
        director.zoom = zoomNow
        camera.setShutter(director.shutter)
        camera.setPhotoWidth(director.photoWidth) { _, _ in }
        aiming = true
        director.watch(with: camera) { [weak self] sight in self?.saw(sight) }
    }

    func endAim() {
        glance += 1
        guard aiming else { return }
        aiming = false
        director.unwatch(camera)
        camera.stop()
        subjectBox = nil
        aimWord = ""
        middleLine = nil
        stageMark = nil
        stageWord = ""
        onStage = true
    }

    /// A mode was picked on the welcome screen. Not kept: the app asks at each start.
    @Published var chosen = false

    func enter(_ wanted: Mode) {
        guard phase == .idle else { return }
        choose(wanted)
        word = ""
        // Each time the phone is set up it waits for the next show.
        pilot.arm()
        chosen = true
    }

    /// Back to the welcome screen, between shows only.
    func leave() {
        guard phase == .idle else { return }
        endAim()
        chosen = false
        keepAwake()
    }

    /// Another mode for the next show.
    func choose(_ wanted: Mode) {
        guard phase == .idle, wanted != mode else { return }
        endAim()
        mode = wanted
        stage = nil
        word = ""
    }

    /// May the stage be marked with a tap right now?
    var marks: Bool { director.mode.aims && (aiming || phase == .running || phase == .framing) }

    /// A tap on the live picture: this is where the performer stands.
    func mark(at screen: CGPoint) {
        guard marks, let native = camera.native(fromScreen: screen),
              (0...1).contains(native.x), (0...1).contains(native.y) else { return }
        let place = Turn.upright(native, angle: camera.angle)
        let marked = Stage(x: place.x, y: place.y, zoom: zoomNow)
        stage = marked
        if phase == .idle { word = "" }
        director.stage = marked
        camera.pointAt(native)
        stageMark = screen
        if let show = record {
            store.log(show, "stage", ["x": (place.x * 1000).rounded() / 1000, "y": (place.y * 1000).rounded() / 1000,
                                      "zoom": zoomNow])
        }
    }

    /// What a following mode sees, a few times a second.
    private func saw(_ sight: Sight) {
        guard aiming || phase == .running || phase == .framing else { return }
        sights += 1
        stageWord = sight.word
        onStage = director.ready
        let angle = camera.angle
        subjectBox = sight.box.flatMap { camera.screen(native: Turn.native($0, angle: angle)) }
        aimWord = aiming && phase == .idle ? sight.aim : ""
        middleLine = aiming && phase == .idle && director.mode.aims
            ? camera.screen(native: Turn.native(CGRect(x: 0.499, y: 0, width: 0.002, height: 1), angle: angle)) : nil
        if let stage {
            let p = stage.point(at: zoomNow)
            let dot = CGRect(x: p.x - 0.001, y: p.y - 0.001, width: 0.002, height: 0.002)
            stageMark = camera.screen(native: Turn.native(dot, angle: angle)).map { CGPoint(x: $0.midX, y: $0.midY) }
        } else {
            stageMark = nil
        }
        // Stepping out may not wait for a burst to end: the body is leaving the picture.
        if let fit = sight.fit, zoom == 0, burst == nil || fit < zoomNow {
            if let show = record { store.log(show, "zoom", ["from": zoomNow, "to": fit]) }
            zoomTo(fit)
        }
        if let looksTape, record != nil {
            var line: [String: Any] = sight.study
            line["t"] = (Date().timeIntervalSince(clockStart) * 100).rounded() / 100
            line["zoom"] = zoomNow
            if let box = sight.box {
                line["box"] = [box.minX, box.minY, box.width, box.height].map { (Double($0) * 1000).rounded() / 1000 }
            }
            if let cue = sight.cue { line["cue"] = cue.rawValue }
            if let data = try? JSONSerialization.data(withJSONObject: line, options: [.sortedKeys]) {
                looksTape.write(String(decoding: data, as: UTF8.self))
            }
        }
        guard let cue = sight.cue else { return }
        // A cue that leads to no photo is worth a line: it says why.
        let why = phase != .running ? "not_running" : (moving ? "moving" : (music ? "music" : (director.held(cue, laughs: lively) ?? (burst != nil ? "busy" : nil))))
        if let why {
            if let show = record { store.log(show, "passed", ["cue": cue.rawValue, "why": why]) }
            return
        }
        let seen = Date()
        burst = Task { await self.shootBurst(number: 0, cue: cue, seen: seen) }
    }

    /// One line for the self-test: does the mode see the stage?
    var sightWord: String { "\(sights) looks, \(stageWord.isEmpty ? "nothing said" : stageWord), zoom \(zoomNow)" }

    // MARK: motion

    /// One line for the self-test: are the sensors heard?
    var motionWord: String {
        let tilt = steady.tilt.map { "\(($0 * 10).rounded() / 10)" } ?? "unknown"
        return "\(steady.samples) readings, still for \((steady.still * 10).rounded() / 10) s, tilt \(tilt)"
    }

    private func felt(_ sample: MotionSample) {
        lastFelt = Date()
        guard let event = steady.feed(sample) else { return }
        switch event {
        case .moved:
            moving = true
            if let show = record { store.log(show, "moved", ["turn": sample.turn, "push": sample.push]) }
        case .settled(let newPlace, let degrees, let seconds):
            moving = false
            guard let show = record else { return }
            store.log(show, "settled", ["new_place": newPlace, "degrees": (degrees * 10).rounded() / 10,
                                        "seconds": (seconds * 10).rounded() / 10, "swing": steady.swung])
            guard newPlace else { return }
            if phase == .running || phase == .framing {
                // The crowd is somewhere else in the picture now: old seats
                // are wrong and the zoom may no longer fit.
                nextPosition()
                director.reset(after: show.photos)
                // The mark was a place in the old picture. A phone that
                // was only shaken still points at it.
                if degrees >= steady.turned {
                    stage = nil
                    director.stage = .middle
                }
                store.log(show, "new_place", ["position": position])
                frame()
            } else {
                movedInPause = true
            }
        }
    }

    /// A new number for the place the phone stands in, unless the current
    /// one has no photos yet.
    private func nextPosition() {
        if (record?.photos ?? []).contains(where: { $0.position == position }) { position += 1 }
    }

    // MARK: settings that act at once

    func setSensitivity(_ value: Sensitivity) {
        sensitivity = value
        trigger.on = value.on
        line = trigger.on
        if value == .auto { auto = AutoLevel() }
    }

    func setZoom(_ value: Double) {
        zoom = value
        guard phase == .running || phase == .framing || aiming else { return }
        if value > 0 {
            zoomTo(value)
        } else if aiming {
            zoomTo(1)
        } else {
            frame()
        }
    }

    /// One photo by hand, kept whatever is on it.
    func shootNow() {
        guard phase == .running || phase == .framing else { return }
        Task {
            do {
                let data = try await camera.shoot()
                let keeper = await director.judge(data)
                if let id = keep(data, keeper, laugh: 0), let show = record {
                    store.log(show, "hand", ["id": id, "score": (keeper.score * 100).rounded() / 100])
                }
            } catch {
                note = "Photo: \(error.localizedDescription)"
            }
        }
    }

    // MARK: listening

    private func heard(_ heardSound: RoomSound) {
        guard phase == .running || phase == .framing, let show = record else { return }
        // The show's own clock, so pauses do not confuse the timing.
        var sound = heardSound
        sound.time = Date().timeIntervalSince(clockStart)
        if Date().timeIntervalSince(timerAsked) >= 1 { tellDirector(); noteTimer() }
        level = sound.reaction
        let held = gate.feed(sound)
        if held != music {
            music = held
            store.log(show, held ? "music" : "music_over", ["music": gate.music, "speech": gate.speech])
        }
        if sensitivity == .auto {
            // Music is not the room: it would only drag the line down.
            if !held { trigger.on = auto.feed(sound) }
            line = trigger.on
            learning = auto.isWarmingUp
        } else {
            learning = false
        }
        guard phase == .running else {
            // Still finding the picture: the room is heard and noted all the same.
            soundTape?.write(Study.soundRow(sound, line: trigger.on, held: held, moving: moving, laughing: false,
                                            clock: Self.clock.string(from: Date())))
            return
        }
        // A moving phone takes smeared photos of the wrong thing. If the
        // sensors fall silent mid-move, the show must not wait for ever.
        if moving, Date().timeIntervalSince(lastFelt) > 3 {
            moving = false
            store.log(show, "motion_lost", [:])
        }
        let events = trigger.feed(sound, blocked: held || moving)
        let began = events.contains { if case .started = $0 { return true } else { return false } }
        // A laugh that music or a moving phone kept from starting.
        if let why = passed.feed(sound, on: trigger.on, reason: held ? "music" : (moving ? "moving" : nil),
                                 started: began, laughing: trigger.isLaughing) {
            store.log(show, "passed", ["cue": Cue.laugh.rawValue, "why": why, "level": sound.reaction, "line": trigger.on])
        }
        for event in events {
            switch event {
            case .started:
                laughing = true
                laughs += 1
                store.log(show, "laugh", ["n": laughs, "level": sound.reaction, "laugh": sound.laugh,
                                          "cheer": sound.cheer, "line": trigger.on])
                lastLaugh = Date().timeIntervalSinceReferenceDate
                laughTimes = (laughTimes + [lastLaugh ?? 0]).suffix(12)
                let hold = director.held(.laugh, laughs: lively)
                if burst == nil, director.ready, hold == nil {
                    burst = Task { await self.shootBurst(number: self.laughs, cue: .laugh) }
                } else {
                    store.log(show, "passed", ["cue": Cue.laugh.rawValue, "why": hold ?? (burst != nil ? "busy" : "nobody"), "n": laughs])
                }
            case .ended:
                laughing = false
            }
        }
        soundTape?.write(Study.soundRow(sound, line: trigger.on, held: held, moving: moving, laughing: trigger.isLaughing,
                                        clock: Self.clock.string(from: Date())))
    }

    private static let clock: DateFormatter = {
        let format = DateFormatter()
        format.dateFormat = "HH:mm:ss"
        return format
    }()

    /// `cue`: a laugh is shot for as long as it lasts; an act-out or a
    /// face gets three photos and a photo in between two. `seen`: when
    /// the cue was noticed, so the log can say how long the camera took.
    private func shootBurst(number: Int, cue: Cue, seen: Date = Date()) async {
        defer { burst = nil }
        var photos: [Data] = []
        var took: [Int] = []
        // The camera's own time per photo, apart from the waits between.
        var cameraMs: [Int] = []
        let wanted: Int? = cue == .laugh ? nil : (cue == .gesture || cue == .face ? 3 : 2)
        while phase == .running, !moving, photos.count < most,
              wanted.map({ photos.count < $0 }) ?? (laughing || photos.count < fewest) {
            let asked = Date()
            do {
                photos.append(try await camera.shoot(quick: director.quickBursts))
                cameraMs.append(Int(Date().timeIntervalSince(asked) * 1000))
                took.append(Int(Date().timeIntervalSince(seen) * 1000))
            } catch {
                if let show = record { store.log(show, "shot_failed", ["error": "\(error)"]) }
                break
            }
            // One every `gap`, counted from when the last was asked for: a
            // slow camera has had its wait already.
            let rest = gap - .seconds(Date().timeIntervalSince(asked))
            if rest > .zero { try? await Task.sleep(for: rest) }
        }
        guard !photos.isEmpty, let show = record else { return }
        let light = camera.light
        let verdict = await director.choose(from: photos, have: record?.photos ?? show.photos,
                                            keep: keepPerLaugh, cue: cue)
        let ids = verdict.picks.map { keep(photos[$0.index], $0, laugh: number) }
        bursts += 1
        let name = "b-\(Stills.stamp(Date()))-\(bursts)"
        if let stills {
            // Every shot, kept or not, as a small copy the lab can judge again.
            let shots = photos
            Task.detached(priority: .utility) { stills.keep(burst: shots, named: name) }
        }
        var line: [String: Any] = ["laugh": number, "shots": photos.count, "ids": ids.compactMap { $0 },
                                   "kept_scores": verdict.keptScores, "frames": stills == nil ? "" : name,
                                   "cue": cue.rawValue, "took_ms": took, "camera_ms": cameraMs,
                                   "scores": verdict.scores.map { ($0 * 100).rounded() / 100 },
                                   "kept": verdict.picks.map(\.index), "seats": director.people,
                                   "iso": light.iso, "shutter": light.shutter,
                                   "zoom": zoomNow, "battery": battery, "position": position]
        line.merge(verdict.log) { _, mode in mode }
        store.log(show, "burst", line)
    }

    /// Puts a photo on the show's shelf and lets go of what the mode says
    /// the show can do without.
    @discardableResult
    private func keep(_ data: Data, _ keeper: Keeper, laugh: Int) -> String? {
        guard var show = record else { return nil }
        let stamp = DateFormatter()
        stamp.dateFormat = "HHmmss-SSS"
        // With the timer linked a performer's photos carry their tag, not a number.
        let act = director.onStage
        let prefix = keeper.prefix.map { act?.tag ?? $0 }
        let name = [prefix, stamp.string(from: Date()), keeper.suffix].compactMap { $0 }.joined(separator: "_")
        var photo = PhotoRecord(id: name, laugh: laugh, taken: Date(), score: keeper.score,
                                laughing: keeper.laughing, faces: keeper.faces, stars: keeper.stars, position: position,
                                tilt: steady.tilt.map { ($0 * 10).rounded() / 10 },
                                who: keeper.who, cut: keeper.cut, frame: keeper.frame, cue: keeper.cue)
        photo.act = act
        photo.part = part
        do {
            try store.write(data, for: photo, in: show)
        } catch {
            note = "Phone storage: \(error.localizedDescription)"
            return nil
        }
        show.photos.append(photo)
        let extra = director.weed(show.photos, limit: photoLimit)
        if !extra.isEmpty {
            let scores = extra.map { id in ((show.photos.first { $0.id == id }?.score ?? 0) * 100).rounded() / 100 }
            store.erase(extra, in: show)
            show.photos.removeAll { extra.contains($0.id) }
            store.log(show, "pruned", ["ids": extra, "scores": scores, "because_of": photo.id])
        }
        show.laughs = laughs
        record = show
        store.save(show)
        kept = show.photos.count
        if !extra.contains(photo.id) { added += 1 }
        return photo.id
    }

    /// Keeps the battery reading on the screen fresh between health notes.
    private func watchBattery() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        guard batteryWatch.isEmpty else { return }
        for name in [UIDevice.batteryLevelDidChangeNotification, UIDevice.batteryStateDidChangeNotification] {
            batteryWatch.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.readBattery() }
            })
        }
    }

    private func readBattery() {
        let value = Double(UIDevice.current.batteryLevel)
        if value >= 0 { battery = value }
        let state = UIDevice.current.batteryState
        charging = state == .charging || state == .full
    }

    private func readHealth() {
        readBattery()
        let state = ProcessInfo.processInfo.thermalState
        hot = state == .serious || state == .critical
        // The strongest shaking since the last note: what "still" looks
        // like in this room, for setting the lines.
        let shake = steady.takePeaks()
        if let show = record {
            store.log(show, "health", ["battery": battery, "thermal": state.rawValue, "line": line,
                                       "turn": (shake.turn * 1000).rounded() / 1000,
                                       "push": (shake.push * 1000).rounded() / 1000])
        }
    }
}
