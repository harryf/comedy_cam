---
phase: climbing
progress: 111/198
task: iPhone app photographing comedy shows: the laughing audience (built), the comedian (next)
slug: crowd-camera
project: crowd-camera
started: 2026-12-11T11:45:00+01:00
updated: 2026-12-18T10:20:00+01:00
iteration: 11
---

## Problem

The ads that work are a real laughing face from the room with the crowd behind it (meta-ads bank, rule of 26 Sep 2026). Such photos exist only when somebody happens to shoot at the right second. Most laughs go unrecorded.

## Vision

Harry stands the phone by the stage, taps Start show and forgets it. After the show the album "Comedy Cam" holds a few dozen sharp photos of people mid-laugh, and some are good enough for the website's moments and the next ad set.

## Out of Scope

Choosing, cropping or captioning photos for ads (the bank tools do that). Importing into the site gallery (`build-gallery-data.rb import` takes a folder). Video. An App Store release. Deleting a guest's photo on request is done by hand in Photos.

## Principles

- Sound says when, faces say which: the microphone times the burst, the faces pick the keepers.
- The logic runs on the Mac too, so thresholds are set on real recordings, not at a show.
- The phone must not disturb the room: no light, no click.

## Constraints

- No paid Apple developer account: free Apple ID signing, 7 day expiry.
- iPhone 15 Pro, fixed by the stage, on battery for a whole show.
- Kept photos go to a Photos album.
- Swift for the app (no other way to the camera); no Python.

## Goal

"I want to build an app for my iPhone (15 Pro) for comedy shows which would watch the audience and take photos automatically when the audience is laughing, that can be used as moments on the IN YOUR FACE Comedy website and also for meta ad campaigns." Done is: the app runs a whole show on Harry's phone and leaves laughing audience photos in the album.

Round 6 (11 Dec, evening), Harry: "If a show folder is created but contains no images and we stop, we can delete it again (to avoid mess in the folder)." "in settings a can select a calendar to use and if the time range is about right, the folder for the show gets the name of the show and the time it starts. If I start and stop recording multiple times in the time range, it should append to the existing folder). Otherwise - if nothing matches the calendar - it reverts to a sensible default naming (basically what it has now)." Slack: "1 hour before and up to 2 hours after the show (if there are no other shows around the same time)"; title: "stripping any emojis and anything between square brackets including the brackets". "I want it to be possible to share via Airdrop and otherwise without necessarily save the photos to the photo app on my phone". "Once we've done the post processing of the images and airdropped them, it could be I want to delete the folder in the app and all the photos on the phone".

Round 11 (18 Dec, after the Comedy Brew of 17 Dec in the small room at ROBIN's), Harry: "have a look at the pictures and see what you can learn from them with which we might adjust the app", then, on six proposed changes: "OK great let's make those changes".

## Claims

- [x] C168: Replayed on the first real show, the zoom moves less than half as often and takes back under a tenth of its moves within 5 s (703 and 281 before). Probe: `camlab zoom looks-*.jsonl --lens 4`: 273 and 25.
- [x] C169: The host is not named after the act who has just left. Probe: `Encore` replayed on the first show's room pictures against the 37 unnamed photos, checked by eye: 16 named, 15 right.
- [x] C170: Stage photos start with Club at 35% and the close cut holds the hair. Probe: one close cut of each of nine people from the first show, seen.
- [x] C171: A short knock holds photos back for under a second, a real move for two (tests).
- [ ] C172: At a show the picture is calm: no zoom going in and out while the comedian stands still. Probe: Harry's eyes, and the `zoom` lines of the pulled log.
- [ ] C173: Close-up visits on the long lens give sharper close cuts and end when the head leaves the picture. Probe: pulled show, photos with zoom 4 (18 Pro).
- [ ] C174: A comedian who stays after END SET keeps the name; the host is filed under between-sets. Probe: pulled show, `photos_for` in the `timer` lines.
- [ ] C175: Crowd bursts run at about 0.6 s a photo, not 0.9. Probe: `took_ms` of the next crowd show.
- [x] C176: The plan for a gallery adds, changes and drops the right photos, and leaves out what was taken out in Drive (tests).
- [x] C177: A show goes to Drive into a folder of its own, and a second send adds no copies. Probe: `scripts/selftest.sh drive send` on a signed in phone.
- [x] C178: The link opens for somebody who is not signed in, and no longer after it was closed. Probe: the same self-test, and the link in a browser.
- [ ] C179: The link can be sent by WhatsApp from the app. Probe: Harry's hand.
- [x] C180: The live picture stands right the first time crowd mode runs. Probe: `selftest.sh crowd turn`, the same angle in both rounds, on both phones.
- [ ] C181: Before Start the whole picture is seen with nothing on it. Probe: Harry's eyes (the tour cannot show a live picture).
- [x] C182: The autopilot starts, pauses, resumes and stops by the tablet's screens, holds a button pressed by hand, and records when the tablet is gone (tests, and `selftest.sh crowd auto` on both phones).
- [ ] C183: The same at a real show with the real tablet. Probe: `auto` lines of the pulled log.
- [ ] C184: After an automatic end the phone locks and the photos are there. Probe: the next show.
- [x] C185: On last night's photos the new choice shows more of the room than the old one. Probe: `camlab room`, the contact sheets looked at.
- [ ] C186: The same at a show, where whole bursts are judged. Probe: the pulled show, and `judge_ms` in the burst lines.
- [ ] C187: Each half keeps its own 150. Probe: the pulled show, `part` of the photos.
- [x] C188: With the tablet on its start or break card, comedian mode takes no photo unless somebody known stands there; without a live link nothing is held; a laugh, or 3 laughs in 2 minutes, open the stage against the card. Probe: `NoShowTests`, with the laugh times of both cards of 17 Dec; `Show.tellDirector` passes no screen without a live link (read).
- [ ] C189: At a show no stage photo is kept from before the first set or from the break crowd. Probe: the pulled show, kept photos by the tablet's screen, and `passed` lines with `no_show`.
- [x] C190: The host between sets and after the end card gets the host's name, a stranger does not, and on the end card nobody is numbered. Probe: `HostTests` (made-up clothes).
- [ ] C191: The same at a show, right by eye. Probe: the pulled show, photos named for the host outside the host's sets.
- [x] C192: The autopilot neither pauses nor stops while the room laughs, and does both in the end. Probe: `StillLaughingTests`, on the laugh times of 17 Dec: stop 150 s after the last laugh, where the old rule stopped ten minutes early.
- [x] C193: The aim check says which way to turn the phone and how far the zoom reaches, the same at any zoom. Probe: `AimTests`, with the body as it stood on 17 Dec.
- [ ] C194: On the aim screen the line stands in the middle of the live picture and the words are right. Probe: Harry's eyes (the tour shows the words, read 18 Dec, but no live picture and no line).
- [x] C195: An arm or a body reaching into the picture is found and people moving in their seats are not. Probe: `BlockageTests`; `camlab blocked` on the show of 17 Dec, 19 of 150 marked (20 after the lighting fix), the 32 highest read on a contact sheet.
- [ ] C196: At a show fewer kept crowd photos have something in the way. Probe: the pulled show, `blocked` in the burst lines, a contact sheet of the cuts.
- [x] C197: One face alone needs 0.4, and every act keeps 12 crowd photos before a louder set may push them out. Probe: `BlockageTests.oneFaceAloneHasToBeAGoodOne`, `EachActTests`, `camlab acts` on the show of 17 Dec.
- [x] C198: Stop does not freeze the screen. Cause found 18 Dec by a stack of the stalled thread: `CameraPreview.updateUIView` set `connection.isEnabled` on the main thread while the session was stopping. Fixed in 0.15.1 (`Camera.showPreview`, on the session queue): 12 of 12 comedian runs on both phones without a stall, camera stopped in about 0.2 s. Before: Found 18 Dec with `selftest.sh comedian` on the 15 Pro Max (later also on the 18 Pro): the screen's thread stalls for 9 s right after Stop in 4 of 5 runs of 0.14.0 and 5 of 7 of 0.15.0 (tablet not on the network). Cause not found. Probe: the same self-test, ten runs, no stall over 0.5 s.
- [x] A8: Anti: a lost tablet never keeps the stage phone from taking photos. Probe: `NoShowTests`, screen nil holds nothing.

- [x] C1: Apple's sound classifier offers laughter, applause and cheering classes on this OS.
- [x] C2: On a real set recording with the comedian on the PA, the listener finds laughs where Harry's own notes put them and none in a stretch he marked as setup.
- [x] C3: `LaughTrigger` needs two loud readings, ends on quiet, cuts long roars, rests between laughs (tests).
- [x] C4: `FaceScorer` finds faces in real room photos and gives the visibly laughing face the highest worth (two photos checked by eye).
- [x] C5: `BurstPicker` keeps the best N above a floor (tests).
- [x] C6: `scripts/test.sh` passes.
- [x] C7: The app compiles for iOS 17 with no warnings from its own code.
- [x] C8: The built app's Info.plist carries camera, microphone and photo library texts and file sharing.
- [x] A1: Anti: no photo flash and no code path that plays a sound.
- [x] C9: `scripts/install.sh` puts the app on Harry's phone with his free Apple ID.
- [x] C10: On the phone, Start show asks for camera, microphone and Photos once and shows the live picture (after: C9).
- [x] C11: A laugh in the room makes a burst and keeps photos (Harry, 11 Dec: "it works").
- [ ] C12: Photos come out upright in portrait and in landscape (after: C10).
- [ ] C13: With the ring switch on silent no shutter sound is heard (after: C10).
- [ ] C14: The phone lasts a full show (about 2.5 h) on battery; `log.jsonl` shows the drain (after: C11).
- [ ] C15: The show folder with `log.jsonl` and `room.m4a` is visible in the Files app (after: C11).
- [ ] Antecedent C16: After a real show at least five kept photos show a face mid-laugh, sharp, with the crowd behind, that Harry would put in the bank (after: C11).
- [x] C17: The app has an icon made from the IN YOUR FACE logo.
- [x] C18: `AutoLevel` holds the start line while warming up, lowers it in a quiet room, raises it in a loud one, inside its limits (tests).
- [x] C19: On the real recording played 40% quieter the fixed line finds 16 laughs and the learned line 70.
- [x] C20: `Framing` zooms in on a crowd in the middle and stays wide when faces reach the edges (tests).
- [x] C21: `Budget` drops the weakest photos past the limit and never one taken by hand (tests).
- [x] C22: The look crops in on small laughing faces, leaves big ones whole, and does not blow out a bright scene (four gallery photos seen before and after).
- [x] C23: An exported photo carries keywords, a caption and the place, readable by macOS (mdls).
- [x] C24: Version 0.2.0 compiles with no warnings from its own code and is installed on the phone.
- [ ] C25: The main screen shows three buttons, Start, Pause and Stop; settings and shows sit behind two icons (after: C24).
- [ ] C26: Start zooms to fit the crowd within about 12 seconds (after: C24).
- [ ] C27: Pause stops camera and microphone; Resume brings both back and frames again (after: C24).
- [ ] C28: The first Start asks for the location and the show gets a place (after: C24).
- [ ] C29: Stop opens the review with the photos, and a look change shows on the grid (after: C24).
- [ ] C30: Save to Photos makes the folder "Comedy Cam" with an album per show; photos there show date and place (after: C29).
- [ ] C31: Saving a show again replaces the earlier copies after one confirmation (after: C30).
- [ ] C32: AirDrop all sends every finished photo to the MacBook (after: C29).
- [ ] C33: A photo's own look overrides the show's (after: C29).
- [ ] C34: A show past its limit holds exactly the limit (after: C24).
- [ ] Antecedent C35: Photos finished with Club read as a night at a comedy club to Harry, not as a photo shoot (after: C29).
- [x] A2: Anti: nothing is deleted from the Photos library without iOS asking Harry first.
- [x] C36: `CLAUDE.md` tells a new session the layout, commands, rules and state.
- [x] C37: The repo is public at github.com/harryf/comedy_cam with main pushed.
- [x] C38: https://harryf.github.io/comedy_cam/ explains the app and each algorithm, names the iOS frameworks, says what to tune, and every code link resolves.
- [x] C39: The lab replays the listener (automatic line, music gate) over Harry's phone recordings since October 2025 and reports laughs per recording. Probe: `camlab replay lab-out/corpus/*.csv`.
- [x] C40: No laugh starts during walk-on or break music, nor after it until somebody talks. Probe: replay over the recordings, test `realWalkOnMusicIsHeldBackAndTheSetIsNot`.
- [x] C41: The music gate costs under 1% of the laughs outside music. Probe: replay, held back after the first two minutes.
- [x] C42: Glass clinks and door slams set the camera off no more often than chance. Probe: label counts over the recordings.
- [x] C43: The photo score prefers two or more people laughing together with the room behind them over one face alone. Probe: tests `GroupScoreTests`; `camlab faces` on ad pictures.
- [x] C44: Faces in the same spot get the same seat number across photos and across a change of zoom; neighbours do not. Probe: tests `SeatsTests`.
- [x] C45: Each further photo starring the same seats counts for less when picking from a burst and when weeding to the limit. Probe: tests `VarietyTests`.
- [x] C46: Version 0.3.0 compiles for the iPhone with no warnings from our code. Probe: xcodebuild.
- [ ] C47: At a real show the screen says "Music, waiting" during walk-on and break music, and photos start again when the host talks. Probe: Harry's eyes; `music` lines in log.jsonl.
- [ ] C48: At a real show seat numbers follow the same people, and the kept photos are not mostly of one table. Probe: `stars` in the burst log against the photos; Harry's eyes (after: C47).
- [x] C49: Version 0.3.0 is on Harry's phone. Probe: `devicectl device info apps`.
- [x] C50: Stop answers at once, also in the first 12 seconds ("Finding the crowd"): the screen never stands still for more than half a second. Probe: `scripts/selftest.sh` on the unlocked phone; Harry's hands.
- [ ] C51: The show screen turns sideways only; Settings, Shows and the review turn both ways, and the show screen comes back sideways when they close. Probe: Harry's eyes.
- [ ] C52: The battery icon follows the charge (five steps, a bolt while charging). Probe: Harry's eyes.
- [ ] C53: A show stopped with no photos opens no review, says "Stopped. No photos this time." and, under a minute, leaves no folder. Probe: Harry's eyes; folder list by devicectl.
- [x] C54: Kept photos are on disk before the show goes on: each is written to the show folder and show.json is saved after it, and the store lists every folder with a show.json at launch. Probe: read of `Show.keep`, `ShowStore.reload`.
- [x] C55: Version 0.3.1 compiles with no warnings from our code and is on the phone. Probe: xcodebuild; install.
- [x] A3: Anti: no face recognition; nothing about who a person is leaves a show's folder, and inside it only seat numbers.
- [x] C56: A show stopped with no photos in its folder leaves no folder, however long it ran. Probe: read of `Show.stop`; `scripts/selftest.sh` and the folder list.
- [x] C57: A calendar event title loses emojis and anything in square brackets, brackets included, and stray separators left at the ends. Probe: `ShowNameTests`.
- [x] C58: An event matches from 1 hour before its start to 2 hours after its end; a show that is running beats one about to start, which beats one that is over. Probe: `ShowNameTests`.
- [x] C59: A matched show's folder is named by the event's start and cleaned title; with no match, or an empty title, the name is the date and time as before. Probe: `ShowNameTests`.
- [ ] C60: Starting again inside the same event's range adds to the same folder: earlier photos stay, laugh numbers and seat numbers carry on. Probe: read of `ShowStore.begin` and `Show.start`; `ShowNameTests`; Harry's hands.
- [ ] C61: Settings offers the phone's calendars to choose from, None by default; nothing is tied to one calendar. Probe: Harry's eyes.
- [ ] C62: Photos are not copied to the Photos app unless asked: the switch is off by default and Share all works without it. Probe: read of the default; Harry's hands.
- [ ] C63: After a share the show says so, and Delete show removes the folder, its photos and the share copies from the phone after one confirmation. Probe: Harry's hands; folder list by devicectl.
- [x] C64: Version 0.4.0 compiles with no warnings from our code, the built Info.plist carries the calendar text, and it is on the phone. Probe: xcodebuild; plutil; install.
- [ ] C65: A tap on Start shows a big countdown (10 s by default) and the show begins by itself at the end; camera, microphone and folder wait until then. Probe: read of `Show.start`; Harry's eyes.
- [ ] C66: The wait is set under the gear from 0 (none) to 60 s. Probe: `CountdownTests` for the limits; Harry's eyes for the stepper.
- [ ] C67: Stop during the count calls it off: before a show nothing is left behind, after a pause the show is paused again. Probe: read of `Show.stop`; Harry's hands.
- [ ] C68: Resume counts down too, and afterwards the app finds the crowd, learns the level and numbers the seats again. Probe: read of `Show.resume`; the `resume` and `framing` lines in a show's log.
- [x] C69: `Countdown` keeps the wait inside 0 to 60 and counts whole seconds down to 0. Probe: `CountdownTests`.
- [x] C70: Version 0.4.1 compiles with no warnings from our code and is on the phone; the self-test still runs without waiting. Probe: xcodebuild; install; read of `SelfTest`.
- [ ] C71: After Start or Resume the show begins once the phone has stood still for 3 s, without waiting for the count to end. Probe: Harry's eyes; `MotionTests.stillnessIsCountedFromTheLastUnquietReading` for the logic.
- [ ] C72: A phone that is knocked or picked up during a show takes no photos until it stands again, and the screen says "Moved, waiting". Probe: Harry's hands; `moved` and `settled` lines in the show's log.
- [ ] C73: Put down at a new angle, the app finds the crowd again and the photos after it carry the next position. Probe: `new_place` in the log; keyword "position 2" on a shared photo.
- [ ] C74: Photos from a phone that stood a few degrees crooked come out level. Probe: Harry's eyes on a photo taken with the phone leaning.
- [ ] C75: The room's own shaking (bass, steps) does not hold photos back at a real show. Probe: count of `moved` lines and the `turn` and `push` in the `health` notes of the first show's log.
- [x] C76: `Steady` tells a shaking room, a knock, a turn, a carry and long thumping apart as described. Probe: `MotionTests`.
- [x] C77: The motion sensors answer on Harry's phone without a permission prompt. Probe: `scripts/selftest.sh`.
- [x] C78: A photo turned 5 degrees comes back level with no empty corners, and face boxes follow. Probe: lab export read by eye; `LevelTests`.
- [x] C79: Version 0.5.0 compiles with no warnings from our code and is on the phone; old show files still read. Probe: xcodebuild; install; `PositionTests`.
- [x] C80: On the show screen the three buttons and the top bar sit in the same place in every state, the count included. Probe: `scripts/tour.sh`, pictures of idle, count, listening, laugh, moved, paused and note read side by side.
- [x] C81: The app has a design system in the repo (`App/Shared/Design.swift`, `DESIGN.md`) and no screen writes its own colour. Probe: rg for colour literals in `App/` outside `Design.swift`.
- [x] C82: Shows, one show and one photo read well upright and on their side with made-up shows: nothing cut off, photos on the first screen. Probe: `scripts/tour.sh` pictures read.
- [ ] C83: Select in a show lets Harry share or delete several photos, and delete asks first. Probe: Harry's hands.
- [ ] C84: In one photo a swipe goes to the next, delete moves on to the neighbour, and the look sheet opens and changes the photo. Probe: Harry's hands.
- [ ] C85: The new show screen reads well over the live camera picture in a dark room. Probe: Harry's eyes at a show or in a dim room.
- [ ] C86: The review that opens after Stop has Done and closes. Probe: Harry's hands.
- [x] C87: The app is called Comedy Cam on the phone, on its screens, in its labels on photos and in the repo's code and docs. Probe: devicectl app list, tour picture of the idle screen, rg for the old names.
- [x] C88: The code is cut into what every mode uses and what crowd mode brings, and the show engine holds no crowd logic. Probe: folder list; rg for Seats, FaceScorer, Framing, BurstPicker in `App/Shared/Show.swift`.
- [x] C89: A show says which mode shot it, old shows read as crowd shows, and photo keyword and caption follow the mode. Probe: `ModeTests`.
- [x] C90: Crowd mode does what it did in 0.6.0. Probe: the 83 earlier tests, the self-test on the phone, tour pictures.
- [ ] C92: Under the icon on Harry's home screen the label reads "IYF Cam" in full. Probe: Harry's eyes.
- [ ] C91: Harry likes the new icon (camera face, flash, viewfinder, logo as lens under glass) on his home screen. Probe: Harry's eyes.
- [x] C93: The first screen offers Crowd and Comedian and says where the phone goes for the chosen one. Probe: tour pictures on the phone, on its side and upright.
- [x] C94: Comedian logic lives in `CamCore/Comedian` and `App/Comedian`; `Show` asks the director and has no test of the mode. Probe: rg.
- [x] C95: With no mark the performer is found in frames of a real set, not the front row. Probe: `camlab stage` on frames of the 28 Nov set.
- [x] C96: Close and wide cuts are 4 to 5 upright, round the face and round the body, inside the photo. Probe: tests; cuts read by eye.
- [x] C97: Performers get numbers by what they wear, and one who returns gets the old number. Probe: tests with made-up shirts.
- [x] C98: Each performer keeps the best N close and N wide photos, from different moments; a photo by hand stays. Probe: tests.
- [x] C99: Comedian mode runs on the phone, looks at the stage about three times a second and does not stall the screen. Probe: `scripts/selftest.sh comedian`.
- [x] C100: Crowd mode does what it did in 0.7.0. Probe: the 87 earlier tests, the self-test.
- [ ] C101: On the phone the yellow frame sits on the performer and the scope where the stage was tapped, upright and on its side. Probe: Harry's eyes.
- [ ] C102: The automatic zoom fills the picture with the body, and from 7 m the long lens gives a close cut sharp enough to post. Probe: Harry's test at home, then a stage.
- [ ] C103: Photos come on a big gesture and every 20 s; the close and wide cuts look right in the review; files are named who, when, cut. Probe: Harry's test.
- [ ] C104: Two people in different clothes get two numbers; the first one coming back gets theirs again. Probe: Harry's test.
- [ ] C105: No photos with the stage empty or music playing. Probe: Harry's test.
- [ ] C106: Under stage light the face is exposed right and 1/120 s is not too dark for the long lens. Probe: a real show.
- [x] C107: Every Start and Resume writes a `settings` line with the app version, the phone, the settings and the lines in the code that can be turned. Probe: self-test on the phone prints the field count.
- [x] C108: A laugh or cue that leads to no photo leaves a `passed` line with the reason. Probe: `Passed` tests; read of `Show.heard` and `Show.saw`.
- [x] C109: Every sound reading is kept in the lab's own format, with the line and what held laughs back. Probe: test of the row; self-test counts readings on the phone; `camlab replay` reads the file.
- [x] C110: Comedian mode keeps every look at the stage. Probe: self-test counts lines on the phone.
- [x] C111: A picture of the room is kept every 5 s. Probe: self-test counts pictures on the phone.
- [x] C112: A small copy of every shot of a burst is kept, kept photo or not. Probe: pull of a show with a burst (12 Dec, 5 copies of 5 shots).
- [ ] C113: The heart, a delete and a share in the review each leave a line in the show's log. Probe: Harry's taps, then a pull.
- [ ] C114: "Send learning data" hands a zip without the photos to the share sheet; "Delete learning data" removes the small pictures and readings and keeps photos and log. Probe: Harry's taps.
- [x] C115: `scripts/pull.sh` copies shows from the phone into `lab-out/shows`. Probe: run on the phone's three shows.
- [x] C116: `camlab learn` reports photos by trigger and fate, what was passed over, near misses and the agreement of score and verdict. Probe: `Study` tests; a run on a made-up show.
- [ ] C117: The learning data of a two hour show stays under about 300 MB and the battery lasts the show with it on. Probe: a real show's folder size and health lines.
- [ ] C118: After a real show, `camlab learn` gives a figure that leads to a changed line. Probe: the first tuned release.
- [x] C119: Clothing that reads unlike the current person for under 3 s makes no new person, and a zoom move makes none. Probe: `ActsTests`.
- [x] C120: Somebody who more than fills the picture is not the act. Probe: `StageTests` on `Stage.tooNear`.
- [x] C121: A face is measured (mouth, grin, brows, eyes, tilt) against the performer's own face at rest, and a face doing something outranks a talking one as a close cut. Probe: `MienTests`, `StageShotTests`; `camlab stage` on 17 faces, seven read by eye.
- [x] C122: A pulled face fires once, needs two looks, and waits 6 s. Probe: `MienTests`.
- [x] C123: On the phone one person stays one act through the zoom. Probe: third home test, pulled: two people, `acts` 2. (Walking up to the phone was not in that test: C130.)
- [ ] C124: A pulled face takes a burst, and of a performer's close cuts the lively ones are the ones kept. Probe: pull, `cue: face` lines, Harry's eyes.
- [x] C125: DROPPED. Asked for 24 megapixels, got 12 (third home test). The SDK header: 24 MP only through deferred photo delivery. Photos are 12 MP again.
- [x] C126: Burst lines carry `took_ms`, the time from the cue to each photo. Probe: third home test, pulled (about 520 ms to the first, 800 ms a photo).
- [x] C127: The zoom keeps the whole body in the picture and steps out when it is cut off. Probe: `StageTests`; replay on the third test's boxes (asks 2.6x where the phone was at 3.4x).
- [ ] C128: On the phone a performer standing off to a side is whole in the wide cut. Probe: pull, eyes.
- [ ] C129: At a hand-over no face or act-out cue fires and the new person's first photos carry the new number. Probe: pull of a test with two people.
- [x] C130: A face pulled toward the lens takes a burst; a blink does not; walking up to the phone gives no photo and no new act. Probe: fourth home test, pulled: `face` cue on a raised fist and open mouth, the shut-eyed frame dropped, acts 1 to the end.
- [x] C132: A comedian burst asks the camera for speed. Probe: self-test on the phone, quick photos about 100 ms against 400 to 800 ms.
- [ ] C133: On the phone a comedian burst comes at about three photos a second and the photos are good enough. Probe: `took_ms` in a pulled show, eyes.
- [ ] C134: The zoom steps out within about a second when the performer nears an edge. Probe: pull, `zoom` lines against the boxes.
- [ ] C135: After Aim then Start the screen shows the count over the live picture, then "Starting", then the show, and never the first screen. Probe: Harry's eyes.
- [ ] C137: A calm or half turned face at home distance gets a close cut, and one arm thrown out fires the gesture cue. Probe: pull, burst lines, eyes.
- [ ] C138: The burst log says where the time between photos goes. Probe: `camera_ms` against `took_ms` in a pulled show.
- [x] C140: The app reads the sharp zooms from the phone, with no model in the code. Probe: self-test on both phones, 12 Dec 15:20: 15 Pro Max [0.5, 1, 2, 5], 18 Pro [0.5, 1, 2, 4, 8].
- [ ] C141: On the 18 Pro a photo at 8x holds more detail than one at 4x enlarged. Probe: `scripts/selftest.sh comedian sharp` with the phone pointed at print or a bookshelf, the photos compared on the Mac.
- [x] C142: On a phone with exposure signals only motion and flicker stay on, and the system no longer chooses. Probe: gear report on the 18 Pro, 12 Dec 15:20.
- [ ] C144: Two performers in dark tops get two numbers, and one performer keeps one through gestures. Probe: a home test with two people, pulled; `acts` in the looks.
- [ ] C145: A performer who stands still with a blank face has at least three close and three wide pictures after a minute. Probe: pulled show, photos per number.
- [x] C146: On the stored frames of the sixth home test the new reading tells the two apart. Probe: `camlab wear`, 12 Dec 15:50: same person 0.81 to 0.97, the two 0.67 to 0.75.
- [x] C158: The timer's answer is read leniently, a photo's time is matched to a set through the clock offset, only host and port of an address are kept, and a performer named by the timer is weeded as one. Probe: `scripts/test.sh`, LineupTests, 12 Dec 17:10 (156 tests).
- [x] C159: The phone may call a local address over plain HTTP. Probe: `scripts/selftest.sh timer 192.168.8.1:80` on the 15 Pro Max, 12 Dec 17:05: HTTP 200.
- [ ] C157: The app never sends anything but `GET /api/state` to the tablet and never stores a key (anti claim). Probe: grep of `StageTimer.swift` for other paths; the tablet's remote count stays the same while the app follows.
- [x] C156: A show never waits for the tablet (anti claim). Probe: self-test on the 15 Pro Max with the timer on and an address that does not answer, 12 Dec 17:15: running at 4 s, Stop in 11 ms. Not tried: the tablet going away in the middle of a show.
- [ ] C155: Photos taken while the tablet did not answer get their names at Stop or when it answers again. Probe: a show with WiFi off on the phone, then on; pulled `show.json`.
- [ ] C154: In comedian mode with the timer linked, photos are named after the person on stage and each person gets their own allowance. Probe: a home test with two names on the tablet, pulled.
- [ ] C153: With the timer linked, a show takes the name loaded on the tablet, shown before Start in the status band. Probe: Harry's eyes and the show's folder name.
- [ ] C152: With "Use the Stage Timer" on and the tablet on the same WiFi, the app finds it by itself; failing that, by the scanned QR code or a typed address. Probe: `scripts/selftest.sh timer` and the Tablet row in Settings.
- [ ] C151: On the iPhone 18 Pro the camera keeps its picture through Aim, a show and afterwards in Apple's Camera app, for ten minutes of use. Probe: Harry's eyes after the cause in CLAUDE.md (open fault, 12 Dec) is found and fixed. Cause found 12 Dec 16:45: Xcode's Device Hub was sharing the phone's screen, and iOS 27 blanks every camera while the screen is captured (probe: all 7 cameras flat with `isCaptured` true; 15 Pro Max live with false). Harry stopped the sharing and saw the picture come back. 16:50 with sharing off: `probe cams` reads not captured, 14 of 14 live. Still open: ten minutes of use.
- [ ] C150: Comedian mode never shows on its side and crowd mode never upright, also after closing Settings, Shows or a review. Probe: Harry turns the phone in each state.
- [ ] C149: The app opens upright on the welcome screen however the phone is held, and a tap on a mode turns the screen to that mode's way up. Probe: Harry's eyes on both phones.
- [ ] C148: No shutter sound on either phone with the ring setting on loud. Probe: Harry's ears, one photo by hand in a show.
- [ ] C147: After an empty stage a newcomer gets a new number within about two seconds, and the same person coming back keeps theirs. Probe: home test (walk off, another walks on; walk off, walk back), pulled; `fresh` and `acts` in the looks.
- [ ] C143: Switching the signals off costs nothing in a dark room and the photos are no worse. Probe: a show on the 18 Pro, `f_number` and ISO in the log, eyes.
- [x] C139: On the stored frames the new gesture line fires on the two act-outs and on no other frame. Probe: `camlab stage` over 61 frames, 12 Dec 15:00: 0.89 and 0.6, the rest 0.24 and under.
- [x] C136: Between the count and the show the phase is never idle. Probe: `scripts/selftest.sh comedian aim` on the phone, 12 Dec 14:50: countdown, opening, framing.
- [x] C131: Closed eyes are no expression and halve a calm close cut. Probe: `MienTests`, `StageShotTests`; the blink photo of the third test reads eye 0.11.
- [x] A6: A mode that is not built can be neither chosen nor started. Probe: `Mode.ready` test; rg for a mode picker in `App/`.
- [x] A4: Anti: the app only reads the calendar. It never writes, changes or deletes an event. Probe: rg for writes on the event store.
- [x] A5: Anti: a folder that holds photos is never deleted without Harry confirming. Probe: read of every `store.delete` call.
- [x] A7: Anti: learning data never enters the repo or the page. Probe: `lab-out/` in `.gitignore`; `git status` after a pull shows nothing new.

## Not yet specified

- How dark ROBIN's and the Brew room are for the 1/60 s shutter cap; may need a slower cap or the 1x lens only.
- Whether 79 laughs in 41 minutes (two photos each) is too many to sort; Low sensitivity or keep 1 are the levers.
- A face gate while listening (shoot only when faces react) to save battery and shots.

## Test Strategy

| isc | type | check | threshold | tool |
|---|---|---|---|---|
| C1 | bash | swift script lists classifier labels | laughter present | bash |
| C2 | bash | `camlab listen` on the 28 Nov set against `phone_heckle/timing.md` | laughs inside 13:15 to 14:22, none 12:53 to 13:08 | bash |
| C3, C5, C6 | bash | `scripts/test.sh` | 18 pass | bash |
| C4 | screenshot | `camlab faces --detail` beside the photo | top worth is the laughing face | Read |
| C7 | bash | `xcodebuild ... -sdk iphoneos` | BUILD SUCCEEDED, no warnings in App or CamCore | bash |
| C8 | bash | `plutil -p` on the built Info.plist | four usage keys | bash |
| A1 | rg | `flashMode`, `AudioServices`, `AVAudioPlayer` | flash off only, no players | rg |
| C9 to C15 | manual | Harry's phone | as claimed | manual |
| C16 | manual | Harry's verdict on the album | five or more | manual |

## Decisions

- 2026-12-18 (0.15.0) The sixth change proposed to Harry ("let the back rows lead more often") was dropped: the finding was wrong. It came from looking at the uncut files; cut by `frame`, 117 of the 150 crowd photos already show the rows behind and 18 the whole room. In its place: the lone face floor, for two kept photos of knees found on the cut sheets.
- 2026-12-18 Blockage counts only patches that reach in from a side or the top. Counting every changed cell marked 80 of 150 photos and mixed clean with blocked ones by eye. A fist held up in the middle is not found (tried: large patches away from the edge, no gain on this show, taken out).
- 2026-12-18 The break waits for 90 s without a laugh, not 60: after the break card of 17 Dec two laughs lay 62 s apart with more to come.
- 2026-12-18 The host is named by the same likeness line as an act who stays (0.7). Not replayed on a show: the looks log does not hold what people wore.
- 2026-12-18 Second look by Max on the diff before the commit (logic that runs a live show). Verdict: concerns. Fixed on it: the hold had no way out when the tablet is pressed late (now a laughing room opens it), a stop put off was lost when the tablet was reset or packed away, last night's end card filed a whole show under between sets, the host line was as loose as the encore line (now 0.8), dimmed lights read as an arm, the aim words hid behind the Auto line, and blockage, lone faces and the autopilot's putting off left no log line. Not taken: a pause put off is not kept when the tablet is lost (a running show runs on, as before).

- 2026-12-16 First real show (15 Dec, both phones) read, 0.12.0 made from it. Names: holding the name by the clothing number was tried first and named the host 11 times out of 22, so a fixed memory of the set's clothes replaced it. Loudness was tested as a sign of a better crowd photo and says nothing (rank correlation 0.03 over 232 laughs; the classifier's peak 0.06), so laughs are not thinned by it. Battery is not driven by the number of photos (874 cost the crowd phone 50%, 2,338 the stage phone 35%), so nothing caps bursts in a loud room. Clothes cannot tell an audience member from the act during a set (likeness 0.6 to 0.85 to the act's own photos), so a wrong subject can still be kept.
- 2026-12-12 Stage Timer link (Harry: "We need a good approach to connect the IYF Cam app to the comedy timer - perhaps it could also use the QR code? Or perhaps you have a better idea? In general (especially for testing purposes) being connected to the timer is a better source of truth than the calendar"): the tablet is found by Bonjour with no setup, since reading needs no key; the QR code and a typed address are the way round a WiFi that hides devices (ROBIN's did in November). Names also come from the timer's log after the show, so a dropped link costs nothing. The timer's name wins over the calendar's. Off by default so the local network prompt comes when he switches it on. No second look by another agent: read only link, no publish.
- 2026-12-11 Harry chose: native app, fixed by the stage on battery, Photos album.
- 2026-12-11 (round 6) Two events close together: running beats upcoming beats finished. Harry asked for slack "if there are no other shows around the same time"; this order is my reading of it.
- 2026-12-11 (round 6) "Save to Photos when the show stops" now defaults to off, on Harry's word that Photos fills up. Share copies in the temporary folder are removed at launch and with the show, not when the share sheet closes: I could not check that AirDrop is done reading them by then.
- 2026-12-11 (round 6) An empty show loses its log and room sound too, also after a long run. Harry asked for no empty folders; the cost is that a show which heard nothing leaves nothing to tune from.
- 2026-12-11 (round 6) No second look by Max: no auth, no public write beyond docs, and every delete of photos sits behind a confirmation.
- 2026-12-11 Listener: Apple's built in classifier, 1 s window, 75% overlap, a reading every 0.25 s. A 0.5 s window found 61 laughs against 79 and lower peaks, so 1 s stays.
- 2026-12-11 Face scoring uses Vision lip landmarks (mouth opening over width, mouth width over face) because Vision has no smile score and MediaPipe would need CocoaPods. Ramps set on twelve gallery photos: opening 0.08 to 0.45, width 0.28 to 0.45. It ranks frames of one laugh well enough; it is not a judge of ad quality.
- 2026-12-11 Battery: sensor at 15 fps, preview off and screen at 2% while dark, no video analysis. Faces are scored on stills after the burst only.
- 2026-12-11 Shutter capped at 1/60 s so laughing faces stay sharp, at the price of noise.
- 2026-12-11 12 megapixel stills, HEVC, balanced quality: about three shots a second.
- 2026-12-11 The project file is hand written with folder references, so new files need no project edit. No second look was run: nothing is published and nothing is on a phone yet.
- 2026-12-11 round two (Harry's list after the first try). Photos now live in the app during a show and go to Photos at Stop: iOS asks before every delete from Photos, so weeding there mid-show cannot work. No timed background job: the weakest photo is dropped the moment the show passes its limit.
- 2026-12-11 Automatic level: the line sits where the top 6% of the last ten minutes begins, between 0.30 and 0.80, after two minutes of listening. Replayed on the 28 Nov set: 77 laughs against 79 fixed; 40% quieter 70 against 16; 50% louder 82 against 95.
- 2026-12-11 Automatic zoom uses the combined back camera, 1x to 2.5x, from faces seen in 12 seconds. Focus and exposure are left to the system's own face following; a hand set focus point risked a wrong rotation mapping.
- 2026-12-11 Look tuned on gallery photos: first pass cropped too tight and brightened lit faces; now the lead face is about a seventh of the height, the crop is at least 60% of the photo, and faces between 0.26 and 0.45 brightness are left alone.
- 2026-12-11 Photos has no tag field an app can write. Keywords and caption are written into the file (IPTC, TIFF); the Mac reads them, the iPhone Photos app may not show them.

- 2026-12-11 round three (Harry: test against the jokebox recordings, no photos during music or jingles, fewer photos of the same person, two or more laughing does best in the ads). Recordings: 133 comedy sets since October 2025, 33 h, read from ~/Jokebox, readings kept in lab-out (ignored).
- 2026-12-11 The classifier's music reading cannot gate on its own: it sits at 0.3 to 0.6 under a comedian on a microphone and reaches 0.8 in silent pauses. The gate uses 8 s averages, music at or over 0.7 with speech at or under 0.2, and holds after the music until speech averages 0.45 or 20 s pass. A first try (4 s, 0.6, 0.3) held back 67 laughs, about half real ones in silent bits; the chosen setting holds 34, 32 of them walk-on.
- 2026-12-11 Other sounds: no gate built. In 33 h the fixed line fired 6,374 times; 34 had another label on top (sheep_bleat, gargling) with laughter second, which are laughs. Glass clinks 2 of 23 and door slams 34 of 207 followed by a laugh, at or under the chance rate of about 16%. Cough and sneeze labels sit near laughs more often (23%, 27%); without ears on the audio it is not known whether those are laughs under another name.
- 2026-12-11 Ads: 90 days of results read with meta-insights (read only), 26 ads with 40 or more landing page views. By eye the cheapest show three or more laughing with the room behind, the dearest one or two close faces. No face measure of ours predicts cost; faces in frame leans the right way (rho 0.29). Score changed on Harry's rule and the eye check, not on a proven fit. Figures stay out of the public repo.
- 2026-12-11 Same person: no public face recognition on iOS, and none wanted. The phone stands still, so seat position is identity. A photo's stars are its up to two best laughing faces; each kept photo fades its stars by 1/(1 + 0.35 n), not under 0.4. Faded worth is what is stored per face, so the crop follows fresh faces.
- 11 Dec, countdown: Harry asked for a wait after Start (default 10 s, 0 to 60) and then the same after Pause, with the settings learned again because the phone may have been moved. One setting serves both. Stop during a Resume count goes back to paused, not to the end of the show, so one meaning holds: Stop calls the count off. After a pause the level keeps its line as the starting point and learns for two minutes again; a full reset to the default line would throw away what the first half taught. No camera picture during the count: the phone is being carried.
- 11 Dec, look and feel (Harry: review the UI, improve it, nothing too major; the count pushes the buttons down; the gallery must be friendly; put the design system in the repo). Kept: three buttons, what each screen does, system form for settings. System font in heavy condensed capitals stands in for the website's Anton, so no font file is downloaded or bundled. No haptics, because a buzz would read as a move. Sharing a few chosen photos does not mark the show as shared. Deleting one photo in the pager stays without a question (as before); deleting several asks. Screens are checked by a tour that draws made-up crowds, so no audience photo enters the repo. No simulator: none is installed and the download is large.
- 11 Dec, motion (Harry asked whether motion and compass could help; he said go on motion, no compass). The compass is left out: magnets in speakers and metal stands, and the gyroscope already gives the turn. A turn is measured across one movement (facing just before the first rough reading against facing once it stands), so gyroscope drift over a long show cannot fake a move. All lines are guesses until a show's log is read: rough 0.25 rad/s or 0.12 g (blur of about a dozen pixels at 1/60 s), quiet 0.06 and 0.04, calm 2 s, new place at 3 degrees or a carry of 5 s with a 0.5 rad/s swing. Thumping without turning never makes a new place. A moved phone keeps its audio level (the level follows the room by itself); a pause still learns it again. If the sensors fall silent while the phone counts as moving, photos start again after 3 s. Straightening is tied to the look's crop switch and to tilts of 0.3 to 8 degrees; no own switch, because a new field in `Look` would break saved shows. No second look by Max: nothing public beyond docs and no new delete.
- 16 Dec 2026: public galleries on Google Drive (Harry: one folder per show, open to anyone with the link, the link in the app). An API key cannot write to a Drive, so it is OAuth with an iOS client of his Workspace, audience Internal. No Google SDK: the app keeps to Apple's frameworks. The folder is opened, not each photo; files follow their folder. Deleting on the phone moves the file to Drive's trash at the next Update; deleting in Drive wins over the phone.
- 16 Dec 2026: the bundle id becomes `ch.inyourfacecomedy.comedycam` (Harry), before the Google Drive sign-in is tied to it. To iOS this is a new app: permissions are asked again, and the old app stays on the phones until Harry deletes it. The settings were copied over by cable.
- 12 Dec 2026: the app becomes Comedy Cam with two modes (Harry). The bundle id stays `ch.inyourfacecomedy.crowdcamera` so the app on the phone keeps its shows and settings, and free signing does not spend a new app id. The repo and folder keep the old name until Harry says otherwise: a repo rename moves the public page's address. Older entries below now say Comedy Cam, CamCore and camlab where they said Crowd Camera, CrowdCore and crowdlab on the day.
- 12 Dec 2026: the seam between show and mode is one protocol with three questions (frame, judge, choose). The laugh trigger stays shared because the plan has comedian mode shoot on laughs too. Nothing more is abstracted until Harry's ideas for comedian mode are in. No mode picker is shown while only one mode is built.
- 12 Dec 2026: the home screen label is "IYF Cam" (Harry's choice from four). "Comedy Cam" showed as "ComedyC…" on his zoomed display. The name inside the app, in photo keywords and in the Photos folder stays Comedy Cam.
- 12 Dec 2026, comedian mode (Harry's brief: upright or sideways, great pictures comedians would post, act-outs, laughs, full face, three close and three wide per comedian, names from the timer later, works without it). Upright by default, sideways allowed. Close and wide are two cuts of one photo: no lens change mid set, at the price of a soft close cut from far away. At 7 m the 1x lens is useless (my sum: a body is under a fifth of the height), so the zoom follows the body up to the longest lens. I proposed a lens test first; Harry said no, he tests at home in daylight, so the mode was built whole.
- 12 Dec 2026: triggers are the shared laugh, a gesture cue from the body pose, and a photo every 20 s. The last one exists because a quiet room (and a home test) gives no laughs. A look back before the laugh is not built: stills cannot be had from the past, and video frames are too small.
- 12 Dec 2026: the performer is the person nearest the tap, and a person whose face is seen goes first. Found on frames of a real set, where the middle of the picture was a head in the front row. Without a tap the highest person wins.
- 12 Dec 2026: Harry allowed telling performers apart by any signal. Clothing colour over the chest was chosen: it works on a small far body, needs no face, and says nothing about who somebody is. Known weakness: two black shirts.
- 12 Dec 2026: the director protocol grew (ready, watch, weed, a zoom and a stage it is told) and a burst's verdict is now a list of keepers, so `Show` no longer knows about faces. The zoom setting is stored per mode.
- 12 Dec 2026, order agreed with Harry: first without the Stage Timer, the 15 Pro Max first, the 18 Pro later.
- 12 Dec 2026 (0.9.1): Harry asked for close cuts with animated faces (anger, excitement, laughter, anything interesting), talking faces still welcome. Built as a measure of how far the face is from the performer's own rest, not as named emotions: Vision gives landmarks, not feelings, and "far from rest" covers all he listed. It scores close cuts and is a fourth cue.
- 12 Dec 2026 (0.9.1): the close shot on the 5x lens, offered after the second home test, was not built. The phone stands fixed and the long lens sees only the middle of the picture; a head sits in the top third, outside it, unless the zoom is at 5x already (and then the photo is on that lens anyway). Larger photos (up to 6,000 px wide) were built in its place. Whether they are sharper on a digital zoom is not known.
- 12 Dec 2026 (0.9.2): 24 megapixel photos dropped. Deferred delivery hands the finishing to the Photos library; the show scores and keeps photos in its own folder. Sharp close cuts need the long lens (5x on), so a phone 7 m back is better placed than one 3 m back.
- 12 Dec 2026 (0.9.2): cues are gated on one look's clothes, not on the two second average, because the average lags a hand-over by the very seconds in which the misfires happened.
- 12 Dec 2026 (0.9.1): after a zoom move the clothes are learned again, not compared. The second home test showed the same hoodie matching 54% between 1x and 1.7x.

- 17 Dec 2026 (0.14.0): after a lost tablet the app starts rather than waits (3 minutes, only while the camera is off). Too many photos are weeded; a missed half is gone.
- 17 Dec 2026 (0.14.0): Stop by hand ends Auto until the mode is entered again, so nothing starts in a pocket.

## Verification

- 18 Dec 2026, 0.15.0: 223 tests pass (27 new in `BrewTests`). iOS build without warnings of our own. On the 15 Pro Max: self-test in both modes (build 29, settings line written), `room` 6 photos in 1.2 to 1.5 s (as before the grid was added), tour pictures 14 and 16 read. `camlab blocked` and `camlab acts` run on the show of 17 Dec. On the 18 Pro the same self-tests; the 9 s stall after Stop showed there too, in one of two comedian runs.

- 17 Dec 2026, 0.14.0: `crowd turn` before the fix 90 then 0 on both phones, after it 0 and 0. `crowd auto`: start 1 s after the set, pause 61 s after the break, resume 1 s after the set, stop 2 minutes after the end card. `room`: 6 photos in 0.9 to 2.5 s. 196 tests pass.

- C1: swift script, 303 labels incl. laughter, giggling, belly_laugh, applause, cheering.
- C2: `camlab listen` on the 41 min set: 79 laughs; 13:17, 13:24, 13:36, 13:44, 13:54, 14:00, 14:06 and 16:57, 17:07, 17:19 match timing.md; test `findsTheHeckleLaughsInTheRealRecording`.
- C3, C5, C6: `scripts/test.sh`, 18 tests in 4 suites passed.
- C4: IMG_4472 (two men laughing, worth 0.316 and 0.174) and IMG_1764 (foreground man laughing, worth 0.361, top) read by eye.
- C7, C8: xcodebuild Debug iphoneos BUILD SUCCEEDED, one warning (Apple's metadata tool); plutil shows the keys.
- A1: rg, see commit.
- C9: `scripts/install.sh` on 11 Dec 12:15: BUILD SUCCEEDED, "App installed", listed by `devicectl device info apps`.
- C10, C11: Harry on the phone, 11 Dec 12:50: "I tried it, it works".
- C17: icon-1024.png seen; built app holds AppIcon60x60@2x.png.
- C18, C20, C21: `scripts/test.sh`, 34 tests in 8 suites passed.
- C19: `camlab auto lab-out/set-1128.csv --scale 0.6`.
- C22: lab-out/sheet2.jpg read (1764, 5295, 4468, 5275 before and after).
- C23: mdls on an export: kMDItemKeywords, kMDItemDescription, kMDItemLatitude.
- C24: xcodebuild BUILD SUCCEEDED; devicectl lists Comedy Cam 0.2.0 (2).
- A2: rg deleteAssets: one call, in PhotoAlbum.remove, which iOS confirms.
- C36 to C38: `gh repo view`: PUBLIC, main; live page read in Chrome at 1280 px and in 390 px frames, no sideways scroll, no console errors; 25 code links return 200.

- C39 to C42: `camlab replay lab-out/corpus/*.csv --quiet`: 133 files, 1969 min, 4933 laughs, 4899 with the gate, 34 held back, 2 after the first two minutes; label counts by a scratch script.
- C43 to C45, A3: `scripts/test.sh`, 56 tests in 12 suites passed; `camlab faces` on nine ad pictures: two of the dearest (C25, W12) score lowest at 0.23 and 0.24, the rest 0.46 to 1.10; the dearest of all (C19, two big laughing faces alone) still scores 0.61; `rg -i 'recogni|faceprint|featureprint' Sources App` finds only the comment that says there is none.
- C46: xcodebuild Debug iphoneos BUILD SUCCEEDED, one warning (Apple's metadata tool).
- C49: `scripts/install.sh` on 11 Dec 14:45; `devicectl device info apps` lists Comedy Cam 0.3.0 (3).
- C54: read of `Show.keep` (write, then save) and `ShowStore.reload`. Not tried by killing the app mid show.
- C55: xcodebuild BUILD SUCCEEDED, one warning (Apple's metadata tool); `scripts/install.sh` 11 Dec 14:42 "Installed"; 56 tests pass.
- C50: `scripts/selftest.sh` on 0.3.1, 11 Dec 14:52: Stop returned after 13 ms while finding the crowd; longest screen stall 4 ms before Stop, 208 ms in the 2 s after, 0 ms in the next 12 s. The self-test show left no folder (part of C53). The old version was never measured, so whether this was the hang Harry saw rests on his next try. Earlier: Phone logs of 11 Dec (shows 1357, 1434, 1434-2) show Stop finishing 2 to 12 s after Start, inside the crowd search; the hang itself was not reproduced because the phone was locked when the self-test was launched. The fix rests on code reading: the microphone was let go on the main thread, the crowd search waited on the camera queue from the main thread and lived on after Stop.
- C57 to C59: `scripts/test.sh` 11 Dec 18:14, 67 tests in 13 suites passed; `ShowNameTests` (12 tests) covers the title cleaning, the 1 hour and 2 hour slack, two shows on one night, folder names, the plain fallback, old show.json files and seat numbers carrying on.
- C64: xcodebuild BUILD SUCCEEDED, one warning (Apple's metadata tool); `plutil -p` on the built Info.plist shows NSCalendarsFullAccessUsageDescription and version 0.4.0; `scripts/install.sh` 11 Dec 18:16 "Installed"; devicectl lists Comedy Cam 0.4.0 (5).
- A4: `rg 'events\.(save|remove|commit)|EKEvent\(' App` finds nothing; `Diary` only calls calendars, predicateForEvents and events(matching:).
- A5: `rg 'store\.delete' App` finds four calls: two behind confirmation dialogs (ReviewView), two guarded by `show.photos.isEmpty` (Show.start on a failed open, Show.stop).
- C56: `scripts/selftest.sh` on 0.4.1, 11 Dec 18:30: a show started and stopped 4 s in (Stop in 8 ms, longest screen stall 164 ms); the folder list by devicectl afterwards shows only the two 0.1.0 leftovers, so the empty show left no folder. "However long it ran" rests on the code: `Show.stop` has no time rule.
- C60 to C63: not seen on the phone. Logic for C60 is in `ShowNameTests`; the rest is Harry's to try.
- C69, C70: `scripts/test.sh` 11 Dec, 69 tests in 14 suites passed; xcodebuild BUILD SUCCEEDED, one warning (Apple's metadata tool); `scripts/install.sh` "Installed"; devicectl lists 0.4.1 (6); `SelfTest` calls `start(wait: 0)`.
- C65 to C68: code read only; the countdown screen and a pause with the phone moved are Harry's to try.
- C76, C78, C79: `scripts/test.sh` 11 Dec 18:45, 83 tests in 17 suites passed (`MotionTests` 8, `LevelTests` 4, `PositionTests` 2); `camlab look --tilt 5` on IMG_4472 turned 5 degrees counter-clockwise by sips: the export is level, no black corners, read by eye; xcodebuild BUILD SUCCEEDED, one warning (Apple's metadata tool); `scripts/install.sh` "Installed".
- C77: `scripts/selftest.sh` on 0.5.0, 11 Dec 18:42: "motion: 80 readings, still for 4.0 s, tilt unknown" (the phone lay flat), Stop in 7 ms, longest stall 164 ms. No usage text for motion is in the Info.plist and the readings came.
- C71 to C75: not seen. The sign of the tilt on the phone rests on reasoning about Core Motion's axes; the lab only proves the turn back once the tilt is right.
- C80, C82: `scripts/tour.sh` on the phone, 11 Dec about 19:30, before (0.5.0 screens, `lab-out/tour-before`) and after (`lab-out/tour-after`), 19 pictures each, read as contact sheets. Before: at the count the top bar was off the top and the buttons off the bottom of the 812 by 375 screen. After: buttons and top bar at the same height in all eleven show screen states; show cards, one show (upright and two columns sideways) and one photo with nothing cut off but the look's summary on the narrow sideways column.
- C81: rg for `Color(red`, `.yellow`, `.red`, `.white` and hex in `App/` outside `Design.swift`, see the run of 11 Dec; black stays as `Color.black` on the show screen on purpose.
- C83 to C86: not seen; the tour cannot tap.
- C87: `scripts/install.sh` 12 Dec 11:40 "Installed"; devicectl lists "Comedy Cam ch.inyourfacecomedy.crowdcamera 0.7.0 9"; tour picture `01-idle.png` reads COMEDY CAM; rg for the old names in App, Sources, Tests, scripts and docs finds only the bundle id and the repo address.
- C88: `App/Shared`, `App/Crowd`, `Sources/CamCore/Shared`, `Sources/CamCore/Crowd`; rg for Seats, FaceScorer, Framing, BurstPicker in `App/Shared/Show.swift` finds nothing.
- C89, A6 (first half): `scripts/test.sh` 12 Dec, 87 tests in 18 suites passed, `ModeTests` 4.
- C90: the 83 earlier tests pass unchanged but for names; `scripts/selftest.sh` on 0.7.0: Stop in 9 ms, longest stall 180 ms, motion readings came; `scripts/tour.sh` 19 pictures, idle read. xcodebuild BUILD SUCCEEDED with no warning from our code.
- A6 (second half): no screen offers a mode; `Show.start` runs `Mode.ready(mode)`.
- C91: preview read by eye at 1024 and 180 px (`lab-out/icon-preview.png`); not seen on the home screen.
- C93: `scripts/tour.sh` 12 Dec on 0.8.0, 28 pictures; 01, 12 and 15 read: both modes shown, the chosen one yellow, the hint names the place, three buttons in place. A first try put the name above the modes on a sideways phone and pushed the top bar off the screen; fixed and read again.
- C94: rg for `mode ==` and for Seats, FaceScorer, StageShot, Roster in `App/Shared/Show.swift` finds nothing.
- C95: 14 frames cut from the 28 Nov set video (1080 by 1920): unmarked and before the face rule, all picked the head in the front row; with it, a person with a face in 10 of 14. Read by eye: three of those ten (the comedian, cuts right) and one of the other four (the front row again, the comedian had turned away).
- C96 to C98: `scripts/test.sh` 12 Dec, 113 tests in 23 suites passed, 26 of them new.
- C99: `scripts/selftest.sh comedian`: "8 looks, Stage empty, zoom 1.0" in about 3 s, longest stall 26 ms, Stop after 12 ms, no stall after it.
- C100: the earlier tests pass; `scripts/selftest.sh`: Stop after 11 ms, longest stall 190 ms; xcodebuild BUILD SUCCEEDED with no warning from our code.
- C101 to C106: not seen. The tour shows no live picture and the phone lay on a desk.
- 12 Dec 13:00, Harry's first home test (30 s, daylight, phone upright, no stage mark), show folder copied from the phone and read: one photo, on the 20 s line, upright, 3024 by 4032, face box and close frame on the person (so the turn between sensor and upright picture holds for capture), zoom went 1, 1.3, 2.7, close cut 1,164 px tall. Faults found: the only person was named comedian-02; the wide cut was dropped (score 0.14 under the floor of 0.15, close 0.18). Fixed in 0.8.1: numbers come with the first kept photo (`Billing`), clothing is not read for 1.5 s after a zoom move, floor 0.08, burst log carries `act` and `acts`. `camlab stage` on that photo gives the same scores; both cuts read by eye. Why a second act was counted is not known (the log had no act line). C101 to C105 stay open: the live frame, a gesture photo and two people are not seen.
- 12 Dec 14:00, learning data (0.9.0): `scripts/test.sh` 122 tests in 24 suites pass (8 new in `StudyTests`); xcodebuild with no warning from our code; installed, `devicectl` lists 0.9.0 (13). Self-test on the phone, crowd: `settings` line with 40 fields, 9 sound readings, 1 room picture, Stop in 13 ms, longest stall 165 ms. Comedian: 53 fields, 9 readings, 9 looks, 1 room picture, Stop in 10 ms. First run showed 0 sound readings: rows were only written once the show was running, fixed to write while framing too. `scripts/pull.sh` listed and copied the phone's three shows; `camlab learn` read them (all from before 0.9.0) and a made-up 0.9.0 show; `camlab replay` read a `sound-1.csv`. Not seen: C112 to C114, C117, C118.
- 12 Dec 14:00, Harry's second home test (32 s, 0.9.0), pulled and read: zoom 1, 1.7, 3.3; two bursts (steady, gesture), close 0.20 and wide 0.37 kept, one wide weeded; named comedian-01; 3 acts counted for one person (clothes read at 1x matched 54% after the zoom; walking to the phone made the third); likeness standing still 0.58 to 0.95; close cut 1,118 px wide from a 12 MP photo, soft; 5 burst copies and 7 room pictures present (C112).
- 12 Dec, 0.9.1: `scripts/test.sh` 131 tests in 25 suites pass (9 new); `camlab stage` prints the face measures, run on 17 faces, seven read by eye (grin and laugh over 0.6, calm talking near 0, an open mouth mid word also 0.66); xcodebuild BUILD SUCCEEDED with no warning from our code. C123 to C126 not seen.
- 12 Dec 14:15, third home test (93 s, 0.9.1, Harry then his daughter), pulled and read: 5 bursts, 6 kept; acts 2 for 2 people; Harry cut off at the left edge at 3.4x; photos 4032 by 3024 though `photo_size` said 5712 in use; `took_ms` about 520 then 800 a photo; the face cue fired at the hand-over (her face against his rest) and kept a blink; the gesture cue fired when Harry walked in; two photos of her named comedian-01.
- 12 Dec, 0.9.2: SDK header `AVCapturePhotoOutput.h` lines 114 and 545 read (24 MP only via deferred delivery); `scripts/test.sh` 135 tests in 25 suites pass.
- 12 Dec 14:31, fourth home test (24 s, 0.9.2, one person), pulled and read: zoom 2x; one `face` burst, right two frames kept, third marked shut; `took_ms` 550, 1403, 2219 at 12 MP; acts 1 also while walking up; the body at the left edge for the last 5 s and no step out; close cut 733 px wide.
- 12 Dec, 0.9.3: self-test on the phone times photos: balanced 791 747 781 and 527 421 398 ms, quick 99 89 92 and 103 99 100 ms (comedian); the same in crowd mode. 135 tests pass.

- 16 Dec 2026, 0.13.0: `scripts/selftest.sh drive send` on both phones: 14 made-up photos sent in 18 and 17 s; the link answered 200 at drive.google.com without a sign-in and named the show; after one change and one delete the folder held 13 files for 13 photos; after closing, the link led to the Google sign-in; test galleries put in the trash (C177, C178).

- 16 Dec 2026, 0.13.1: tour pictures of the welcome screen, Galleries and settings read; the show of 15 Dec sent from both phones (150 photos in 173 s, 110 in 115 s), both links opened without a sign-in and seen in Chrome.

## Remaining Work

- Crowd bursts run at about one photo a second (balanced processing). Try quick photos in a dark room before changing it.

- 0.9.2: a home test with two people and faces toward the lens, then a pull: C128 to C130. Burst speed at 12 MP against the 800 ms seen at the 24 MP request.

- 0.9.1: a home test with faces pulled, then a pull: C123 to C126.

- Learning data (0.9.0): Harry's next home test should end with a pull; then C112 to C114. Sizes and battery (C117) need a real show.

- First install and a living room test (C9 to C13, C15), then a real show (C14, C16).
- Tune thresholds from the first show's `log.jsonl` and `room.m4a`.
