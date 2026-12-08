# FujimmBar: fujimm in the menu bar

Design notes, decisions and plan for the menu bar app. The code lives in
[`App/`](../App); how to work on it with Claude Code is in
[`CLAUDE.md`](../CLAUDE.md) and [`docs/claude-code/`](claude-code).

## Goal

The CLI stays the product. The app makes it usable without a terminal:

- **Mount, unmount and eject** SD cards and other removable volumes from the
  menu bar, without opening Disk Utility.
- **Know at a glance whether the card in the reader is backed up**: entirely,
  partly, or not at all, with a per-day breakdown.
- **Start, follow and stop an import**: progress, current file, rate, ETA.
- **Stay in step with the terminal**: every action is a fujimm invocation, so
  anything the panel does can be done (and scripted) with the CLI.

## Status: 4 December 2026

| | |
|---|---|
| CLI | **1.2.0** on `feature/cli-progress`: `byDay` and `--progress ndjson`, 58 tests. Not tagged; 1.1.1 is still the released version. |
| CI | Green on `main` again. `CHANGELOG.md` was restored by `phase-1-hygiene`, now merged: it is what `HelpTests.testVersionMatchesTheChangelog` reads, and deleting it in `1b5f79c` (19 September) is what had kept `main` red for eleven weeks. |
| App | Phase 0 done on `feature/menubar-app`: design kit, demo data, live engine for list and status, snapshot renderer, final panel design. `FujimmBarTests` (40 tests) pins the app's half of the CLI contract. The import *progress* path decodes that contract; the contract itself is now checked against a card (below), the panel driving it is not. |

### Checked with a real card, 7 December 2026

macOS 27.2, fujimm 1.2.0, a 59.4 GB Fujifilm card in the built-in SD slot
holding 8 clips (3.47 GB, one shooting day). Every path that phase 0 could not
reach now works:

| | |
|---|---|
| Detection | `--list` reports it as Fujifilm; `--probe --live` resolves the device as `disk6s1`, bus `Secure Digital`. The SD slot reports *internal*, and removable/ejectable is what catches it — see `Volumes.swift`. |
| Dry-run status | State, hero figure and the per-day strip all come from the summary. `byDay` sums to the header on real data. |
| Import with progress | 3.47 GB in 37.4 s, ≈93 MB/s, 283 progress lines — one about every 130 ms. `rate` and `eta` are usable figures from the second line on (91 MB/s, 38 s). |
| Interruption | SIGINT mid-copy: exit 130, the partial file gone, the summary still the last line, `status: "interrupted"`. Re-running copied that file in full. |
| Eject gate | Refused after the interrupted run ("the run was interrupted") with the card still mounted; ejected after a clean one. Both branches, on the real device. |
| Unmount / mount | Round-trips through `diskutil <id>`. Unmounted, the card leaves `--list` entirely and the panel sees a device with no mount point — which is the state it offers "Mount" from, and why the 20 s poll exists: an unmounted volume raises no NSWorkspace notification. |
| The read-only promise | A manifest of all 125 entries on the card — path, size, mtime — is identical before and after an interrupted import, a full one, two skip-only runs and a `--verify` pass. |
| Deep check | `--verify` re-read the card and found all 8 copies hash-identical, in 38 s. |

Two gaps left, both honest:

- **The card held no stills**, so the live run exercised the video mtime path
  and not EXIF `DateTimeOriginal`. That one is covered by the test suite only.
- **The import was driven through the binary, not through the panel.** The
  app's own import action — `CLIEngine.importCard` streaming into the progress
  bar — has still not run against a card.

Before a card is to hand, a stand-in gets the dry-run status path but nothing
else: make a Fujifilm-shaped tree into a disk image and attach it **without**
`-nobrowse`, or `Volumes.detectCards` skips it as a hidden volume (it passes
`.skipHiddenVolumes` to `mountedVolumeURLs`) while `--source` reads it
happily. Mount, unmount and eject cannot be rehearsed that way at all:
`DiskutilService` filters out `BusProtocol == "Disk Image"` on purpose, so
such a volume pairs with no device and `--probe` prints `disk=?` for it.

## Architecture

```
FujimmBar.app  (SwiftUI app, status item + glass panel via MenuBarPanel, no Dock icon)
│
├── GlassMenuKit      panel components: design only, no fujimm knowledge
├── BarStore          state, refresh triggers, actions        (@Observable, main actor)
│
├── CLIEngine ──── Process ───▶ fujimm --list --json
│                               fujimm --dry-run --json --source <card> --dest <dir>
│                               fujimm --json [--verify] [--eject] [--progress ndjson]
│
├── DiskutilService ─ Process ─▶ diskutil list | info | mount | unmount | eject
│
└── DiskWatcher ─── DASession ─▶ disk appeared | disappeared | description changed
                                 (main queue, coalesced 300 ms into one refresh)
```

Refresh triggers, each logged with its source (`log show --predicate
'subsystem == "com.isitanth.FujimmBar"'`, category `refresh`):

- **DiskWatcher** (live mode): DiskArbitration reports a disk appearing,
  changing or going away, mounted or not. A burst — the replay of every
  attached disk when the callbacks are registered, or the whole disk,
  partition and mount of one insertion — is coalesced, 300 ms after the last
  callback, into one refresh; the launch replay *is* the launch refresh. Only
  disks the panel could list count (removable, ejectable or external, with a
  BSD name); the internal SSD's volumes are logged and ignored. This replaced
  the 20 s poll: an unmounted card pulled out of the reader raises no
  NSWorkspace notification, and is now gone from the panel within the 300 ms.
- **NSWorkspace**: mount, unmount and rename notifications, kept alongside.
  A mount raises both, and the refresh queue runs the second as one more pass.
- **The panel**: opening it, the refresh button, and every panel action
  (mount, unmount, eject, the end of an import).
- Demo mode has no watcher: it refreshes once at launch and on the triggers
  above.

Notifications (UserNotifications, the bundled app only), one per event:

- **A Fujifilm card was inserted**, with its backup state, and a "Back up"
  action when the panel would offer one. What counts as an insertion
  (`InsertionTracker`):
  - a card is known by its *volume UUID from DiskArbitration*
    (`kDADiskDescriptionVolumeUUIDKey`), matched to the card by mount point
    the way every refresh matches devices — not by anything the CLI says;
  - the notification goes out only once that card's dry run has given a
    state, and once per insertion;
  - the UUID is forgotten when DiskArbitration stops reporting the disk, so
    unmounting and mounting again is not an insertion, and taking the card
    out and putting it back is;
  - **a card already in the reader at the first successful refresh after
    launch** (at login, after an install) **is not an insertion**: that
    refresh seeds the known UUIDs and announces nothing.
- **An import finished**, with its figures, or **failed**, with its reason:
  for exit 3 the summary's failures and unreadable folders (the count and the
  first reason), for exit 2 fujimm's stderr. A Stop the user pressed is not a
  failure and sends nothing.

Authorization is asked the first time a notification would be sent, never at
launch; a refusal sends nothing more. A click opens the panel; "Back up"
starts the panel's own import through `BarStore`, under the panel's own
conditions. Without an app bundle (swift run, `--probe`, the test runner)
`UNUserNotificationCenter.current()` would kill the process, so there the
notifier is one that sends nothing.

## Decisions

**1. The app drives the fujimm binary. No library split.**
The import policy (read-only card, containment of every write, free-space
check, eject gate, exit codes) is written as `main.swift` top-level
statements and proven by tests that run the built binary. The technical
documentation already weighed a `fujimmCore` library target and declined it:
it forces `public` onto the whole surface for one consumer. The app is a
second consumer *of the binary*, exactly like the test suite, so it inherits
every guarantee and re-implements none. Revisit only if the app needs
something the CLI cannot express as a flag plus JSON.

**2. No separate daemon.**
"A daemon that watches for cards" is the app itself, registered as a login
item (`SMAppService.mainApp`, phase 2). A LaunchDaemon is not needed:
`diskutil mount`, `unmount` and `eject` work on removable media as the
logged-in user. A privileged helper would add an XPC surface and a root
process for nothing.

**3. Separate package in `App/`.**
The root `Package.swift`, `install.sh` and CI are untouched: `swift build` at
the root still builds the CLI only, with no SwiftUI and no newer toolchain.

**4. Unmount and eject are different actions.**
Unmount leaves the card in the reader and re-mountable from the panel. Eject
releases the device; with the built-in SD slot, mounting again means
re-inserting the card. The panel offers both.

**5. "Backed up" means what fujimm's skip rule means.**
A file counts as backed up when a file of the same size sits at the path
fujimm would write (or the same SHA-256 under `--verify`). Consequences
worth knowing:
- files moved or renamed inside the backup folder, or imported with another
  `--dest`, `--date-format` or `--flat`, read as *not* backed up;
- the normal check is fast (sizes only); **Deep check** adds `--verify` and
  reads the whole card, so it takes minutes on a full card.

**6. Ejecting a card that is not fully backed up asks first.**
Same reasoning as the CLI's eject gate: eject is the step right before
formatting in camera. "Eject after a clean import" passes `--eject`, so the
CLI's own gate decides.

**7. Distribution outside the Mac App Store, ad-hoc signed, not notarized.**
*Revised 7 December 2026.* The App Sandbox would block running an external
binary and mounting volumes, so the Mac App Store was never an option. The
original plan was Developer ID signing and notarization; that needs a paid
Apple Developer Program membership, and the decision is to ship without one.
The author is the primary user, the few other users are told what they are
installing, and a $99/yr subscription is not worth paying for an app with a
handful of users.

What that costs, written down so it is not rediscovered as a bug:

- **Ad-hoc signing is mandatory, not optional.** On Apple Silicon every
  executable must carry at least an ad-hoc signature to run at all, so
  `codesign --sign -` is part of the build, not a nicety.
- **The quarantine flag is what bites users, not Gatekeeper's policy.** A
  downloaded ad-hoc app usually fails with "damaged and can't be opened", and
  right-click → Open does *not* reliably clear it the way it does for a
  Developer-ID-signed-but-unnotarized app. The install instruction is
  `xattr -dr com.apple.quarantine /Applications/FujimmBar.app`. Disabling SIP
  does not help with this: SIP and the quarantine attribute are separate
  mechanisms, and the author's own machine having SIP off says nothing about
  anyone else's.
- **Every rebuild re-asks for removable-volume access.** TCC keys its grant to
  the code signature, and an ad-hoc signature's designated requirement pins
  the cdhash, so a new build is a different app as far as TCC is concerned.
  Acceptable for a tool whose user rebuilds it himself; it will look like a
  bug to anyone who does not know.
- **No automatic updates.** Sparkle wants a signed feed; downloads are manual.

Reading a card triggers the macOS prompt for access to removable volumes,
attributed to the app.

**8. Toolchain.**
Swift 6 language mode, macOS 14 minimum (Observation, `openSettings`),
Liquid Glass (`glassEffect`) on macOS 26 and later, translucent material
before that.

## CLI contract

### What exists in 1.1.1

- `fujimm --list --json`
  → `{"cards":[{"path","name","fujifilm","dcim","capacity","free"}]}`.
  No card: exit 1 with `{"status":"no-card","cards":[],"imported":0}`.
- `fujimm --dry-run --json --source <volume> --dest <dir>`
  → the schemaVersion 1 summary: `scanned`, `skipped` (already there),
  `planned`, `renamed`, `plannedBytes`, `days`, `failures`, `unreadable`,
  `unknownExtensions`. A card without media gives the
  `{"status":"nothing-to-import",...}` shape. Exit 0, or 3 when something
  could not be read.
- Adding `--verify` to a dry run makes "already there" hash-based.
- **No progress in `--json` mode.** `Term.status` writes only to a TTY, so a
  calling app sees nothing until the final summary. This is what 1.2.0's
  `--progress ndjson` answers.

### Added in 1.2.0 (additive: schemaVersion stays 1)

Both are implemented and tested (`Tests/fujimmTests/ByDayTests.swift`,
`ProgressTests.swift`) and documented in the README under "Machine-readable
output". `schemaVersion` stays 1, every existing key keeps its name, type and
meaning, and the `nothing-to-import` and `--list` shapes are untouched.

**`byDay` in the summary**, so the panel can show which days are safe:

```json
"byDay":[{"day":"2026-08-04","photos":31,"videos":0,"other":0,
          "bytes":2680000000,"planned":10,"skipped":21}]
```

**`--progress ndjson`**, valid only with `--json`. stdout becomes one JSON
object per line: progress lines, then the usual summary as the last line.
Without the flag, output is byte-for-byte unchanged.

```json
{"event":"progress","index":60,"total":144,"file":"2026-08-05/Photos/DSCF6892.RAF","bytesDone":3420000000,"bytesTotal":12600000000,"rate":123700000,"eta":124}
```

- a line as each file *starts*, so `file` always names the file in flight,
  plus at most one about every ~100 ms while that file copies;
- `rate` in bytes per second, `eta` in seconds, both omitted while there is
  nothing yet to divide by, and both omitted throughout a dry run, where no
  bytes are copied and a rate taken from the bytes scanned would read in the
  tens of GB/s;
- `bytesDone` is clamped to `bytesTotal`, which is fixed at scan time: a source
  file that grows mid-run cannot drive a consumer's progress bar past 1;
- `file` is where the file is headed absent a name clash. The `-1` suffix is
  chosen while the file is written, after the line has gone out, so a clash
  shows the unsuffixed path and the summary's `renamed` reports it;
- `--progress` without `--json` is a usage error, exit 2. Refused rather than
  ignored: a caller that asked for progress and got a silent run would wait
  for lines that are never coming;
- without the flag, stdout is byte-for-byte what 1.1.1 printed;
- SIGINT behaviour unchanged — partial file removed, summary printed, exit 130
  — and now tested: `Harness.runInterrupted` sends the signal on the first
  progress line, which is what finally made "the copy has started" observable
  from outside.

Two details that are contract and easy to lose:

- **`byDay.planned` is everything of that day the run did not put at the
  destination**, which is not the same as the top-level `planned` split by day
  in every mode. In a dry run it is exactly that, and a clean run reports 0
  everywhere; but a run that failed or was interrupted reports what is still on
  the card, files it never reached included. That matters because
  `DayBucket.init(entry:)` matches `case (0?, _)` first and maps it straight to
  `.backedUp`: had `planned` stayed "the top-level key, split", an interrupted
  import would have handed the panel a document claiming every day was safe.
  `skipped` *is* the top-level `skipped` split by day.
- **`bytes` is every scanned byte of that day**, planned or already there;
  `plannedBytes` is the planned subtotal.

The app decodes both (`CLIEngine.decode(line:)`, `DayBucket(entry:)`) and
detects `--progress` support from `--help`, so a 1.1.1 binary keeps working
with a frozen progress bar. `swift run FujimmBar --probe --live` prints each
day's state, which is the quickest way to see whether the fujimm it found is
new enough: against 1.1.1 every day reads "Not checked".

## Final design (4 December 2026)

Chosen from five candidates (still in commit `25716b8` if one is needed
again): **E · Volumes** as the base, with two pieces of **A · Weather**, the
swipeable strip of shooting days and the folding list of other volumes.

```
┌──────────────────────────────────────────┐
│ Volumes                              (↻) │  where the backup goes, free space
│ Backup on Samsung T7 · 612 GB free       │
│ ╭──────────────────────────────────────╮ │
│ │ ▣ Untitled                       (⏏) │ │  card platter
│ │   Fujifilm card · 22 GB of 128 GB    │ │
│ │ ▬▬▬▬▬────────────────────────────    │ │  capacity
│ │ (◐ Partly backed up) 41 %  (↓ Back up)│ │  state + its one action
│ │ 101 of 245 files saved · 13 GB to copy│ │  (import: progress bar + file, rate, ETA)
│ │ ──────────────────────────────────── │ │
│ │ 19 juil. 27 juil. 3 août 4 août 5 août│ │  days, five per page, swipe
│ │    ✓        ✓       ✓      ◐      ◌  │ │  right-click a day: back up that day
│ │  3,1 GB  142 MB   3 GB  2,7 GB  12 GB │ │
│ │              ‹ • ● ›                 │ │
│ ╰──────────────────────────────────────╯ │
│ Other volumes                          ˅ │
│ ▤ Samsung T7                         (⏏) │  same anatomy, one line shorter
│   Backup disk · 388 GB of 1 TB           │
│ ▤ NO NAME                       (Mount)  │
│   Not mounted · 64 GB                    │
│ ──────────────────────────────────────── │
│ Open backup folder                    ⌘O │
│ Settings…                             ⌘, │
│ Quit                                  ⌘Q │
└──────────────────────────────────────────┘
```

What was harmonised, and why:

- **One row anatomy for every volume.** Glyph in a 26 pt column, name over
  one line of detail, action on the right. In candidate A the other volumes
  had the glyph on the right and the size in a value column; they now read
  exactly like the card, so the eye scans one column of names.
- **One shape language for actions.** A glyph-only action is a glass circle
  (eject, refresh); a word is a glass capsule (Back up, Stop, Mount). The
  only filled, coloured control is the one that starts a backup.
- **Grouping by surface, not by lines.** The card and everything about it
  (capacity, state, progress, days) sit on one platter; hairlines inside the
  panel were removed where an edge already separates. One divider remains,
  above the commands.
- **Colour means state, everywhere.** Green backed up, yellow partly,
  orange not yet, cyan in progress, the same in the chip, the days and the
  menu bar. Salmon is reserved for section headers.
- **Clear glass, like the Weather panel.** The panel is plain Liquid Glass,
  untinted, in the dark appearance whatever the system's, so the desktop
  shows through blurred and white text stays readable over any wallpaper.
  Buttons are interactive glass on macOS 26 and later. (Until 7 December
  2026 the card was tinted black at 42 %; that tint, stacked on the menu bar
  window's own glass, is what made the panel read as grey and opaque.)
- **One surface, 18 pt corners, not a `MenuBarExtra`.** A `MenuBarExtra`
  window paints a glass of its own, in corners macOS fixes at about 7 pt on
  27.2.1 (measured off a capture of the open panel), and no public API
  changes either: `containerBackground(_:for: .window)` and
  `presentationCornerRadius` are both ignored there, and the one known
  workaround swizzles a private AppKit method. `MenuBarPanel` (GlassMenuKit)
  opens a borderless, transparent panel from its own status item instead, so
  the content's `glassEffect` is the only surface. Its 18 pt corners follow
  Apple's concentricity rule: the 12 pt platter sits 6 pt inside them. The
  same shape is set as the container shape, so the card's
  `ConcentricRectangle` resolves to it. The window has no window-server
  shadow (that one is shaped from the rectangle and outlines it); the glass
  casts its own into a transparent margin around it. Previews and snapshots
  keep the 16 pt floating card on simulated glass.
- **Safety is visible.** Eject is dimmed on the card and on the backup disk
  while an import runs; ejecting a card that is not fully backed up still
  asks first.
- **Per-day backup is one right-click away** on a day in the strip
  (`fujimm --since D --until D`), without adding a control to the strip.

How it was checked: `--snapshot` renders every state on simulated glass
(the wallpaper blurred and tinted in plain SwiftUI, since `ImageRenderer`
cannot draw real glass); `--window-snapshot` renders through a real AppKit
window, which is where the scroll-view pager is exercised (with glass off:
glass layers defeat `cacheDisplay`). The real Liquid Glass panel is checked
on screen with `GLASSMENU_OPEN_PANEL=1 swift run FujimmBar`, which opens it
at launch so `screencapture -l <window>` can capture it (put a window of
your own behind it to judge the transparency without capturing anything
else). Not checked that way: the swipe gesture and the dismissal by hand.

## Phases

**Phase 0: design and skeleton.** Done. `App/` package, GlassMenuKit,
Weather replica, FujimmBar on demo data, live list and status, snapshots.

**Phase 1: CLI, release 1.2.0.** Done, on `feature/cli-progress`: `byDay`,
`--progress ndjson`, 24 new tests in `Tests/fujimmTests`, `--help`, the
README's "Machine-readable output" section and the CHANGELOG entry. Not
tagged — cutting the release is the author's.

**Phase 2: a real app, and shipped.** One build, not four: decision 7 dropped
notarization, which was the only part that needed anything the author does not
already have. The brief is `docs/claude-code/phase-2-ship.md`. In order, with
the ship line marked:

1. `scripts/bundle-app.sh` — assemble `FujimmBar.app` (Info.plist with
   `LSUIElement`, bundle id, version read from `Options.version`), embed the
   `fujimm` binary in `Contents/MacOS`, ad-hoc sign inner binary first then
   the bundle, verify. Drop the `setActivationPolicy(.accessory)` call once
   `LSUIElement` is set.
2. Install and distribute: a DMG, an `/Applications` install step, and the
   `xattr -dr com.apple.quarantine` instruction in the README.
3. Login item with `SMAppService.mainApp`; the Settings toggle wired to it.
   Requires the app to live in `/Applications` — registering from the build
   directory breaks when it moves.
4. DiskArbitration session replacing the 20 s poll (disk appeared,
   disappeared, description changed), keeping the NSWorkspace observers.
5. Notifications: card inserted (with its state and a Back up action), import
   finished or failed.
6. **Live test through the panel itself** — the import action, its progress
   bar, stopping mid-import and resuming, and the day strip's right-click
   "back up this day". The CLI side of all of it is checked with a card (see
   "Status"); the app driving it has never run against one, and it is the only
   part of the chain with no real-hardware coverage at all. *Ship line: this
   is the last thing that must be done before a build goes out.*
7. Optional, droppable without blocking the ship: opt-in automatic import on
   insertion (off by default, never ejects on its own), and a String Catalog
   in English and French.

Still missing and nobody's code: an app icon. `bundle-app.sh` should pick up
`App/Resources/AppIcon.icns` when it exists and ship the generic icon when it
does not, so adding one later is a drop-in.

The CI job building `App/` on a `macos-26` runner is already in
`.github/workflows/ci.yml`.

**Phase 3 (optional, not in the final design): preview.**
- Thumbnails of the latest shots, through ImageIO
  (`CGImageSourceCreateThumbnailAtIndex` reads the JPEG embedded in RAF
  without decoding the raw data). It needs the CLI to say which file belongs
  to which day (a per-day file list in the JSON), since the day rule lives
  in the CLI and the app must not duplicate it.

## Decisions taken (4 December 2026)

1. **CI:** `CHANGELOG.md` is restored (it is what `HelpTests` checks
   `--version` against) and stays maintained, one entry per release.
2. **The app ships its own fujimm**, embedded in the bundle and version
   locked with it. The terminal keeps its own install; `FUJIMM_PATH`
   overrides for development.
3. **Automatic import is opt-in**, off by default. On insertion the app
   notifies with the card's state and a "Back up" action. When the setting
   is on, it imports but never ejects on its own.
4. **Interface in English and French**, English being the source language
   like the CLI; the app follows the Mac's language.
5. **Name:** FujimmBar, as a working name.
6. **`byDay` carries no `copied` or `failed`** (1.2.0). The panel asks "is
   this day safe?", and it asks that of a dry run; every key added to a
   contract is one that can never be removed. A real run's outcome is in the
   top-level counts and in `failures`.
7. **No `--by-day` flag** (1.2.0). The figures cost one pass over items
   already in memory, and a flag the app would always pass is not an option,
   it is the contract.
8. **Ship ad-hoc signed, unnotarized, no paid Apple account** (7 December).
   Supersedes the Developer ID plan; the consequences are decision 7 above.
9. **Phase 2 is one build.** Everything up to the live test through the panel,
   with automatic import and the French localisation explicitly droppable, so
   a long session still ends in something installable.

## Running the mockup

```bash
cd App
swift run FujimmBar                        # demo data, no card needed
swift run FujimmBar --live                 # the real fujimm and diskutil
swift run FujimmBar --probe --live         # print what the live engine sees
swift run FujimmBar --snapshot /tmp/shots  # every state on simulated glass, plus final.png
swift run FujimmBar --window-snapshot /tmp/shots  # every state through a real AppKit window
swift run GlassMenuDemo                    # the Weather replica
open Package.swift                         # Xcode, with #Preview canvases
```

The fujimm binary is looked up in `$FUJIMM_PATH`, the app bundle,
`~/.local/bin`, `/usr/local/bin` and `/opt/homebrew/bin`, because a GUI app
does not inherit the shell's `PATH`.
