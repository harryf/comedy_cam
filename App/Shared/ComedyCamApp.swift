import SwiftUI
import UIKit

/// Which ways up the screen may be. The app opens upright on the welcome
/// screen; crowd mode is then sideways only and comedian mode upright only,
/// so the phone gets mounted the way the photos are wanted.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    static var turns: UIInterfaceOrientationMask = .portrait

    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Self.turns
    }
}

@MainActor
enum Turning {
    static func allow(_ mask: UIInterfaceOrientationMask) {
        AppDelegate.turns = mask
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                var controller = window.rootViewController
                while let current = controller {
                    current.setNeedsUpdateOfSupportedInterfaceOrientations()
                    controller = current.presentedViewController
                }
            }
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
        }
    }
}

@main
struct ComedyCamApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store: ShowStore
    @StateObject private var show: Show
    @StateObject private var handover: Handover
    @StateObject private var diary: Diary
    @StateObject private var timer: StageTimer
    @StateObject private var account: GoogleAccount
    @StateObject private var gallery: Gallery

    init() {
        let store = ShowStore(root: Tour.wanted ? Tour.shelf() : nil)
        _store = StateObject(wrappedValue: store)
        let diary = Diary()
        _diary = StateObject(wrappedValue: diary)
        let timer = StageTimer()
        _timer = StateObject(wrappedValue: timer)
        let show = Show(store: store, diary: diary, timer: timer)
        _show = StateObject(wrappedValue: show)
        let account = GoogleAccount()
        _account = StateObject(wrappedValue: account)
        _gallery = StateObject(wrappedValue: Gallery(store: store, account: account) { show.active })
        _handover = StateObject(wrappedValue: Handover(store: store))
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if Tour.wanted { TourView() } else { RootView() }
            }
                .environmentObject(store)
                .environmentObject(show)
                .environmentObject(handover)
                .environmentObject(diary)
                .environmentObject(timer)
                .environmentObject(account)
                .environmentObject(gallery)
                .preferredColorScheme(.dark)
                .persistentSystemOverlays(.hidden)
                .tint(Brand.yellow)
                .task { if SelfTest.wanted { await SelfTest.run(show) } }
        }
    }
}
