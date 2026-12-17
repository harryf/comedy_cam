import SwiftUI

/// What the app shows when it is opened: upright, and one question.
/// The answer sets the mode and turns the screen the way that mode is shot.
struct WelcomeView: View {
    @EnvironmentObject private var show: Show
    @EnvironmentObject private var store: ShowStore
    @EnvironmentObject private var gallery: Gallery
    @State private var galleriesOpen = false
    @State private var settingsOpen = false

    /// What waits behind the galleries door.
    private var shelf: String {
        let here = store.shows.count, links = gallery.book.count
        if here == 0, links == 0 { return "Nothing yet" }
        return [here > 0 ? "\(Plural.of(here, "show")) on this phone" : nil,
                links > 0 ? "\(links) on Google Drive" : nil].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                Image("Logo").resizable().scaledToFit().frame(width: 112, height: 112).clipShape(Circle())
                Text("Comedy Cam").font(Brand.poster(44)).textCase(.uppercase).kerning(0.8)
                    .foregroundStyle(Brand.cream).lineLimit(1).minimumScaleFactor(0.6)
                    .padding(.top, 14)
                Text("Who is the camera for tonight?")
                    .font(.subheadline).foregroundStyle(Brand.muted)
                    .padding(.top, 2)
                VStack(spacing: 12) {
                    ForEach(Mode.built, id: \.self) { mode in
                        ModeDoor(mode: mode) { show.enter(mode) }
                    }
                }
                .padding(.top, 24)
                Door(icon: "photo.stack", title: "Galleries", promise: "Photos of past shows and links to share",
                     note: shelf, noteIcon: "link") { galleriesOpen = true }
                    .padding(.top, 24)
                Spacer(minLength: 0)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Brand.pad)
            RoundIcon(icon: "gearshape.fill", label: "Settings") { settingsOpen = true }
                .padding(.trailing, Brand.pad).padding(.top, Brand.gap)
        }
        .statusBarHidden()
        .onAppear { Turning.allow(.portrait) }
        // Settings and photos may be read either way up.
        .onChange(of: galleriesOpen || settingsOpen) { _, reading in Turning.allow(reading ? .allButUpsideDown : .portrait) }
        .sheet(isPresented: $galleriesOpen) { ShowsView() }
        .sheet(isPresented: $settingsOpen) { SettingsView() }
    }
}

/// The welcome screen until a mode is chosen, then the show.
struct RootView: View {
    @EnvironmentObject private var show: Show

    var body: some View {
        if show.chosen { ShowView() } else { WelcomeView() }
    }
}
