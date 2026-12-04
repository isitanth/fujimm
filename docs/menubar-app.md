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
| CLI | **1.1.1** released (tag `v1.1.1`, `main` at `1b5f79c`). |
| Branch `phase-1-hygiene` | 3 commits on top of `main`, pushed, **CI green**, not merged: `8d7a1e3` stops linking CoreServices and DiskArbitration (nothing imports them), `88ceab0` install.sh preflight, honest `~/.local/bin` fallback, shadowing warning, `bash -n` in CI, `051589f` restores `CHANGELOG.md`. Next step: merge it into `main`. |
| CI | Red on `main` from `1b5f79c` (19 September) to now: that commit deleted `CHANGELOG.md`, which `HelpTests.testVersionMatchesTheChangelog` reads. Fixed on `phase-1-hygiene` (`051589f`, 34/34 tests on CI); `main` turns green when that branch is merged. |
| App | Phase 0 done on `feature/menubar-app`: design kit, demo data, live engine for list and status, snapshot renderer, final panel design (4 December). Import progress waits for CLI phase 1. |

With `--live`, the mockup runs fujimm and diskutil for real. Checked on
macOS 27.2 with fujimm 1.1.1 and **no card in the reader**: `--list --json`
is read correctly (no card) and removable volumes are listed through
diskutil. **Not yet exercised with a card**: the dry-run status, mount,
unmount, eject and import paths. That is the first thing to test in phase 1
(`swift run FujimmBar --probe --live` with a card inserted).

## Architecture

```
FujimmBar.app  (SwiftUI MenuBarExtra, window style, no Dock icon)
│
├── GlassMenuKit      panel components: design only, no fujimm knowledge
├── BarStore          state, refresh triggers, actions        (@Observable, main actor)
│
├── CLIEngine ──── Process ───▶ fujimm --list --json
│                               fujimm --dry-run --json --source <card> --dest <dir>
│                               fujimm --json [--verify] [--eject] [--progress ndjson]
│
└── DiskutilService ─ Process ─▶ diskutil list | info | mount | unmount | eject
                                 (phase 2: DiskArbitration callbacks)
```

Refresh triggers: NSWorkspace mount / unmount / rename notifications, the
panel opening, and a 20 s poll in live mode (unmounted media raises no
NSWorkspace notification; phase 2 replaces the poll with DiskArbitration).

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

**7. Distribution outside the Mac App Store.**
The App Sandbox would block running an external binary and mounting
volumes. Plan: Developer ID signing, notarization, the `fujimm` binary
embedded in the bundle and signed with the same identity. Reading a card
triggers the macOS prompt for access to removable volumes, attributed to the
app.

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
  calling app sees nothing until the final summary.

### Proposed for phase 1 (additive: schemaVersion stays 1)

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

- emitted on every file boundary and at most every ~100 ms within a file;
- `rate` in bytes per second, `eta` in seconds, both optional;
- SIGINT behaviour unchanged: partial file removed, summary printed, exit 130.

The app already decodes both (`CLIEngine.decode(line:)`, `DayBucket(entry:)`)
and detects `--progress` support from `--help`, so a 1.1.1 binary keeps
working with a frozen progress bar.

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
- **Dark glass.** The card is Liquid Glass tinted black at 42 %
  (`GlassMenuTheme.glassTint`) and the panel forces the dark appearance, so
  white text stays readable over any wallpaper, light or dark mode. Buttons
  are interactive glass on macOS 26 and later.
- **Safety is visible.** Eject is dimmed on the card and on the backup disk
  while an import runs; ejecting a card that is not fully backed up still
  asks first.
- **Per-day backup is one right-click away** on a day in the strip
  (`fujimm --since D --until D`), without adding a control to the strip.

How it was checked: `--snapshot` renders every state on simulated glass
(the wallpaper blurred and tinted in plain SwiftUI, since `ImageRenderer`
cannot draw real glass); `--window-snapshot` renders through a real AppKit
window, which is where the scroll-view pager is exercised (with glass off:
glass layers defeat `cacheDisplay`). Not checked: the real Liquid Glass on
screen and the swipe gesture by hand. Run `swift run FujimmBar` to see both.

## Phases

**Phase 0: design and skeleton.** Done. `App/` package, GlassMenuKit,
Weather replica, FujimmBar on demo data, live list and status, snapshots.

**Phase 1: CLI, release 1.2.0.**
CI is green again on `phase-1-hygiene` (CHANGELOG.md restored). Then
`byDay`, `--progress ndjson`, tests in `Tests/fujimmTests` (progress lines
parse, the summary is still the last line, exit codes unchanged, no progress
without the flag), `--help` and README. Run `swift test`.

**Phase 2: a real app.**
- `scripts/bundle-app.sh`: `swift build -c release`, then assemble
  `FujimmBar.app` (Info.plist with `LSUIElement`, bundle id, version), embed
  the fujimm binary in `Contents/MacOS`, sign (ad hoc locally, Developer ID
  for release).
- Login item with `SMAppService.mainApp`; Settings toggle wired.
- DiskArbitration session replacing the 20 s poll (disk appeared,
  disappeared, description changed).
- Notifications: card inserted (with its state and a Back up action),
  import finished or failed.
- Automatic import on insertion, opt-in, off by default.
- String Catalog, English and French.
- CI job building `App/` on a macOS 26 runner.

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
