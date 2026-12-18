# Comedy Cam

An iPhone app for IN YOUR FACE Comedy shows, called Crowd Camera until 12 December 2026. It has two modes, chosen on the welcome screen the app opens with. Crowd mode: the phone stands by the stage facing the crowd, hears laughter, shoots a burst per laugh and keeps the photos with the best laughing faces. Comedian mode (0.8.0, first version, untried on a stage): the phone stands upright at the back and faces the stage, follows whoever stands at the marked place, shoots on laughs, act-outs, pulled faces and in between, and keeps the best close and wide pictures of each performer. After the show the photos get a look and are sent to the Mac in one go; a copy into a Photos album is optional. A show can take its name from a calendar event. The photos are for the website's moments and for Meta ads. The Stage Timer link (0.11.0) gives the show's name and who is on stage; it is tested on the Mac and unproven with the tablet. `PLAN.md` (local only) has the wider plan.

The GitHub repo is `harryf/comedy_cam` (renamed 12 December 2026). The folder on the Mac (`crowd_camera`) still carries the old name. The bundle id is `ch.inyourfacecomedy.comedycam` since 16 December 2026 (before: `ch.inyourfacecomedy.crowdcamera`; Apple allows no underscore). The Google sign-in is tied to it, so it must not change again.

Under the icon on the home screen the app is labelled "IYF Cam" (`CFBundleDisplayName`): "Comedy Cam" was cut to "ComedyC…" on Harry's phone, which runs Display Zoom. iOS uses the same label for the app's row in Settings and its folder in the Files app, so hints in the app say "Settings, IYF Cam". Everywhere else the app is Comedy Cam.

Harry has no paid Apple developer account. The app is signed with his free Apple ID and stops opening after 7 days; `scripts/install.sh` renews it.

## Read first

| Need | Where |
|---|---|
| What done means, open claims, decisions and why | `ISA.md` |
| How to use the app at a show | `README.md` |
| How each algorithm works and what to tune | `docs/index.html` (live at https://harryf.github.io/comedy_cam/) |
| How the app looks: colours, type, parts, screen layouts | `DESIGN.md`, code in `App/Shared/Design.swift` |

## Layout

| Path | Holds |
|---|---|
| `Sources/CamCore/Shared/` | Logic every mode uses: `Mode`, the laugh trigger, automatic level, music gate, motion, countdown, show names, the show's index, the look. Compiles for Mac and iPhone. No UIKit, no AVFoundation capture |
| `Sources/CamCore/Crowd/` | Logic of crowd mode: face scoring, burst picking, seats, zoom to the crowd |
| `App/Shared/` | The iPhone side every mode uses: `Show` (the evening), `Director` (what a mode must answer), camera, microphone, storage, Photos, screens |
| `App/Crowd/` | `CrowdDirector`: crowd mode's answers |
| `Sources/CamCore/Comedian/` | Logic of comedian mode: the stage mark and who stands at it, body pose energy, close and wide scores and cuts, telling performers apart by clothing, the per performer allowance |
| `App/Comedian/` | `ComedianDirector` and `StageEye`, which looks at the live picture three times a second |
| `Sources/camlab/` | Mac command line lab that runs CamCore over real recordings and photos |
| `Tests/CamCoreTests/` | Swift Testing tests; `heckle-1128.csv` is real readings from a set |
| `ComedyCam.xcodeproj/` | Hand written project. `App/` and `Sources/CamCore/` are synchronized folders, subfolders included |
| `scripts/` | `test.sh`, `install.sh` |
| `docs/` | The GitHub Pages explainer |
| `lab-out/` | Scratch output of the lab. Ignored by git |

## Commands

```sh
scripts/test.sh                                   # tests (223)
swift run camlab listen <audio> --csv out.csv   # laughs the phone would hear
swift run camlab auto out.csv [--scale 0.6]     # replay the automatic level
swift run camlab replay lab-out/corpus/*.csv --quiet   # automatic level and music gate over many recordings
swift run camlab faces <photo>... --detail      # score photos
swift run camlab look <photo> --out x.jpg       # finish a photo (crop, look, labels)
swift run camlab stage <photo>... [--out dir] [--mark x,y]   # comedian mode: who is found, scores, the two cuts
swift run camlab zoom <looks.jsonl>... [--lens 4]   # comedian mode: how often the zoom would have moved, old rule against new
scripts/pull.sh [show id | --list]                # phone unlocked: copy shows into lab-out/shows (photos, log, readings, small pictures)
swift run camlab room <show folder> [--keep 30] [--out dir]   # crowd mode: what the old and the new rule would keep of a pulled show
swift run camlab wear <photo>...                # comedian mode: how alike the people in the pictures look, pair by pair
swift run camlab blocked <show folder>          # crowd mode: for each kept picture, the part of its cut with an arm or a body in front of it
swift run camlab acts <show folder> [--keep 60] [--each 12]   # crowd mode: the kept photos weeded again, without and with the least for each act
swift run camlab learn lab-out/shows/*          # per show: photos by trigger and their fate, passed over, near misses, score against the verdicts
scripts/install.sh                                # build, sign, install on the plugged in iPhone
scripts/selftest.sh [comedian|crowd] [aim [back]]|crowd] [aim]              # phone unlocked: start a show, stop at 4 s, print stop time, screen stalls and what was written for learning
scripts/selftest.sh crowd turn                    # phone unlocked: in, Start, out, twice; the picture has to be turned the same both times
scripts/selftest.sh crowd auto                    # phone unlocked, 5 minutes: the tablet's evening played in, start to stop. The phone locks at the end; then `crowd auto off` puts the setting back
scripts/selftest.sh room                          # phone unlocked: how long looking at the whole room takes, on its last crowd show
scripts/selftest.sh timer [address]               # phone unlocked: look for the Stage Timer on the WiFi, ask it once, print what came back
scripts/selftest.sh drive show <start of id>       # phone unlocked: send a real show on the phone to its PUBLIC gallery, as a tap would
scripts/selftest.sh drive [send]                  # phone unlocked: signed in to Google? With send: a made-up show to Drive and back to the trash
scripts/selftest.sh probe [cams]                  # phone unlocked: one camera call at a time, or every camera alone; says if the screen is being recorded or mirrored (which blanks the camera on iOS 27)
scripts/icon.sh <logo.png>                        # draw the app icon again from the round logo, 1000 px or more (ImageMagick)
scripts/tour.sh [folder]                          # phone unlocked: a picture of every screen with made-up shows, copied to lab-out/tour

# compile check for iOS without a phone
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project ComedyCam.xcodeproj -target ComedyCam -configuration Debug \
  -sdk iphoneos CODE_SIGNING_ALLOWED=NO SYMROOT="$PWD/build" build
```

## Rules for working here

- Every decision leaves a line. A new trigger, gate or weeding rule logs both what it did and what it passed over (`passed` with a `why`), a new line in the code that can be turned goes into the `settings` log line (`Show.logSettings`, `Director.lines`), and a new thing the user can do to a photo in the review is noted with `store.note`. `Study` in CamCore reads all of it; keep the two in step.
- Learning data (`frames/`, `sound-N.csv`, `looks-N.jsonl`) shows the audience. It lives in the show's folder and in `lab-out/shows` only, never in the repo, an issue, or the page.
- Two modes, one show. `Show` runs the evening and knows nothing about faces or seats; what depends on the subject goes through the mode's `Director` (ready, watch, frame, judge, choose, weed). A new mode gets `Sources/CamCore/<Mode>/` for logic, `App/<Mode>/` for its director, a case in `Directors.make` and `built` in `Mode`. Widen the `Director` protocol when a mode needs a new question answered; do not put `if mode ==` into `Show`.
- A mode that is not built cannot be started (`Mode.ready`) and is not offered on any screen. Both are built now.
- A setting that differs by mode is stored under `Mode.key` (the zoom is). Comedian mode's own settings are `keepEach` and `steadyEvery`.
- Places in the picture are 0 to 1 with the origin top left of the upright picture. The sensor's picture lies on its side; `Turn` goes between the two, and only `Camera` talks to the preview layer. If the yellow frame is not on the person, look there first.
- Put logic in `Sources/CamCore` and test it on the Mac. `App/` should only wire hardware and screens to it. A threshold is changed after a replay in the lab, not by feel.
- `xcode-select` points at the command line tools on Harry's Mac. Set `DEVELOPER_DIR` for anything that needs Xcode (the scripts do). Do not run `sudo xcode-select`.
- Plain `swift test` fails with the command line tools (no test framework on the path). Use `scripts/test.sh`.
- A new Swift file in `App/` or `Sources/CamCore/` needs no project edit. Other project changes mean editing `project.pbxproj` by hand; the two build configurations of the target must stay the same.
- The app compiles `Sources/CamCore` into its own module, so `App/` files never `import CamCore`. The lab and the tests do.
- `String(format:)` with `%@` or `%s` and a Swift `String` crashed the lab twice. Use string interpolation.
- The build must stay free of warnings from our own code.
- Nothing may light up or make a sound during a show: no flash, no audio playback, screen dark.
- Never delete from the Photos library without iOS asking the user. Weeding happens in the app's own show folder.
- A show folder with photos is deleted only after the user confirms. An empty one goes at Stop without asking.
- The Stage Timer is read only: `GET /api/state` and nothing else, no `c=` and no key. Its API is `docs/api.md` in `~/Code/personal/comedy_timer`; rely only on the fields named there. A pairing key (in the tablet's QR code) is never stored, logged or printed: `TimerAddress.parse` keeps host and port only.
- Nothing may wait for the tablet: no call to it on the way through Start, Stop or a burst. `StageTimer` follows it in its own task and the show reads what was last heard.
- Test lineups in the repo carry made-up names.
- Google Drive: scope `drive.file` only. The refresh token lives in the Keychain and is never logged or printed. The client ID sits in `Local.xcconfig` (ignored), not in the repo. A gallery is public, so it is made only on a tap with a confirmation, and nothing is sent while a show runs. Sign out forgets the key on this phone and does not revoke it: revoking would sign out the other phone too.
- The calendar is read only (`App/Shared/Diary.swift`). No code may write, change or delete an event.
- No Team ID, device id or email in the repo. `install.sh` reads the team from Xcode's settings; `Local.xcconfig` (ignored) can override.
- The repo is public. `lab-out/` and audience photos stay out of it.
- When an algorithm or a default changes, change `docs/index.html` in the same commit.
- No face recognition and nothing stored about who a person is. The audience is told apart by seat position inside one show only. Performers may be told apart by any signal (Harry, 12 Dec 2026); today that is clothing colour, inside one show only.
- Ad spend and cost figures from the Meta readouts stay out of this repo and its page. Say which way a result points, not the money.
- Nothing on the main thread may wait for the camera or the microphone (`queue.sync`, `setActive`): Stop has to answer at once.
- Screens take colours, sizes and parts from `App/Shared/Design.swift` and write none of their own. A new one goes into `Brand` and `DESIGN.md` first.
- The show screen is fixed bands (see `DESIGN.md`): nothing may change the place of the three buttons. After a change to a screen run `scripts/tour.sh` and read the pictures.
- No haptics: a buzz shakes the phone and `Steady` reads it as a move.
- No em dashes anywhere. Short sentences, plain words.

## What I can and cannot verify

I can run the tests, the lab, an iOS compile, an install and a launch (`xcrun devicectl`). With the phone unlocked, `scripts/selftest.sh` runs a start and stop on it and prints timings, `scripts/tour.sh` brings back a picture of every screen and state (made-up shows, no live camera picture, no sheets that open on a tap), and `devicectl device copy from --domain-type appDataContainer` reads a show's `log.jsonl`. Beyond the tour's pictures I cannot see the phone's screen, and I cannot hear the room. Anything about screens, permissions, capture, rotation or battery is Harry's to confirm; say so and keep the claim open in `ISA.md`.

## Test material on Harry's Mac

- `~/Jokebox/audio` with `~/Jokebox/jokebox.db` (project `~/Code/personal/jokebox`): his own sets recorded on the phone by the stage. Since October 2025 they are from the iPhone 15 Pro Max: 133 comedy recordings, 33 hours. Read only. To rebuild the lab copy: list `id` and `audio_path` of `sets` where `kind='comedy'` and `date>='2025-10-01'`, run `camlab listen <audio> --csv lab-out/corpus/<id>.csv` on each (about 2.5 minutes with 8 at a time), then `camlab replay`.
- Nobody has marked the true laughs in those recordings. They show how a change behaves, not how right it is.
- Ad results: `bun script/meta-insights.ts --days 90` in `~/Code/personal/inyourfacecomedy` (read only) writes `script/meta-out/insights-<date>.json`; ad pictures are in `meta-ads/creative/bank/<set>/<id>-post.png`, their photos named in `meta-ads/bank/*.yml`.

## State on 18 December 2026

Version 0.15.0 follows the Comedy Brew of 17 Dec (small room at ROBIN's, 15 Pro Max on the crowd, 18 Pro at the bar on the stage, both run by hand; pulled to `lab-out/shows`). Tested on the Mac and replayed on that show; not seen at a show.

- **Guests taken for performers.** 78 of 126 stage photos were taken outside a set, 47 of them before the show and in the break. `Offstage.holds` (Lineup.swift) and `Director.held`: comedian mode takes nothing on the tablet's start and break cards, unless somebody known stands there, a laugh asks for the photo, or the room is lively (`Offstage.lively`, 3 laughs in 120 s: a late or missing press on the tablet must not cost a set). The reason `no_show` goes into `passed` lines.
- **The host.** `Encore` keeps the host's clothes from their own set and names them between sets and after the end card; on tonight's end card nobody is numbered (`ComedianDirector.sawSet`: last night's card does not count). Host line `Encore.hostSame` 0.8. Made-up clothes only.
- **The autopilot listens.** `Autopilot.next(laughed:)`: no pause and no stop while the room laughs (90 and 150 s of quiet, 5 and 20 minutes at most). `Show.lastLaugh`. An owed stop survives a reset or a lost tablet; `putOff` is logged.
- **Pointing.** The performers stood at 0.6 across, so the zoom stayed near 2x. `AimCheck` (Stage.swift), `Sight.aim`, `Show.aimWord` and `middleLine`: a line down the picture and words on the aim screen.
- **Crowd.** `Blockage` (an arm or body reaching in, by lost detail against the usual picture), `Room.alone` (one face alone needs 0.4), `Budget.each` (12 photos an act before a louder set may push them out).
- When judging crowd photos by eye, cut them by `frame` in show.json first. The files are the whole photo; the gallery shows the cut. On 18 Dec the uncut files made it look as if the front row led every picture; 117 of 150 cuts were of the rows behind.

- A second look (Max) on the diff found the hold without a way out, the lost stop, last night's end card and the dimmed lights reading as an arm. All fixed before the commit, with tests.
- 0.15.1: the screen froze 9 s right after Stop in most self-test runs, in 0.14.0 too. `CameraPreview.updateUIView` set the preview connection's `isEnabled` on the main thread while the session was stopping; that call waits for the session. Now `Camera.showPreview` does it on the session queue. Rule: nothing on the main thread may set a property of the capture session, its connections or its preview layer's connection. To see what a stalled main thread is doing: send it a signal from the watchdog thread and print `backtrace` (done by hand in SelfTest, not kept).

Open: `ISA.md` C189, C191, C194, C196.

## State on 17 December 2026

Version 0.14.0 follows PROMESSI SPASSI (16 Dec, about 90 people, both phones on the crowd) and three findings of Harry's. On both phones, not seen at a show.

- **The picture lay on its side after the first Start.** `PreviewView` turned the layer once, before the layer had a connection, and never again. Reproduced with `selftest.sh crowd turn` (90 the first time, 0 the second), now 0 both times. `turn()` may be called any time and runs again when the session starts and when the layout changes.
- **The picture before Start.** `aim()` now serves both modes and runs by itself while the show screen is idle (`ShowView.wantsPicture`). Sideways, picture left and controls right.
- **Auto mode.** `Autopilot` (CamCore, pure, tested) turns the tablet's `screen` into start, pause, resume, stop; `Show.steer` asks it once a second, `Show.press` is for hands. It only reads the tablet. Log kind `auto`. Run through on both phones with the screens played in, not with the tablet. Nobody laughed after the break and end cards at the first two shows, hence 60 and 120 s.
- **All round the room.** `Room` and `FaceScorer.everywhere` (crowd); `PhotoRecord.part` and `Budget` give each half its own allowance. A crowd photo now has a `frame`.

Open: `ISA.md` C180 to C187. Not explained: why the 18 Pro lost the tablet after the break on 16 Dec.

## State on 16 December 2026

Version 0.13.1 puts Galleries (`ShowsView`, with links of shows gone from the phone) and the settings on the welcome screen. The two galleries of 15 Dec were sent by the app itself with `selftest.sh drive show` (150 photos in 173 s, 110 in 115 s). Never send a show from a home test to a public gallery: place and coordinates go into the photos.

Version 0.13.0 adds public galleries on Google Drive: `Sources/CamCore/Shared/DriveCopy.swift` (`DriveCopy` in show.json, `DrivePlan`, `DriveCall` builds and reads every call without a network), `App/Shared/GoogleAccount.swift` (sign-in), `App/Shared/Gallery.swift` (sending, `GalleryPanel`, `GallerySettings`). Tested on the Mac and seen in tour pictures. Google accepts the client ID and its redirect. Proven on both phones on 16 Dec with `selftest.sh drive send` (made-up photos): upload, update, public link, closing it. Open: a real show, and the link by WhatsApp (`ISA.md` C179).

Version 0.12.0 follows the first real show (15 Dec 2026, 15 Pro Max on the crowd, 18 Pro on the stage; pulled to `lab-out/shows`). New: `StageZoom` (remembers 15 s, close-up visits to the long lens once the wide pictures are safe), `Encore` in `Lineup.swift` (the name stays after END SET while the clothes match a fixed memory of the set; others are `Act.between`), `Show.tellDirector` once a second (a set's end can lie a few ms ahead of the answer that brings it, so an answer alone is not enough), `Look.usual(for:)` (comedian 35%), a looser close cut, bursts timed from the ask, a short knock over in 0.6 s, the second photo of a laugh worth half when weeding. Replayed on that show on the Mac; not seen with people (`ISA.md` C172 to C175). The timer link is proven: both phones found the tablet and named the acts.

## State on 12 December 2026

### The Stage Timer link (0.11.0, 12 Dec)

Harry: the timer is a better source of truth than the calendar, for the show's name and for who is on stage. Built: `Sources/CamCore/Shared/Lineup.swift` (`TimerAnswer` read leniently by hand, `Onstage.who` and `fill`, `Act` with `tag` and `key`, `TimerAddress`), `App/Shared/StageTimer.swift` (`StageTimer` follows the tablet with the long poll; `Finder` finds it by Bonjour and resolves to IPv4; `CodeScanner` reads the drawer's QR code), `Support/Info.plist` (merged into the generated one: `NSBonjourServices`, the local network text, `NSAllowsLocalNetworking`). `Show` takes the timer's show name at Start (`ShowStore.begin(named:)`), stamps every kept photo with `act`, hands `Director.onStage` to the mode, logs `timer` lines on a change, and fills names from the log at Stop and when the link comes back (`nameLate`, shows of the last 36 hours). In comedian mode the timer's performer replaces the clothing number for naming, the allowance and the weeding (`Billing` by key, `Roster.person`); clothing still gates the cues. The setting is off until switched on under the gear, so the local network prompt comes at a chosen moment.

Proven: 156 tests on the Mac; on the 15 Pro Max `selftest.sh timer 192.168.8.1:80` got an HTTP answer from a local address (so the transport rule and the permission hold), and the usual self-tests pass. Not proven, because the tablet was not on the network (no Bonjour advert seen from the Mac either, which is also the timer's open C81): finding it, following it, names during a show, the QR scan, the settings rows (`ISA.md` C152 to C157). Known gaps: when the link drops mid set, comedian mode falls back to a clothing number for that stretch, so the performer can end up with more than their allowance until the weeding sees the names; two bodies on stage are still one; the crowd photos' file names do not carry the name (keywords and caption do).

### The 18 Pro's black camera (12 Dec): screen sharing from Xcode's Device Hub

On 12 December the 18 Pro's live picture went black in Aim, then in crowd mode, then in Apple's Camera, until a restart. The cause was not the app. Xcode's Device Hub on the Mac was sharing the phone's screen, and iOS 27 on that phone hands every camera client blank pictures while the screen is recorded or mirrored. Harry stopped the sharing in Device Hub at 16:45 and the picture came back ("that was the problem it seems"). Measured at 16:50 with the sharing off: `probe cams` says not recorded and all seven cameras are live. Ten minutes of real use is still Harry's to see (`ISA.md` C151).

How it was found, for next time:

- `scripts/selftest.sh probe` (`App/Shared/Probe.swift`): a bare session, then one camera call at a time, with the frames read after each. It was FLAT from the first frame on a freshly restarted phone, so no setting of ours was involved.
- `scripts/selftest.sh probe cams`: every camera alone. All seven, front included, were FLAT on the 18 Pro and live on the 15 Pro Max. The first line prints `screen being recorded or mirrored` (`UIScreen.isCaptured`): true on the 18 Pro, false on the 15.
- The signature: every pixel one constant value (16 or 30) with no noise, while the exposure meter still reads a normally lit room, and no interruption or error from the session. A covered lens or a dead sensor reads "far too dark".

Cleared by this: the iOS 27 exposure signals, the zoom to 8x, the shutter sound setting, the welcome screen, the self-test exits. That iOS 27 blanks the camera during screen capture is inferred from these readings; nothing written about it was found. Not explained: why Apple's Camera went black only after our app had run.

Rules from it: before blaming the camera, run `probe cams` and read the first line. Do not watch a phone through Device Hub (or any mirroring or screen recording) while testing the camera. A measurement with spread 0.0 is blanking, not darkness.

The app is also on Harry's iPhone 18 Pro since 12 December 2026 (same build, 0.9.5). With both phones plugged in, `install.sh`, `selftest.sh`, `pull.sh` and `tour.sh` take the first iPhone that `devicectl` lists, which was the 18 Pro: set `DEVICE=<id>` to choose. The self-test prints a `gear` report (`Camera.gear`): lenses, zoom steps, photo sizes, aperture, exposure signals, what the photo output has switched on. Read on both phones 12 Dec: the 18 Pro has its long lens at 4x (15 Pro Max: 5x), 48 megapixel sensors behind all three lenses (15: main lens only), a main lens aperture from f/1.48 to f/4 that the system moves by itself (iOS 27 API in `AVCaptureDevice.h`), five exposure signals all on by default, and a balanced photo in about 0.25 s (15: 0.4 to 0.8 s). Version 0.9.6 makes the app read the phone and hard code no model: `Lenses` (CamCore, tested) is filled by `Camera.lenses` from the lens switch-overs and `secondaryNativeResolutionZoomFactors`, and gives the zoom menu and comedian mode's longest zoom (15 Pro Max: 0.5, 1, 2, 5; 18 Pro: 0.5, 1, 2, 4, 8, both read on the phones). On iOS 27 with exposure signals on offer, `Camera.tune` keeps only motion and flicker (seen set on the 18 Pro). `Camera.kit` puts stops, reach, aperture and signals into the settings line. `scripts/selftest.sh comedian sharp` shoots at the last two stops and at twice the reach into `Documents/sharp` on the phone; the one run so far was in the dark (black photos), so whether 8x on the 18 Pro is truly sharper than 4x enlarged is not shown (`ISA.md` C141).

Version 0.10.0 follows Harry's findings that the app always opened on its side and that comedian mode sometimes showed sideways. New: `WelcomeView` and `RootView` (`App/Shared/WelcomeView.swift`), upright only, shown at every start (`Show.chosen` is not kept); a tap on a `ModeDoor` calls `Show.enter` and the show screen turns the mode's way: crowd `.landscape`, comedian `.portrait` (was all but upside down, which let it lie on its side). The mode cards are gone from the show screen; the back arrow (`Show.leave`, idle only) leads to the welcome screen. The self-test skips the welcome screen. Tour pictures read (welcome, crowd idle, comedian idle and marked); turning by hand and the launch itself unseen (`ISA.md` C149, C150).

Version 0.9.9: Harry heard shutter sounds on the 18 Pro. The app never asked for silence; it relied on the phone being on silent. `Camera.shoot` now sets `isShutterSoundSuppressionEnabled` when the output supports it (iOS 18 and later; both phones report true in the self-test's `gear` lines, and `shutter_sound_off` is in the settings line). Not heard by anyone yet (`ISA.md` C148).

Version 0.9.8 adds Harry's hint: nobody on stage for a moment, then somebody, is often a new comedian (not always: people step off and back). `Acts.pause` (1.5 s) and `Acts.fresh`: after such a gap the first window alone decides, the current person must match at `same` to keep the number, else it is somebody else at once; `rebase` does not adopt a fresh newcomer's clothes. `fresh` is in the looks log. Tested on the Mac with made-up colours only (`ISA.md` C147). Two bodies at the mark at once (a handshake) is not used as a hint yet: `StageEye` reports one body.

Version 0.9.7 follows the sixth home test, the first on the 18 Pro (42 s, Harry then his son, both in dark tops; the son got no photo and no number). Two causes, both read from the pulled show: the chest colours of the two matched at 0.9 so no second act was counted, and the in-between photo (every 20 s) fell outside the son's 15 s. New: `Wear` reads head, chest and thighs, laid on the pose's joints (`Wear.places`), with `Acts.other` 0.78, `same` 0.82 and `glance` 0.6 for the cues' single look (set with the new `camlab wear <frames>`, which prints every pair's likeness; Vision's feature print was tried there and separated worse). `Roster.least` (3 of each cut): a first photo 3 s after a performer is known, then every `Roster.eager` 7 s while short, kept even under the floor, for at most `eagerFor` 150 s. Tested on the Mac and on eight frames only; not seen with people (`ISA.md` C144, C145).

Version 0.9.5 follows the fifth home test (32 s; the face cue caught an arm thrown out, but no close cut was kept and the gesture cue slept). Replayed on the 61 stored frames of the home tests (`camlab stage lab-out/shows/*/frames/*.jpg`, which now prints the pose's parts and joints): `StageShot.faceSeen` stretches Apple's face quality (0.05 to 0.45; it never passed 0.28 on those frames) and is mild on a half turned face (Vision's yaw comes in 45 degree steps), an arm is all the way out at 0.85 torsos, `GestureCue` fires at 0.45 (ordinary frames stayed under 0.25). Burst lines carry `camera_ms` beside `took_ms`: the fifth test's gaps were 0.6 to 0.75 s where 0.4 was expected and the log could not say why. Not seen with a person: `ISA.md` C137, C138.

Version 0.9.4 follows Harry's finding that Aim then Start "went back" to the first screen. `scripts/selftest.sh comedian aim` (new: aims, taps Start with the usual count, prints the phase every half second) showed it: after the count the phase fell back to idle for up to a second while camera and microphone opened, so the first screen with a live Start button showed. New: `Phase.opening` ("Starting", buttons wait, Stop ignored) between the count and the show, also on Resume; after aiming the camera stays on under the count. Seen in the self-test's phases, not on the screen (`ISA.md` C135).

Version 0.9.3 follows the fourth home test (24 s; the face cue fired on a raised fist and an open mouth and kept the right frames; a burst still took 0.8 s a photo at 12 megapixels; the zoom did not step out in time when Harry walked to the edge). New: `Camera.shoot(quick:)` and `Director.quickBursts` (comedian bursts ask for `.speed`), the zoom steps out on the last second of looks and during a burst. The self-test now times photos both ways: on the phone in daylight balanced 400 to 800 ms, quick about 100 ms. Crowd mode stays on balanced, so its bursts are about one photo a second, not three; whether quick photos are good enough in a dark room is not known. Not seen with a person: `ISA.md` C132, C128 to C130.

Version 0.9.2 follows the third home test (93 s, Harry then his daughter; two people got two numbers, but Harry stood half outside the picture, both new cues misfired at the hand-over, and the photos stayed 12 megapixels). New: `StageFraming.zoom(now:boxes:most:)` keeps the whole body in the picture (the phone cannot turn; 8% free at the sides and over the head, a step out when cut off), `Acts.looksLike` gates the act-out and face cues on the body in that look wearing the act's clothes, a burst in doubt waits up to 4 s for its number, closing eyes is no expression and halves a calm close cut. 24 megapixels is off again: the SDK header says it is only delivered through deferred photo delivery (Photos library), no use here. So close cuts are sharp only from 5x on (the long lens). Tested on the Mac (135 tests) and replayed on the third test's boxes; `ISA.md` C127 to C130 open.

Version 0.9.1 follows Harry's second home test (32 s; the gesture shot worked, the close cut was soft, one person was counted as three acts) and his wish for animated faces in the close cuts. New: `Mien`, `Neutral` and `FaceCue` in `Sources/CamCore/Comedian/Mien.swift` (the face measured against the performer's own rest; a fourth cue, `face`; the close score uses it), `Acts.patience` and `Acts.rebase` (3 s of doubt before a new person; clothes learned again after a zoom move), `Stage.tooNear` (somebody walking up to the phone is not the act), photos up to 6,000 px wide in comedian mode (`Director.photoWidth`, the log's `photo_size` line says what the camera offered), and `took_ms` in burst lines. The 5x lens for close shots was considered and not built (see `ISA.md`, Decisions). The name `Expression` clashes with Foundation, hence `Mien`. Tested on the Mac only (131 tests); `ISA.md` C123 to C126 are open. Every number in `Mien` is a first guess from about twenty faces.

Version 0.9.0 adds the learning data (Harry: both modes rest on guesses, the app must record enough to learn from). A show keeps `settings` and `passed` lines, ids and scores of kept and weeded photos, every sound reading (`sound-N.csv`, lab format), every look at the stage (`looks-N.jsonl`), a small copy of every burst shot and a picture of the room every 5 s (`frames/`), and the review's verdicts (heart, delete, share). `scripts/pull.sh` and `camlab learn` read it; "Send learning data" zips it for AirDrop. Self-test on the phone in both modes: settings line, sound readings, looks and a room picture were written. Not seen: burst copies on the phone, the heart, the two menu items, the zip (`ISA.md` C107 to C112). Battery cost of the video frames in crowd mode is not measured. No 0.9.0 show with photos exists yet, so `camlab learn` has only read a made-up one and three old ones.

Version 0.8.1 follows Harry's first home test (30 s, one photo, upright and framed right): a performer's number comes with their first kept photo (`Billing`; his only photo was named comedian-02), clothing is not read for 1.5 s after the zoom moves, the floor is 0.08 so a calm standing shot keeps its wide cut too, and the burst log carries `act` and `acts`. Why a second act was counted in that test is not known. His test show is in `lab-out/phone/`.

Version 0.8.0 adds comedian mode, first version, and the choice of mode on the first screen. Harry will try it at home in daylight first, on the 15 Pro Max; the 18 Pro comes later. Logic tested on the Mac (113 tests), `camlab stage` run on frames of his 28 Nov set (finds him, not the front row), tour pictures read, self-test on the phone in both modes (three looks a second, Stop in 12 ms). Nothing of it has been seen with a person in front of the phone: `ISA.md` C101 to C106. Known gaps: no look back before a laugh, no act-out strips, no timer names, the wide cut and the close cut share one photo so a close cut from far away is soft, and the stage mark is forgotten when the phone is moved to a new place.

Version 0.7.0 is the rename to Comedy Cam and the split into modes, with no change to what crowd mode does: module `CamCore`, lab `camlab`, project `ComedyCam.xcodeproj`, files sorted into `Shared` and `Crowd`, `Mode` and `Director` new, a show's `show.json` carries its mode (old shows read as crowd), photo keyword and caption come from the mode. New icon: the whole icon is a camera face with a flash, a viewfinder and the logo as the lens under glass. Self-test on the phone passed (Stop in 9 ms); the tour's pictures were read. Not seen: the icon on the home screen, Harry's verdict on it (`ISA.md` C91).

Version 0.6.0 is a new look on the same workings (`App/Shared/Design.swift`, `DESIGN.md`): show screen in fixed bands so the count no longer pushes the buttons off the screen (Harry's finding), status pill with a colour per state, shows as cards that say where the photos are, one show with the photos first and Select for sharing or deleting several, one photo as a swipe-through pager, two columns when the phone is on its side. `App/Shared/Tour.swift` and `scripts/tour.sh` take the pictures; before and after were read. Harry's phone runs with Display Zoom, so the screen is 812 by 375 points, not 932 by 430. Not seen: anything that opens on a tap (Select, the look sheet, the pager's swipe and delete), `ISA.md` C83 to C86.

Version 0.5.0 adds motion sensing (Core Motion, no compass; `Steady`, `Level`, `Position` in `Steady.swift`, `App/Shared/Mover.swift`): the show begins once the phone has stood still for 3 s after Start or Resume (the countdown is the longest wait), photos wait while the phone is moved, a new angle gets seats and framing learned again and a new position number on its photos, and a crooked phone's photos are straightened by the look. The self-test on the phone showed the sensors answering without a permission prompt. Every line in `Steady` is a first guess; the show log has `moved`, `settled`, `new_place` and the shaking in each `health` note. Not seen: `ISA.md` C71 to C75.

Version 0.4.1 adds a countdown after Start and Resume (10 s, 0 to 60 under the gear; `Countdown`; Stop calls it off) and learns the room, the seats and the framing again after a pause, in case the phone was moved. Not seen on the phone's screen: `ISA.md` C65 to C68. The self-test skips the countdown (`start(wait: 0)`).

Version 0.4.0 adds show names from a calendar chosen in Settings (`ShowName`, `Diary`), carrying on in the same folder on a second Start, sharing without Photos (the copy to Photos is off by default), a delete after sharing, and no folder for a show without photos. None of that has been seen on the phone's screen: `ISA.md` C60 to C63 are open.

Before it, version 0.3.1 on Harry's iPhone 15 Pro Max: 0.3.0 (music gate, group score, seats) plus his first findings on the phone (show screen sideways only, live battery icon, Stop that never waits on the camera or microphone, no review for an empty show). The self-test passed on 11 Dec (Stop in 13 ms, longest screen stall 208 ms); `ISA.md` C51 to C53 are open, with C25 to C35, C47 and C48. Version 0.1.0 (fixed level, direct save to Photos) worked in a living room test. No real show has been shot.

After the first show, tune from the show's folder in the Files app (On My iPhone, IYF Cam): `log.jsonl` has every laugh, burst score, light and battery reading; `room-N.m4a` is the room sound and can be fed to `camlab listen`.
