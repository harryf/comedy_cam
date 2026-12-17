import Network
import SwiftUI
import VisionKit

/// The link to the Stage Timer, the tablet that shows comedians their
/// clock. It knows which show is on and who is on stage. Read only: the
/// app asks `/api/state` and never sends a key, a change or its own name.
/// The tablet is found on the WiFi by itself (Bonjour); an address typed
/// or scanned from the tablet's QR code is the way round a network that
/// hides it. Nothing here may hold up a show: with no answer the app
/// works as it did without the timer, and names come from the timer's
/// log once it answers again.
@MainActor
final class StageTimer: ObservableObject {
    enum Link: String { case off, looking, linked, lost }

    @Published private(set) var link = Link.off
    @Published private(set) var answer: TimerAnswer?
    /// Why nothing is found, when iOS says so.
    @Published private(set) var hint = ""
    /// Host and port of the tablet as last found, typed or scanned.
    @Published private(set) var address = UserDefaults.standard.string(forKey: "timerAddress") ?? ""
    @Published private(set) var on = UserDefaults.standard.bool(forKey: "timerOn")

    /// Tablet clock minus this phone's clock, in milliseconds.
    private(set) var offset = 0.0
    private(set) var heard: Date?
    /// Called when the show on the tablet changed or the link came or went.
    var changed: (@MainActor () -> Void)?

    private var loop: Task<Void, Never>?
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        // The tablet answers a waiting call after 8 s at the latest.
        config.timeoutIntervalForRequest = 12
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    /// An answer older than this says nothing about right now.
    static let fresh = 25.0

    init() { if on { start() } }

    var live: Bool { link == .linked && heard.map { Date().timeIntervalSince($0) < Self.fresh } ?? false }

    /// The show loaded on the tablet, when the link is up.
    var showName: String? {
        guard live, let name = answer?.show, !ShowName.clean(name).isEmpty else { return nil }
        return name
    }

    /// Who is on stage right now. Nil without a live link.
    func onStage(at date: Date = Date()) -> Act? {
        guard live, let answer else { return nil }
        return Onstage.who(answer.log, at: date, offset: offset)
    }

    /// The set that ended last, when none runs. Nil without a live link.
    func offStage(at date: Date = Date()) -> Onstage.Off? {
        guard live, let answer else { return nil }
        return Onstage.off(answer.log, at: date.timeIntervalSince1970 * 1000 + offset)
    }

    /// For the settings screen.
    var status: String {
        switch link {
        case .off: return "Off"
        case .looking: return hint.isEmpty ? "Looking on the WiFi" : hint
        case .lost: return hint.isEmpty ? (address.isEmpty ? "Not found" : "No answer from \(address)") : hint
        case .linked:
            let show = answer.map { ShowName.clean($0.show) } ?? ""
            let name = show.isEmpty ? "Found, no show loaded" : show
            return onStage().map { "\(name): \($0.name) on stage" } ?? name
        }
    }

    func turn(_ on: Bool) {
        self.on = on
        UserDefaults.standard.set(on, forKey: "timerOn")
        if on { start() } else { stop() }
    }

    /// An address typed in, or the text of the tablet's QR code. Only host
    /// and port are kept.
    @discardableResult
    func use(_ text: String) -> Bool {
        guard let parsed = TimerAddress.parse(text) else { return false }
        remember(parsed)
        if on { stop(); start() }
        return true
    }

    private func remember(_ found: String) {
        address = found
        UserDefaults.standard.set(found, forKey: "timerAddress")
    }

    /// For the self-test: the tablet as if it showed this screen now.
    func pretend(_ screen: String) {
        loop?.cancel()
        loop = nil
        on = true
        var made = TimerAnswer()
        made.v = (answer?.v ?? 0) + 1
        made.now = Date().timeIntervalSince1970 * 1000
        made.show = "Self-test"
        made.screen = screen
        answer = made
        offset = 0
        heard = Date()
        link = .linked
        changed?()
    }

    private func start() {
        guard loop == nil else { return }
        link = .looking
        loop = Task { [weak self] in await self?.run() }
    }

    private func stop() {
        loop?.cancel()
        loop = nil
        link = .off
        answer = nil
        heard = nil
        hint = ""
        changed?()
    }

    private func run() async {
        var misses = address.isEmpty ? 2 : 0
        while !Task.isCancelled {
            if misses >= 2 {
                // Not where it was, or never found: look on the WiFi.
                switch await Finder.find(seconds: 8) {
                case .found(let place): remember(place); hint = ""
                case .refused: hint = "Local network access is off. Settings, IYF Cam."
                case .nothing: hint = ""
                }
                if Task.isCancelled { return }
            }
            if !address.isEmpty, await ask() {
                misses = 0
                continue
            }
            misses += 1
            if link != .lost, misses >= 2 {
                link = .lost
                changed?()
            }
            try? await Task.sleep(for: .seconds(misses > 6 ? 10 : 3))
        }
    }

    /// One call to the tablet. Once linked it waits there for a change.
    private func ask() async -> Bool {
        var text = "http://\(address)/api/state"
        if link == .linked, let v = answer?.v { text += "?wait=\(v)" }
        guard let url = URL(string: text) else { return false }
        guard let (data, response) = try? await session.data(from: url), !Task.isCancelled else { return false }
        let at = Date()
        guard (response as? HTTPURLResponse)?.statusCode == 200, let read = TimerAnswer.read(data) else { return false }
        let before = (link, answer?.v)
        answer = read
        offset = read.offset(heard: at)
        heard = at
        link = .linked
        hint = ""
        if before.0 != .linked || before.1 != read.v { changed?() }
        return true
    }

    /// One call for a check from the Mac: what came back, in words.
    func probe(_ place: String) async -> String {
        guard let url = URL(string: "http://\(place)/api/state") else { return "no address" }
        var request = URLRequest(url: url)
        request.timeoutInterval = 5
        do {
            let (data, response) = try await session.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard let read = TimerAnswer.read(data) else { return "HTTP \(code), \(data.count) bytes, not the timer's answer" }
            let late = Int(read.offset(heard: Date()))
            let now = Onstage.who(read.log, at: read.now)
            return "HTTP \(code), v \(read.v), show \"\(ShowName.clean(read.show))\", screen \(read.screen), \(read.slots) in the lineup, \(read.log.count) sets in the log, on stage \(now?.name ?? "nobody"), tablet clock ahead by \(late) ms"
        } catch {
            return "no answer: \((error as NSError).domain) \((error as NSError).code)"
        }
    }
}

/// Looks for the tablet on the WiFi and says where it is.
enum Finder {
    enum Result: Sendable { case found(String), refused, nothing }

    static func find(seconds: Double) async -> Result {
        await withCheckedContinuation { done in
            let queue = DispatchQueue(label: "timer.find")
            let browser = NWBrowser(for: .bonjour(type: "_stagetimer._tcp", domain: nil), using: .tcp)
            let once = Once { result in
                browser.cancel()
                done.resume(returning: result)
            }
            browser.stateUpdateHandler = { state in
                // iOS answers a refused permission with a policy error.
                if case .waiting(let error) = state, case .dns(let code) = error, code == -65570 { once.finish(.refused) }
                if case .failed = state { once.finish(.nothing) }
            }
            browser.browseResultsChangedHandler = { results, _ in
                guard let first = results.first, once.claim() else { return }
                // An address the app can call: IPv4, so it fits a plain URL.
                let plain = NWParameters.tcp
                (plain.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = .v4
                let line = NWConnection(to: first.endpoint, using: plain)
                line.stateUpdateHandler = { state in
                    switch state {
                    case .ready:
                        if case .hostPort(let host, let port)? = line.currentPath?.remoteEndpoint {
                            let name = "\(host)".split(separator: "%").first.map(String.init) ?? ""
                            once.finish(TimerAddress.parse("\(name):\(port.rawValue)").map(Result.found) ?? .nothing)
                        } else {
                            once.finish(.nothing)
                        }
                        line.cancel()
                    case .failed, .waiting:
                        once.finish(.nothing)
                        line.cancel()
                    default: break
                    }
                }
                line.start(queue: queue)
            }
            browser.start(queue: queue)
            queue.asyncAfter(deadline: .now() + seconds) { once.finish(.nothing) }
        }
    }

    /// Answers once, whoever is first.
    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        private var claimed = false
        private let tell: (Result) -> Void

        init(_ tell: @escaping (Result) -> Void) { self.tell = tell }

        /// The first result to be followed up; later ones are ignored.
        func claim() -> Bool {
            lock.lock(); defer { lock.unlock() }
            if claimed || done { return false }
            claimed = true
            return true
        }

        func finish(_ result: Result) {
            lock.lock()
            let first = !done
            done = true
            lock.unlock()
            if first { tell(result) }
        }
    }
}

/// Reads the QR code in the tablet's drawer. Its own small camera view:
/// only offered while the show's camera is off.
struct CodeScanner: UIViewControllerRepresentable {
    let found: (String) -> Void

    static var possible: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    func makeCoordinator() -> Reader { Reader(found) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])],
                                                qualityLevel: .balanced, recognizesMultipleItems: false,
                                                isHighFrameRateTrackingEnabled: false, isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        if !scanner.isScanning { try? scanner.startScanning() }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Reader) {
        scanner.stopScanning()
    }

    final class Reader: NSObject, DataScannerViewControllerDelegate {
        private let found: (String) -> Void
        init(_ found: @escaping (String) -> Void) { self.found = found }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in addedItems {
                if case .barcode(let code) = item, let text = code.payloadStringValue { found(text) }
            }
        }
    }
}
