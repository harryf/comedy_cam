import SwiftUI
import UIKit

/// A walk through every screen for screenshots, for checks from the Mac:
/// launch the app with `-tour` and it shows each screen with made-up shows,
/// saves a picture of it and quits. Nothing of the real shows is touched:
/// the tour has its own shelf in the caches folder. See `scripts/tour.sh`.
@MainActor
enum Tour {
    static var wanted: Bool { CommandLine.arguments.contains("-tour") }

    static var folder: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("tour", isDirectory: true)
    }

    /// An empty shelf with three made-up shows on it.
    static func shelf() -> URL {
        let files = FileManager.default
        try? files.removeItem(at: folder)
        let root = folder.appendingPathComponent("shelf", isDirectory: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let plans: [(id: String, title: String?, photos: Int, laughs: Int, hoursAgo: Double, shared: Bool, saved: Bool)] = [
            ("2026-12-10_2000_Comedy-Brew", "Comedy Brew", 14, 61, 22, false, false),
            ("2026-12-08_2000_Jokes-Jokes-Jokes", "Jokes, Jokes, Jokes", 9, 38, 70, true, false),
            ("2026-12-04_2130", nil, 5, 17, 166, true, true),
        ]
        for plan in plans {
            let home = root.appendingPathComponent(plan.id, isDirectory: true)
            try? files.createDirectory(at: home.appendingPathComponent("photos"), withIntermediateDirectories: true)
            let started = Date().addingTimeInterval(-plan.hoursAgo * 3600)
            var show = ShowRecord(id: plan.id, started: started)
            show.ended = started.addingTimeInterval(7200)
            show.title = plan.title
            show.showStart = started
            show.place = "ROBIN's"
            show.laughs = plan.laughs
            if plan.shared { show.shared = started.addingTimeInterval(9000) }
            for n in 0..<plan.photos {
                let id = "laugh-\(n + 1)"
                let faces = [FaceBox(x: 0.30, y: 0.34, w: 0.12, h: 0.18, worth: 0.8),
                             FaceBox(x: 0.52, y: 0.38, w: 0.11, h: 0.17, worth: 0.6)]
                var photo = PhotoRecord(id: id, laugh: n == 3 ? 0 : n + 1, taken: started.addingTimeInterval(Double(n) * 400),
                                        score: 0.95 - Double((n * 7) % 13) * 0.06, laughing: 1 + (n * 5) % 4, faces: faces,
                                        position: n < plan.photos / 2 ? 1 : 2)
                if n == 2 { photo.look = Look(preset: .mono) }
                if plan.saved { show.saved[id] = "demo" }
                show.photos.append(photo)
                try? picture(n + plan.laughs, of: plan.photos + 9).write(to: home.appendingPathComponent("photos/\(id).heic"))
            }
            if plan.shared, !plan.saved {
                // A gallery with one photo still to send.
                var copy = DriveCopy(folder: "demo", link: "https://drive.google.com/drive/folders/demo", open: true)
                for photo in show.photos.dropLast() {
                    copy.sent[photo.id] = .init(file: photo.id, mark: DriveCopy.mark(photo, in: show))
                }
                show.drive = copy
            }
            try? encoder.encode(show).write(to: home.appendingPathComponent("show.json"))
        }
        return root
    }

    /// A stand-in for a crowd photo: a dim room with heads in it. No real
    /// audience picture leaves the phone or enters the repo this way.
    private static func picture(_ n: Int, of count: Int) -> Data {
        let size = CGSize(width: 1600, height: 1200)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.8) { context in
            let hue = CGFloat(n) / CGFloat(max(1, count))
            let colors = [UIColor(hue: hue, saturation: 0.55, brightness: 0.42, alpha: 1).cgColor,
                          UIColor(hue: hue + 0.08, saturation: 0.7, brightness: 0.12, alpha: 1).cgColor] as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
            context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
            for head in 0..<9 {
                let x = CGFloat((head * 173 + n * 97) % 1400) + 100
                let y = CGFloat(380 + (head * 131 + n * 53) % 520)
                let r = CGFloat(70 + (head * 29) % 60)
                UIColor(hue: 0.07, saturation: 0.45, brightness: 0.85 - CGFloat(head % 4) * 0.12, alpha: 1).setFill()
                context.cgContext.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
                UIColor(white: 0.08, alpha: 1).setFill()
                context.cgContext.fillEllipse(in: CGRect(x: x - r * 0.45, y: y + r * 0.15, width: r * 0.9, height: r * 0.5))
            }
        }
    }

    /// Saves what is on the screen right now.
    static func shoot(_ name: String) {
        guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .flatMap(\.windows).first(where: \.isKeyWindow) else { return }
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        try? image.pngData()?.write(to: folder.appendingPathComponent("\(name).png"))
        print("tour: \(name) \(Int(window.bounds.width))x\(Int(window.bounds.height))")
        fflush(stdout)
    }
}

/// Shows one screen after the other and takes a picture of each.
struct TourView: View {
    enum Screen { case welcome, show, settings, shows, review, gallery, photo }
    @EnvironmentObject private var show: Show
    @EnvironmentObject private var store: ShowStore
    @State private var stage = Screen.welcome

    var body: some View {
        Group {
            switch stage {
            case .welcome: WelcomeView()
            case .show: ShowView()
            case .settings: SettingsView()
            case .shows: ShowsView()
            case .review: NavigationStack { ReviewView(showID: store.shows.first?.id ?? "") }
            case .gallery: NavigationStack { ReviewView(showID: store.shows.dropFirst().first?.id ?? "") }
            case .photo:
                NavigationStack {
                    PhotoPager(showID: store.shows.first?.id ?? "", start: store.shows.first?.photos.first?.id ?? "", byScore: true)
                }
            }
        }
        .task { await run() }
    }

    private func pause(_ seconds: Double = 1.2) async { try? await Task.sleep(for: .seconds(seconds)) }

    private func run() async {
        await pause(2.5)
        Tour.shoot("00-welcome")
        stage = .show
        await pause(2.5)
        Tour.shoot("01-idle")
        show.aiming = true
        await pause()
        Tour.shoot("01b-idle-with-picture")
        let usualAuto = show.autopilot
        show.timer.pretend("start"); show.chosen = true; show.autopilot = true
        await pause()
        Tour.shoot("01c-auto-waiting")
        show.phase = .paused; show.showTitle = "Comedy Brew"; show.kept = 31; show.battery = 0.7
        await pause()
        Tour.shoot("01d-auto-break")
        show.phase = .idle; show.showTitle = ""; show.autopilot = usualAuto; show.aiming = false
        await pause()
        show.word = "Stopped. 14 photos."
        await pause()
        Tour.shoot("02-idle-after-show")
        show.word = ""
        show.phase = .countdown; show.count = 7
        await pause()
        Tour.shoot("03-countdown")
        show.phase = .framing
        show.showTitle = "Comedy Brew"
        show.laughs = 0; show.kept = 0; show.battery = 0.86
        await pause()
        Tour.shoot("04-finding-the-crowd")
        show.phase = .running; show.learning = true; show.level = 0.22; show.line = 0.55
        await pause()
        Tour.shoot("05-learning")
        show.learning = false; show.laughs = 23; show.kept = 31; show.level = 0.31
        await pause()
        Tour.shoot("06-listening")
        show.laughing = true; show.level = 0.78
        await pause()
        Tour.shoot("07-laugh")
        show.laughing = false; show.level = 0.4; show.music = true
        await pause()
        Tour.shoot("08-music")
        show.music = false; show.moving = true; show.hot = true; show.battery = 0.17
        await pause()
        Tour.shoot("09-moved-hot-low-battery")
        show.moving = false; show.hot = false; show.battery = 0.64; show.phase = .paused
        await pause()
        Tour.shoot("10-paused")
        show.phase = .idle; show.showTitle = ""
        show.note = "Camera access is off. Settings, IYF Cam."
        await pause()
        Tour.shoot("11-note")
        show.note = ""

        // Comedian mode stands upright; the screen turns with the mode.
        // The setting is put back.
        let usual = show.mode
        show.mode = .comedian
        await pause(2.5)
        Tour.shoot("15-comedian-idle-tall")
        show.aiming = true
        show.subjectBox = CGRect(x: 120, y: 250, width: 130, height: 330)
        show.stageMark = CGPoint(x: 185, y: 300)
        show.middleLine = CGRect(x: 187, y: 0, width: 1.5, height: 812)
        show.aimWord = AimCheck(reach: 2.1, turn: .right).word
        await pause()
        Tour.shoot("16-comedian-aiming-tall")
        show.stage = Stage(x: 0.5, y: 0.3, zoom: 1); show.stageWord = "Comedian 1"
        await pause()
        Tour.shoot("14-comedian-marked-tall")
        show.aiming = false; show.stage = nil; show.subjectBox = nil; show.stageMark = nil; show.stageWord = ""; show.aimWord = ""; show.middleLine = nil
        show.phase = .running; show.showTitle = "Comedy Brew"; show.laughs = 12; show.kept = 9; show.battery = 0.71
        show.stageWord = "Comedian 2"; show.level = 0.3; show.line = 0.55
        await pause()
        Tour.shoot("17-comedian-running-tall")
        show.onStage = false; show.stageWord = "Stage empty"
        await pause()
        Tour.shoot("18-comedian-stage-empty-tall")
        show.onStage = true; show.stageWord = ""; show.phase = .paused
        await pause()
        Tour.shoot("19-comedian-paused-tall")
        show.phase = .idle; show.showTitle = ""
        show.mode = usual
        Turning.allow(.landscape)
        await pause(2)

        for (name, next) in [("settings", Screen.settings), ("shows", .shows), ("review", .review), ("gallery", .gallery), ("photo", .photo)] {
            stage = next
            Turning.allow(.landscape)
            await pause(2.5)
            Tour.shoot("2\(name)-wide")
            Turning.allow(.portrait)
            await pause(2.5)
            Tour.shoot("3\(name)-tall")
        }
        print("tour: done")
        fflush(stdout)
        exit(0)
    }
}
