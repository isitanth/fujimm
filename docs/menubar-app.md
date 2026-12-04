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

## Status: 3 December 2026

| | |
|---|---|
| CLI | **1.1.1** released (tag `v1.1.1`, `main` at `1b5f79c`). |
| Branch `phase-1-hygiene` | 2 commits on top of `main`, pushed, not merged: `8d7a1e3` stops linking CoreServices and DiskArbitration (nothing imports them), `88ceab0` install.sh preflight, honest `~/.local/bin` fallback, shadowing warning, `bash -n` in CI. |
| CI | **Red on `main` since `1b5f79c` (19 September).** That commit deleted `CHANGELOG.md`, and `HelpTests.testVersionMatchesTheChangelog` reads it to check `--version`. Every branch built on `main` inherits the failure, `swift test` included. To fix first in phase 1: restore the file, or give the test another source of truth. |
| App | Phase 0 done on `feature/menubar-app`: design kit, demo data, live engine for list and status, snapshot renderer, five candidate layouts (4 December). Import progress waits for CLI phase 1. |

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

## Candidate layouts (to choose from)

Five panels share one store, one engine and the same actions; only the
arrangement differs, so whichever is chosen becomes the app and the other
four are deleted. Switch between them with ⌘L in the panel, the Settings
picker, or `--layout a…e`. `swift run FujimmBar --snapshot <dir>` writes
`candidates.png`, the five side by side.

The jobs the panel has to do, in order of frequency:

1. **Is the card in the reader safe?** Answered on insertion, before anything else.
2. **Back it up**, then forget about it until it is done.
3. **Eject**, or mount and unmount any removable volume.
4. **Which days are on it, and which are already safe?** The calendar question.
5. Look at the shots before deciding (needs thumbnails, phase 3).

| | Layout | Answers first | Swipe | Strong at | Weak at |
|---|---|---|---|---|---|
| A | **Weather**: the first mockup | 1, then 4 | day strip, 5 days per page | everything visible at once, closest to the system look | tallest panel; days are small |
| B | **Calendar**: month grid | 4 | month to month | cards spanning weeks; backing up one day alone | needs `byDay` from the CLI to be useful |
| C | **Filmstrip**: one card per day | 5, 4 | day to day | the most photographic; per-day decisions | worthless without real thumbnails |
| D | **Essential**: one verdict, one ring | 1, 2 | card to card | insert → back up → eject in two clicks | browsing days |
| E | **Volumes**: Disk Utility shortcut | 3 | none | mounting and ejecting anything | backup detail is one level down |

**Per-day backup.** B and C add "Back up this day", which runs
`fujimm --since D --until D`. It is the reason a calendar is worth having:
import Monday's shots for a client now, the rest tonight. The CLI's eject
gate then refuses to eject (other days are still on the card), so a
single-day import never passes `--eject`.

**Swipe.** `SwipePager` (GlassMenuKit) is a paging horizontal `ScrollView`:
a two-finger trackpad swipe moves one page and snaps; chevrons and dots
serve a mouse. Checked so far: it lays out and opens on the right page in a
real AppKit window (`--window-snapshot`). Not yet checked by hand: the
swipe feel itself, in the menu bar panel.

A combination is possible and probably right: D's verdict as the top of the
panel, B's calendar or A's strip below it, E's volume rows in place of
"Other devices".

## Phases

**Phase 0: design and skeleton.** Done. `App/` package, GlassMenuKit,
Weather replica, FujimmBar on demo data, live list and status, snapshots.

**Phase 1: CLI, release 1.2.0.**
First make CI green again (see Status: the missing `CHANGELOG.md`). Then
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
- Notifications: card inserted (with its state), import finished or failed.
- String Catalog, English and French.
- CI job building `App/` on a macOS 26 runner.

**Phase 3: preview and automation.**
- "Latest shots" row: thumbnails from the card through ImageIO
  (`CGImageSourceCreateThumbnailAtIndex` reads the JPEG embedded in RAF
  without decoding the raw data) or QuickLook Thumbnailing.
- Opt-in automatic import when a known card is inserted.

## Open questions

1. Ship fujimm inside the app (version locked, recommended) or use the
   installed one (`~/.local/bin`)? The engine already looks in both.
2. Automatic import on insertion: opt-in, off by default?
3. App name: FujimmBar for now.
4. UI language: English like the CLI plus a French catalog, or French first?

## Running the mockup

```bash
cd App
swift run FujimmBar                        # demo data, no card needed
swift run FujimmBar --live                 # the real fujimm and diskutil
swift run FujimmBar --probe --live         # print what the live engine sees
swift run FujimmBar --snapshot /tmp/shots  # each layout and state as PNG, plus candidates.png
swift run FujimmBar --layout calendar      # open on one candidate (a…e)
swift run FujimmBar --window-snapshot /tmp/shots  # layouts through a real AppKit window
swift run GlassMenuDemo                    # the Weather replica
open Package.swift                         # Xcode, with #Preview canvases
```

The fujimm binary is looked up in `$FUJIMM_PATH`, the app bundle,
`~/.local/bin`, `/usr/local/bin` and `/opt/homebrew/bin`, because a GUI app
does not inherit the shell's `PATH`.
