# Comedy Cam design system

How the app looks and why. The code is `App/Shared/Design.swift`; screens take every colour, size and part from there and write none of their own.

The look comes from the IN YOUR FACE Comedy website's design system (same logo colours, same poster feel) cut down for a tool. The website sells tickets. This app is set up in a dark room in ten seconds and then left alone, so it has fewer parts, bigger targets and no decoration.

## What it is for

1. **Read at arm's length in the dark.** Big type, strong contrast, one thing per band.
2. **Nothing moves the buttons.** The show screen is fixed bands. Things come and go inside a band.
3. **Dark and quiet.** Black screen, no sound, no buzz. A buzz shakes the phone and the motion sensing would read it as a move.
4. **Photos first after the show.** Tools fold away; the pictures get the room.
5. **Plain words.** A button says what it does. A state says where the photos are.

## Colours

All in `Brand`. Sampled from the logo, as on the website.

| Token | Hex | Used for |
|---|---|---|
| `ink` | `#0F0F10` | Screen background after the show |
| `panel` | `#1A1A1D` | Cards, switched-off buttons |
| `raised` | `#2A2A2D` | Quiet buttons, empty photo tiles |
| `cream` | `#FFF3E0` | Text |
| `muted` | cream at 62% | Second-rank text |
| `faint` | cream at 16% | Hairlines and outlines |
| `yellow` | `#FFD54F` | The one main action, a laugh, things chosen |
| `amber` | `#FFB300` | Waiting, not yet shared |
| `red` | `#E53935` | Stop, delete, errors |
| `redSoft` | `#FF6B66` | Red as text or icon on dark |
| `green` | `#7BC67E` | Listening, shared, done |
| `glass` | ink at 72% | Behind anything that sits on the live picture |

The show screen itself is pure black, not `ink`: on this phone's screen black pixels are off, which saves battery and light.

Meaning goes through `Tone` (`plain`, `quiet`, `good`, `wait`, `bad`, `loud`), so a part asks for "wait" and never for amber. Colour is never the only sign: every state also has words or an icon.

Contrast on `ink`, worked out with the WCAG formula: cream 17.5, muted 7.1 (6.8 on `panel`), yellow 13.6, amber 10.7, green 9.3, redSoft 6.9; ink on yellow 13.6. Cream on red is 3.9, so red only carries large bold labels. The label of a switched-off button is 2.4 on purpose: it is not there to be read.

## Type

No font files. The website's Anton is stood in for by the system font, heavy and condensed, in capitals; the rest is the plain system font.

| Role | Call | Where |
|---|---|---|
| Poster, fixed size | `Brand.poster(size)` | Show screen: buttons, the count, the show's name |
| Poster, follows text size | `Brand.display(style)` | Headings in the gallery |
| Body | system text styles | Everything else |
| Numbers | `.monospacedDigit()` | Counts that change, so they do not jitter |

The show screen uses fixed sizes because it has to fit one small sideways screen. The gallery and settings follow the phone's text size.

## Sizes

| Token | Value | For |
|---|---|---|
| `gap` | 8 | Between small parts |
| `pad` | 16 | Screen edge, card inside |
| `tileRadius` | 10 | Photos |
| `cardRadius` | 16 | Cards |
| `buttonRadius` | 18 | Big buttons |
| `touch` | 44 | Smallest thing a finger has to hit |

## Parts

| Part | What it is | Rules |
|---|---|---|
| `BigButton` | The three show buttons and the main actions after | `primary` (yellow) once per screen at most; `quiet` for the second choice; `danger` (red) for Stop and delete. Off buttons keep their place and go dark |
| `RoundIcon` | A 44 pt round button with one sign | Always has a spoken label |
| `Chip` | A small fact: laughs, photos, battery | Icon and number; tone only when something is wrong |
| `StatusPill` | A dot and a few words: what the app is doing | One on screen at a time |
| `NoteBanner` | Something needs a hand (access off) | Red, with a warning sign; takes the status pill's place |
| `CountRing` | The count before a show | Sizes itself to the room it gets |
| `EmptyState` | A screen with nothing on it yet | Icon, heading, one sentence |
| `.card()` | A panel that groups what belongs together | |
| `Door` | Galleries, on the welcome screen; `ModeDoor` is built on it | The same card for any place to go |
| `ModeDoor` | Crowd or Comedian, on the welcome screen | A wide card: icon, name, one line of promise, how the phone stands. A tap goes in |
| `SightMarks` | Over the live picture in comedian mode: a yellow frame round the person followed, a scope where the stage was marked | Never takes a tap |
| `Toggle` Auto | On the show screen while idle or paused, only with the Stage Timer in use | Yellow when on, in a `glass` capsule 44 high |
| `Press` | Buttons give a little when pressed | No haptics |

## The welcome screen

What the app shows each time it is opened. Upright only: logo, name, one question and a `ModeDoor` per mode, then a `Door` to the galleries; the gear top right opens the settings. The answer sets the mode and turns the screen the way that mode is shot. The back arrow on an idle show screen leads here again.

![Welcome](docs/design/00-welcome.png)

## The show screen

Before a show the screen shows what the camera sees, in both modes. Sideways (crowd mode) the whole picture stands on the left and the controls in one column beside it, so nothing covers the picture: icons, facts, status, the count, zoom and Auto, meter, then Start over Pause and Stop. Upright (comedian mode) the picture fills the middle and the bands stand above and below it, as in this table.

| Band | Height | Holds |
|---|---|---|
| Top | 44 | Left: laughs, photos, battery, heat (upright the laugh count gives way); idle, a back arrow to the welcome screen and the zoom. Right: photo by hand, shows, settings |
| Middle | the rest | Idle: the Auto switch and the live picture; logo and the mode's name with "Show the picture" once it has gone off after 3 minutes. Count: the ring. Aiming and show: the bare picture |
| Status | 34 or more | Status pill left, the show's name right. Idle: a hint, or how the last show ended |
| Meter | 14 | Room level against the red line. Kept in place and hidden when not listening |
| Buttons | 56 | Start, Pause or Resume, Stop. Always three, always in the same place |

Status colours: green dot listening, yellow a laugh, amber any kind of waiting (finding the crowd, learning, music, moved), grey paused.

Before this layout the count was a 150 pt number in a stack with springs; on a 375 pt high screen it pushed the top bar and the buttons off the edges.

Idle, the hint under the name may run to three lines.

![Idle](docs/design/01-idle.png)
![Comedian mode, upright](docs/design/15-comedian-idle-tall.png)
![Comedian mode, running](docs/design/17-comedian-running-tall.png)
![Count](docs/design/03-countdown.png)
![Listening](docs/design/06-listening.png)
![Laugh](docs/design/07-laugh.png)
![Paused](docs/design/10-paused.png)

## After the show

Either way up. Upright it is one column; on its side the show is on the left and its photos on the right.

- **Shows.** One card per show: best photo, name in poster type, when and where, counts, and one line that says where the photos are: "Only on this phone" (amber), "Shared" (green), "In Photos" (green), "Recording now" (red). Swipe or long press to delete.
- **One show.** Name, then Share all (yellow) and To Photos (quiet), then Google Drive (quiet), which turns into a panel with the gallery's link: Send link, Copy, and Update when the phone has changes. Look and venue are one line each until opened. Then the photos, best first, each with how many people laugh in it. Select turns the grid into a picker with Share and Delete at the bottom.
- **One photo.** Swipe sideways through the show. Under it one line of facts and three controls: share, look, delete.

![Shows](docs/design/3shows-tall.png)
![One show](docs/design/3review-tall.png)
![One photo](docs/design/3photo-tall.png)
![One show, sideways](docs/design/2review-wide.png)

The pictures in these screenshots are drawn by the app's tour, not taken at a show.

## Learning data

A heart on a photo means "I would post this": `heart` in cream when off, `heart.fill` in soft red when on, as a `RoundIcon` in the pager's bar and as a small badge top left on the tile. The show's menu carries "Send learning data" and "Delete learning data" (the second asks first). No new colours or sizes.

## App icon

The whole icon is the face of a camera: a soft black, brushed body, a ribbed flash top left, a viewfinder top right, and one large lens whose inside is the round IN YOUR FACE logo under a sheet of glass (darker toward the rim, a bright crescent top left). It says what the app is (a camera) and whose it is in one picture. The logo brings the colour; the body stays dark so it sits with the app's screens. `scripts/icon.sh <logo.png>` draws it with ImageMagick from a square picture of the logo and writes the 1024 px file into the asset catalog.

![App icon](docs/design/icon.png)

## Checking a change

`scripts/tour.sh` runs the app on the plugged in, unlocked phone with made-up shows, takes a picture of every screen and state and copies them to `lab-out/tour/`. Look at them before and after a change to a screen. The tour has its own shelf in the caches folder and does not touch real shows.

What the tour cannot show: the live camera picture, sheets and menus that open on a tap (the look sheet, Select, the share sheet), and how anything feels under a finger.

## Adding to it

- A new colour or size goes into `Brand` first, with a line in this file.
- A new part goes into `Design.swift` when a second screen needs it.
- Settings stay a plain system form; it only takes the yellow tint. The Stage Timer rows (switch, state of the link, scan, address) are plain form rows too.
- Before Start the status band's show capsule holds the name loaded on the Stage Timer, so the link is seen to work without opening Settings.
