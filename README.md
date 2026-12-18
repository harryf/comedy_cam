# Comedy Cam

An iPhone app for IN YOUR FACE shows, with two modes. Crowd mode photographs the audience when it laughs. Comedian mode faces the stage and follows whoever performs; it is a first version, not yet tried on a real stage. Until December 2026 the app was called Crowd Camera. On the home screen, in Settings and in the Files app it goes by the short label "IYF Cam", because the full name does not fit under the icon.

In crowd mode the phone stands by the stage and faces the crowd. It listens for laughter, takes a burst of photos during each laugh, and keeps the ones with the best laughing faces. After the show you give them a look and send them to the Mac by AirDrop. They only go into the phone's Photos if you ask.

## Put it on the phone

No paid developer account is needed, only an Apple ID.

1. Once: open Xcode, Settings, Accounts, add your Apple ID.
2. Once: on the phone, Settings, Privacy & Security, Developer Mode, on. The phone restarts.
3. Plug the phone into the Mac, unlock it, tap Trust.
4. Run `scripts/install.sh`.
5. First time only: on the phone, Settings, General, VPN & Device Management, trust your Apple ID.

A free Apple ID signs the app for 7 days. After that it will not open: plug in and run `scripts/install.sh` again. Photos and logs stay.

## Two modes

The app opens upright on a welcome screen that offers **Crowd** and **Comedian**, and below them **Galleries**: past shows and their links. The gear opens the settings. Crowd mode then runs with the phone on its side only, comedian mode upright only; the arrow top left of an idle show screen leads back to the choice. Crowd mode is the rest of this page. Each show is shot in one mode; two phones can shoot both at once.

### Comedian mode

1. Stand the phone upright at the back of the room, facing the stage.
2. The screen shows what the camera sees. Tap where the comedian will stand: the banner, the mic stand or the back wall. A yellow frame shows who the app follows. The zoom is automatic unless you choose a lens at the top left.
3. Turn the phone until the stage stands on the line down the middle of the picture. The zoom grows from the middle, so a stage off to one side keeps the pictures wide. The status line says how far the zoom will reach and which way to turn.
4. Tap Start. Pause, Resume and Stop work as in crowd mode.

With the Stage Timer linked it takes no stage photos while the tablet shows its start card or the break: the people in front of the stage then are guests. A laughing room overrules the card (3 laughs in 2 minutes), in case nobody pressed the button on the tablet. Photos between sets and after the end card go to the host when it is the host who stands there.

It takes photos when the crowd laughs, on a big gesture, when the performer pulls a face, and every 20 seconds in between, but only while somebody stands on the stage and no music plays. Of each performer it keeps the best four close pictures (chest and face) and four wide ones (whole body), from different moments. Both are cut from the same photo. For the close pictures a face that is doing something (a shout, a grin, raised brows) beats one that is only talking; the talking ones are kept when there is nothing better.

Performers are told apart by what they wear and numbered in the order of their first kept photo: `comedian-01_211432-123_close`. The host keeps one number all night. Two people in the same shirt share a number. Real names come later, with the Stage Timer.

Both numbers (how many of each, how often in between) are under the gear, Comedian mode. A tap on the picture during the show marks the stage again.

## At a show

1. Put the phone on silent to be safe. Since 0.9.9 the app asks the camera for no shutter sound, whatever the ring setting.
2. Charge the phone first. It runs on battery with the camera on all night.
3. Stand it by the stage, facing the crowd, faces lit if you can.
4. The left of the screen shows the whole picture the camera sees, so you can place the phone by it. After 3 minutes without a touch the picture goes off to spare the battery. Tap Start, then put the phone in its place. The show begins once the phone has stood still for 3 seconds, or after 10 seconds at the latest (Stop calls the start off; the gear sets the longest wait from none to 60 seconds). Then it looks at the crowd for 12 seconds and zooms to fit it, then listens.
5. The screen goes black after 30 seconds. Tap to wake it.
6. Tap Pause at the break and Resume after it. Resume waits like Start, so the phone can be moved. The app then frames the crowd and learns the room again. If the phone is knocked or moved during the show, photos wait until it stands still; at a new angle the photos count as a new position (keyword "position 2").
7. Tap Stop at the end. The show's photos open. A show with no photos just says so and leaves no folder behind.

Mount the phone on its side. The show screen only turns sideways; Settings and the photos can be read either way up.

With the Stage Timer tablet on the same WiFi, switch on "Use the Stage Timer" under the gear. The app finds the tablet by itself and only reads from it. Shows then take the name loaded on the timer, a comedian's photos carry their handle or name in place of a number (`bo.example_211432-123_close`), and crowd photos note who was on stage. If "Tablet" stays at "Looking on the WiFi", scan the QR code in the tablet's drawer or type its address; only the address is kept. Photos taken while the tablet did not answer get their names at Stop or when it answers again, up to 36 hours later. After END SET a comedian keeps the name while they are still the one on stage; whoever else stands there before the next set is filed under `between-sets`.

### Auto mode

With the Stage Timer in use, an **Auto** switch stands on the crowd and comedian screens (and under the gear). Switch it on, put the phone in its place, leave the app open and walk away:

| The tablet shows | The phone |
|---|---|
| The start screen | Waits. After 30 seconds its screen goes black |
| The first set, or the host | Starts |
| The break | Pauses after 1 minute |
| The second half | Goes on |
| The end card | Stops after 2 minutes, then lets the phone lock |

Since 0.15 it also listens to the room: while people still laugh, the break and the end have not come, whatever the tablet shows. It rests after 90 seconds without a laugh (5 minutes at most) and stops after 150 seconds without one (20 minutes at most).

The buttons still work. Pause by hand holds until the evening moves on; Stop by hand ends Auto for that show. It runs one show each time you come in from the welcome screen or switch it on. In comedian mode tap the stage first. If the tablet cannot be reached for 3 minutes while the phone waits or rests, it starts by itself: too many photos are weeded, a missed half is gone.

Without the timer, shows can take their name from a calendar. Choose one under the gear, Show names (the app asks for calendar access once and only reads). Start from 1 hour before an event to 2 hours after it and the show gets the event's start time and title, without emojis and without anything in square brackets: `2026-12-17_2000 Comedy Brew`. Stop and Start again in that time and the photos go into the same show. With two events close together, the one that is running wins, then the one about to start, then the one that is over. With no event near, or no calendar chosen, the show is named by date and time.

Photos are safe from the moment they are kept: each one is written straight to the show's folder on the phone (Files app, On My iPhone, IYF Cam), with the show's list updated after every photo. If the app crashes or the battery dies, open the app again and the show is under the photo stack icon with everything it had kept. Only a burst still being judged (up to 6 shots, about a second) can be lost. The folders go when you delete the show or the app.

The app learns the room. For the first two minutes it uses a middle setting; after that it moves the trigger line so that about the loudest 6% of the last ten minutes counts as a laugh. A cold first half and a loud second half both give photos. The white bar is the laugh level, the red line is where the camera fires.

While music plays (walk-on, jingle, break) the app takes no photos and says "Music, waiting". It starts again when somebody talks.

It prefers photos where two or more people laugh together with the room behind them, because those are the ads that work. Since 0.14 it looks for faces all over the room, also in the rows behind, and takes each group that laughs together as a picture of its own with its own crop. Each further photo of the same people or the same corner counts for less, so the photos spread over the room, with a few of the whole room. People are told apart by where they sit (no face recognition). Crops can be as tight as 30% of the photo, about 1,200 pixels: fine for a post or a story, too small for print. The full photo is always kept. "Look all round the room" under the gear switches back to the old rule.

Photos stay in the app during the show. The limit (150 by default) counts for each half of a crowd show, so a loud second half does not push out the first. A rest of 5 minutes or more makes a new half. Past it the photo worth least to the set is dropped each time a better one comes in, so a show never fills the phone.

## After the show

The review screen has every kept photo, best first. One look applies to the whole show: Club (warm, deeper blacks, dark edges), Clean, Black and white or Untouched, with strength, brightness and a crop in on the laughing faces. Tap a photo to give it its own look or delete it.

- Google Drive makes a public gallery: a folder for this show inside "Comedy Cam" in your Drive, open to anyone who has the link. "Send link" and "Copy" hand the link on. After a change on the phone (a photo deleted, another look) tap Update. A photo you take out of the folder in Drive stays out. Close the link in the gallery's menu. Links of shows no longer on the phone stay under Galleries on the welcome screen.
- Share all opens the share sheet with every finished photo: pick the MacBook for AirDrop, or Save to Files. Nothing goes into Photos on this way out. Each photo carries the date, the place, the show name, keywords and a caption.
- Copy to Photos puts the finished photos into the folder "Comedy Cam", one album per show. It is off by default; the gear has a switch to do it at every Stop.
- Once a show has been shared it says so, with a button to delete it from the phone. Delete show removes the folder, its photos, log and sound after one confirmation. Copies in Photos stay. In the list of shows, swipe a show to delete it.
- Type the venue name once; the app uses it again at the same spot.

The gear holds the rest: laugh level and zoom (both automatic by default), photos kept per laugh, the limit per half, the calendar for show names, the copy to Photos, sound recording.

Each show is also a folder in the Files app (On My iPhone, IYF Cam) with the originals, `log.jsonl` (every laugh, score, light and battery reading) and the room sound. Those are for tuning.

## Learning from a show

With "Keep learning data" on under the gear (it is by default), a show also keeps a small copy of every shot, a small picture of the room every 5 seconds, every sound reading and, in comedian mode, every look at the stage. The log says what the app passed over and why.

Your part is the heart: in the review, open a photo and tap the heart on the ones you would post. Likes, deletes and shares are the verdict the app learns from.

To bring it home, plug the phone in and run `scripts/pull.sh`, then `swift run camlab learn lab-out/shows/*`. Without a cable: the show's menu (the circle with three dots), "Send learning data", AirDrop the zip. The small pictures show the audience: they stay on the phone and the Mac, never in the repo. "Delete learning data" in the same menu removes them and keeps the photos.

## On the Mac

| Command | What it does |
|---|---|
| `scripts/test.sh` | runs the tests |
| `swift run camlab listen <audio>` | lists the laughs the phone would hear in a recording |
| `swift run camlab faces <photo>... --detail` | scores photos the way the phone does |
| `swift run camlab replay <csv>...` | replays the automatic level and the music gate over many `listen --csv` files |
| `swift run camlab auto <csv>` | replays the automatic laugh level over a `listen --csv` file |
| `swift run camlab look <photo> --out <file>` | finishes a photo the way the phone does |
| `scripts/install.sh` | builds and installs on the phone |
| `scripts/icon.sh <logo.png>` | draws the app icon (a camera face with the logo as lens); needs ImageMagick |
| `scripts/tour.sh` | phone unlocked: takes a picture of every screen with made-up shows, into `lab-out/tour` |

## How it is built

`Sources/CamCore` holds the logic and runs on both Mac and phone: `RoomSound` (Apple's sound classifier reduced to laugh, cheer, speech), `LaughTrigger` (start and end of a laugh), `FaceScorer` (Apple Vision lip landmarks: mouth opening and width per face), `BurstPicker` (which shots to keep), `AutoLevel` (learns the room), `MusicGate` (no photos during music), `Seats` and `Variety` (not the same people every time), `Framing` (zoom to fit the crowd), `LookEngine` (crop, look, labels), `ShowName` (which calendar event a show belongs to, and its folder name) and `ShowRecord` (a show's index and its photo limit). `App/` is the phone side: `Camera`, `Listener`, `ShowStore`, `Locator`, `Diary` (reads the chosen calendar), `PhotoAlbum`, `Handover` (sharing and Photos), `Show` (the glue) and the screens. The Xcode project compiles both folders as they are; a new Swift file needs no project edit.

How each algorithm works, which iOS frameworks it uses and what to tune: https://harryf.github.io/comedy_cam/ (source `docs/index.html`). Notes for developing with Claude Code are in `CLAUDE.md`. Claims and evidence are in `ISA.md`.

## Google Drive galleries

The app signs in to Google with an OAuth client ID. It is no password, but it belongs to your Google project, so it is not in this repo.

1. In the Google Cloud console make a project under your Workspace, enable the Google Drive API, and set up the Google Auth Platform with audience Internal.
2. Make a client of type iOS with the bundle id `ch.inyourfacecomedy.comedycam`.
3. Write `GOOGLE_CLIENT_ID = <the client ID>` into `Local.xcconfig` (ignored by git) and run `scripts/install.sh`.
4. On the phone: Settings, Google Drive, Sign in to Google.

`scripts/selftest.sh drive` says whether the build has a client ID and the phone is signed in. `scripts/selftest.sh drive send` puts a made-up show on Drive, changes it, looks at the link as a stranger and moves it to the trash.
