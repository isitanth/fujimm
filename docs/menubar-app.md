# Fujimm, the menu bar app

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

## Status: 29 December 2026

**1.3.0 is built and tested on a Mac, on demo data. It has not been used with a
card in the reader, and on the real glass it has been photographed and filmed
rather than used.**
What is left is steps 3, 4 and 6 of `docs/claude-code/liquid-glass-finish.md`.

| | |
|---|---|
| Ran, on a Mac | On 28 and 29 December, macOS 27.3.1 and Xcode 27.3: both packages in debug and in release, without a warning; every test (62 for the CLI, 22 for the kit, 288 for the app, one of them skipped on purpose); and `scripts/fresh.sh` down to the DMG, with the icon compiled by `actool`. The bundle has not been installed. |
| Looked at | `--snapshot` and `--window-snapshot`, light and dark, on simulated glass: no card, a card backed up, in part, being copied, on its way out, with files left out, two cards, a volume in use, nothing mounted. Not drawn by either: a card that cannot be checked, an empty one, one being checked for the first time, the backup disk missing. `GlassMenuDemo` has not been looked at. |
| On the real glass | On 29 December, on demo data and over a made-up wallpaper: photographs of the nine states above, and a film of a card that mounts and unfolds, all of it light and dark. Two defects showed there and nowhere else, and both are fixed. The glass was drawn over the content, which could not be read ("Glass", below). And the whole panel jumped down when it grew, by more than 60 pt when a card unfolded, then glided back (`PanelHanging`). |
| Seen by the author | `--tune` on the real glass, for a couple of minutes on 26 December, with both defects in it. What was seen is still to be written down. |
| To look at | With the author's own eyes: the real glass over a real wallpaper, and whether the three motion values still hold there. A tile travelling between the zones, light and dark, and three in a row: what it crosses shows through it for a tenth of a second, until its face has formed; how dark that face is; and its captions, which lose their tint for about a third of a second while the spring settles, paler in dark and darker in light. The panel closing on a second press, on a press on another item, on another app, on Escape. The item lit exactly as long as the panel is open. The glyph in a real menu bar. |
| To do with a card | Everything the panel asks of a real volume: an import, Stop and resume, mount, unmount, eject, and a refusal with its reason. The copying itself is the CLI's, unchanged since 1.2.0 did it with a card (below). |

### 1.2.0, 11 December 2026

| | |
|---|---|
| CLI | **1.2.0**: `byDay` and `--progress ndjson`, 59 tests. Released on 11 December 2026 (PR #6), under the tag `v1.1.2`: there is no `v1.2.0`. |
| App | Phase 2 done: the bundle, install and DMG, the login item, DiskArbitration in place of the poll, notifications. The live test through the panel ran on 11 December and left the gaps listed below, which the author accepted for 1.2.0 the same day. Item 7 (automatic import, French) was dropped. `FujimmBarTests`: 98 tests. |
| CI | Both jobs, the CLI and the app, run on every push of `feature/menubar-bundle`. |

### Checked through the panel, 11 December 2026

macOS 27.2.1, the installed `/Applications/FujimmBar.app` (an ad-hoc build of
this branch), a 125 GB Fujifilm card named Untitled (exFAT) in the built-in SD
slot, holding 18 stills (RAF, 1.9 GB) from one shooting day, and an empty
`~/Documents/Fujifilm` as the destination. Everything in this table was seen
in the app's own log (`subsystem == "com.isitanth.FujimmBar"`) or in captures
of its panel window:

| | |
|---|---|
| Login item | First read: `notFound` (a build the system had not seen). Toggle on: `register` ok, then `enabled`, and FujimmBar listed once in System Settings > General > Login Items. After a rebuild and a reinstall to the same path: still `enabled`, still listed once, with no stale entry and no duplicate. Toggle off: `unregister` ok, then `notRegistered`, and the entry gone at once. |
| Insertion | DiskWatcher's `appeared disk4s1` came about 100 ms before NSWorkspace's mount notification. The first refresh was NSWorkspace's; DiskWatcher's ran as the queued pass. |
| Notifications | Authorization was asked at the first notification, not at launch, and granted. "Fujifilm card inserted · Untitled · Not backed up · 18 files · 1.9 GB", with Back up. A click on it opened the panel, which stayed open, so `MenuBarPanel` needed no change. After the import: "Import finished · Untitled, Dec 11 · Copied 18 files · 1.9 GB · 7s". (Quoted in English formatting: the test Mac's French locale printed the date and the sizes the French way, as the panel does.) A relaunch with the card already in the reader announced nothing, as the insertion rule says. |
| Import and progress bar | The single-day backup from the day strip's context menu, which on a one-day card copies the same files as the whole card: the bar moved, 5 % at 2/18 (248 MB/s), 73 % at 13/18 (251 MB/s), then "Backed up · 100 %" and the day ticked. 18 files, 1.9 GB, in 7 s. A `.part` existed while each file copied; none was left. This is the first time `--progress ndjson` drove a real bar. |
| Eject alert | The panel's Eject on the card, not backed up: the app's alert ("Untitled holds files that are not backed up.", Back Up First / Eject Anyway / Cancel). Cancel left the card mounted. |
| Launch refresh | Found by this test: launched with no removable disk attached, the app logged the DiskArbitration replay (internal volumes only, all ignored) and then no refresh at all. Fixed in `7d75958`: the replay always ends in one refresh. Seen after the fix with the card attached; the no-disk case after the fix was not relaunched. |

Not checked through the panel, because nothing in the app's log or captures
shows them having run. On 11 December 2026 the author accepted these gaps for
the 1.2.0 release: 1.2.0 ships with them unverified through the panel, covered
only as each entry says.

- **Stop mid-import, then resume.** The whole card copied in 7 s and Stop was
  not reached. The CLI side (exit 130, the partial file removed, a re-run
  resumes) was checked on 7 December.
- **The CLI's eject gate through the panel**, either branch. "Eject after a
  clean import" was never saved as on. The gate itself was checked through
  the binary on 7 December.
- **An unmounted card pulled out of the reader**, the case only DiskArbitration
  sees, was not done with the card. It was done with a disk image on 8
  December: unmounted, then detached, it raised only DiskWatcher callbacks and
  a DiskWatcher refresh, and no NSWorkspace event.
- **Mount and unmount from the panel**, and its Eject on a fully backed-up card
  (which ejects at once, without the alert).
- **The day strip's swipe and chevrons.** The card held one day, so there was
  nothing to page, and the demo data was not exercised either.
- **"Back up" from the insertion notification**, and the "Import incomplete" and
  "Import failed" notifications, which are covered by `NotificationTests` only.
- **The removable-volume prompt.** It is not in the TCC log for this build, and
  whether it appeared is not known. Decision 7's note is unchanged.

Found by the phase 2 review and fixed on 25 December: the app ignored
`unknownExtensions`, so a card that held files fujimm does not copy read as
"Backed up" and its Eject skipped the alert. See "Two zones", "100 % means the
card can be formatted".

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
| Unmount / mount | Round-trips through `diskutil <id>`. Unmounted, the card leaves `--list` entirely and the panel sees a device with no mount point — which is the state it offers "Mount" from, and why the 20 s poll existed: an unmounted volume raises no NSWorkspace notification. Phase 2 replaced the poll with DiskArbitration. |
| The read-only promise | A manifest of all 125 entries on the card — path, size, mtime — is identical before and after an interrupted import, a full one, two skip-only runs and a `--verify` pass. |
| Deep check | `--verify` re-read the card and found all 8 copies hash-identical, in 38 s. |

Two gaps were left that day. The 11 December run above closed the second and
only touched the first:

- **The card held no stills**, so the live run exercised the video mtime path
  and not EXIF `DateTimeOriginal`. The 11 December card held stills (RAF), but
  their EXIF date and their mtime fall on the same day, so it does not tell
  the two paths apart. EXIF dating is still covered by the test suite only.
- **The import was driven through the binary, not through the panel.** On 11
  December the panel's own import (`CLIEngine.importCard` streaming into the
  progress bar) ran against a card.

Before a card is to hand, a stand-in gets the dry-run status path but nothing
else: make a Fujifilm-shaped tree into a disk image and attach it **without**
`-nobrowse`, or `Volumes.detectCards` skips it as a hidden volume (it passes
`.skipHiddenVolumes` to `mountedVolumeURLs`) while `--source` reads it
happily. Mount, unmount and eject cannot be rehearsed that way at all:
`DiskutilService` filters out `BusProtocol == "Disk Image"` on purpose, so
such a volume pairs with no device and `--probe` prints `disk=?` for it.

## Architecture

```
Fujimm.app  (SwiftUI app, status item + glass panel via MenuBarPanel, no Dock icon)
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

Refresh triggers, each logged with its source (`/usr/bin/log show --predicate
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
- **Settings**: saving the destination, Verify or "Eject after a clean
  import".
- Demo mode has no watcher: it refreshes once at launch and on the triggers
  above. So does live mode in the one case where no DiskArbitration session
  can be made (`DASessionCreate` fails): NSWorkspace still reports mounts,
  only unmounted media goes unseen.

Notifications (UserNotifications, the bundled app only), one per event:

- **A Fujifilm card was inserted**, with its backup state, and a "Back up"
  action when the panel would offer one. What counts as an insertion
  (`InsertionTracker`):
  - a card is known by its *volume UUID from DiskArbitration*
    (`kDADiskDescriptionVolumeUUIDKey`), matched to the card by mount point
    the way every refresh matches devices — not by anything the CLI says;
  - the notification goes out only once that card's dry run has given a
    state, and once per insertion;
  - the UUID is forgotten as soon as DiskArbitration reports the disk gone,
    so unmounting and mounting again is not an insertion, and taking the
    card out and putting it back is, however quickly;
  - a card pulled out during the refresh that would have announced it is
    not announced;
  - **a card already in the reader at the first successful refresh after
    launch** (at login, after an install) **is not an insertion**: that
    refresh seeds the known UUIDs and announces nothing.
- **An import finished**, with its figures, or **failed**, with its reason:
  for exit 3 the summary's failures and unreadable folders (the count and the
  first reason), for exit 2 fujimm's stderr (its reason and the indented
  detail under it, such as the space needed). A Stop the user pressed is not
  a failure and sends nothing; an exit 130 the panel did not ask for (fujimm
  interrupted from outside) is "Import interrupted".

Authorization is asked the first time a notification would be sent, never at
launch; a refusal sends nothing more. While the question is unanswered, a
later notice replaces an earlier one with the same id rather than queueing
behind it. A click opens the panel; "Back up" starts the panel's own import
through `BarStore`, under the panel's own conditions. When it cannot start
(the card is backed up or gone, another import runs, or a volume it needs is on
its way out) it opens the panel instead, and when its click is what launched the
app it waits for the first refresh to list the card. Without an app bundle
(swift run, `--probe`, the test runner) `UNUserNotificationCenter.current()`
would kill the process, so there the notifier is one that sends nothing.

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
re-inserting the card. The panel offers both: Unmount on what is mounted, Eject
on what is not, and Eject in a right click everywhere.

**5. "Backed up" means what fujimm's skip rule means.**
A file counts as backed up when a file of the same size and date (within the 2
seconds exFAT rounds to), with the same first and last 64 KB, sits at the path
fujimm would write (or one with the same SHA-256 under `--verify`). Consequences
worth knowing:
- files moved or renamed inside the backup folder, or imported with another
  `--dest`, `--date-format` or `--flat`, read as *not* backed up;
- the normal check is fast (128 KB of each file); **Deep check** adds `--verify`
  and reads the whole card, so it takes minutes on a full card;
- only the card's DCIM folder is looked at, and in it neither hidden folders nor
  PRIVATE, MISC, UPD and FFDB (`Formats.ignoredDirectories`). What another camera
  wrote there, or elsewhere on the card, is not counted.

**6. Ejecting a card that is not fully backed up asks first.**
Same reasoning as the CLI's eject gate: eject is the step right before
formatting in camera. Files fujimm does not copy and folders it could not read
count, as they do for the gate, and a card that is already unmounted is asked
about too, from what its last check said (`EjectQuestion`). "Eject after a clean
import" passes `--eject`, so the CLI's own gate decides.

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
  `xattr -dr com.apple.quarantine /Applications/Fujimm.app`. Disabling SIP
  does not help with this: SIP and the quarantine attribute are separate
  mechanisms.
- **Every rebuild re-asks for removable-volume access.** TCC keys its grant to
  the code signature, and an ad-hoc signature's designated requirement pins
  the cdhash, so a new build is a different app as far as TCC is concerned.
  Acceptable for a tool whose user rebuilds it himself; it will look like a
  bug to anyone who does not know.
- **No automatic updates.** Sparkle wants a signed feed; downloads are manual.

Reading a card triggers the macOS prompt for access to removable volumes,
attributed to the app.

**8. Toolchain: macOS 27 and nothing older.**
*Revised 25 December 2026.* Swift 6 language mode, tools 6.4 (Xcode 27). The
panel is opened by an API of that release, and the menu bar draws its items in
its own process from that release on, so an older system would need another
lifecycle as well as another look. One minimum means one of each: no
`#if compiler`, no `#available`, nothing that only runs on machines nobody here
has. The CLI keeps macOS 13.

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

Three details that are contract and easy to lose:

- **`byDay.planned` is everything of that day the run did not put at the
  destination**, which is not the same as the top-level `planned` split by day
  in every mode. In a dry run it is exactly that, and a clean run reports 0
  everywhere; but a run that failed or was interrupted reports what is still on
  the card, files it never reached included. Had `planned` stayed "the top-level
  key, split", an interrupted import would have handed a caller a document
  claiming every day was safe. `skipped` *is* the top-level `skipped` split by
  day.
- **In a dry run, a name clash is in neither.** The file is not at the
  destination and would be copied beside the one that has its name; only the
  top-level `renamed` counts it, and since 1.3.0 `renamedBytes`. So after a dry
  run a day is safe once `skipped` reaches its number of files, and that is what
  `DayBucket.init(entry:)` reads. In 1.2.0 it read `planned == 0`, and ticked a
  day of another camera's photographs that were nowhere in the backup.
- **`bytes` is every scanned byte of that day**, planned or already there;
  `plannedBytes` is the planned subtotal.

The app decodes both (`CLIEngine.decode(line:)`, `DayBucket(entry:)`) and
detects `--progress` support from `--help`, so a 1.1.1 binary keeps working
with a frozen progress bar. `swift run FujimmBar --probe --live` prints each
day's state, which is the quickest way to see whether the fujimm it found is
new enough: against 1.1.1 every day reads "Not checked".

### Added in 1.3.0 (additive: schemaVersion stays 1)

`nothing-to-import` also carries `unreadable` and `unknownExtensions`, with the
meaning they have in the summary. A card that holds only files fujimm does not
copy gives that document, and without them it was indistinguishable from an
empty card, which the panel ejects without a question. A binary that does not
write them reads as before.

Every progress line also carries `skipped` and `bytesSkipped`, the files passed
over so far because the destination has them, and their bytes:

```json
{"event":"progress","index":161,"total":245,"skipped":101,"file":"2026-08-05/Photos/DSCF6892.RAF","bytesDone":13070000000,"bytesTotal":22250000000,"bytesSkipped":9650000000,"rate":123700000,"eta":74}
```

- `index` and `bytesDone` go past those files like past any other, as they
  always have, so without the two keys nobody can tell how much was copied. The
  panel took them for copied: a card half saved read 100 % half way through;
- `rate` is the speed of the copying alone. It counted the files passed over,
  and an import that resumed started at several GB/s with nothing left to wait
  for;
- fujimm finds out file by file what the destination has, so `eta` takes every
  file it has not reached yet for one to copy.

And the summary carries `renamedBytes`, the size of the files in `renamed`.

The panel is about the files to copy: `CLIEngine` takes off what a line says was
passed over, and `ImportProgress.limited(to:)` what the last dry run says will
be. That is a figure for the whole card: when a single day is copied, its files
that are already saved count as left to copy until fujimm comes to them. A line
without the two keys is left out, so with a 1.2.0 binary the bar waits for the
end.

`RealFujimmTests` holds the app against the real command, on folders made up for
it: what the other tests know of fujimm's output is written by hand.
`scripts/fresh.sh` and CI give it the fujimm they have just built.

## Two zones (25 December 2026)

What is mounted is above, what is not is below. Every volume, whatever kind it
is, is in the zone its own state puts it in, and travels to the other when
that state changes.

```
┌──────────────────────────────────────────┐
│ Mounted                          (↻) (…) │  one Liquid Glass surface
│  ▣ Untitled                   (Unmount)  │
│    Fujifilm card · 22 of 128 GB          │
│    41 % saved                 13 GB left │  a mounted card unfolds
│    ▬▬▬▬▬▬▬───────────────      (Back up) │  (import: accent bar, Stop)
│    144 files to copy to Samsung T7       │  (import: file, rate; or why not)
│    ───────────────────────────────────   │
│    19 Jul  27 Jul  3 Aug   4 Aug   5 Aug │  days, five per page, swipe;
│      ✓       ✓       ✓       ◐       ◌   │  right-click a day: that day
│   3.1 GB  142 MB  3 GB   2.7 GB  12 GB   │
│  ▤ Samsung T7                 (Unmount)  │  any other volume is one row
│    Backup disk · 612 GB free             │
└──────────────────────────────────────────┘
┌──────────────────────────────────────────┐  8 pt apart
│ Not mounted                              │
│  ▢ NO NAME                    (Mount) ⏏  │  outline glyph, Eject here
│    Card · 98 % saved                     │  what was last known of it
└──────────────────────────────────────────┘
```

**The rules behind it**

- **State places, kind does not.** The zone answers "can I read it now?" for a
  card, a disk or a stick alike, so the action follows: Unmount above, Mount
  below, each leading to the other zone. Eject is below, where it finishes
  the job, and in a right click everywhere.
- **A tile moves when macOS says so**, not when the button is pressed. Until
  then it stays put with a spinner (`BarStore.pending`); if the answer is no,
  it stays put and says why (`BarStore.problems`: "Not unmounted: in use by
  Photos"). Nothing on screen is ever ahead of the disk.
- **A copy and its volumes wait for each other.** Back up is off while the card
  or the backup disk is on its way out. While a copy runs, Unmount and Eject are
  off for both, until fujimm has exited: after a Stop it may still have a file
  to finish, and one stuck on a dead reader holds them until the app is quit.
  Eject takes the whole disk, so it is off for the disk's other volumes too.
  This is one rule, `BarStore.isCut`. The buttons read it, through `canBackUp`,
  `canStartImport` and `isBusy`; `startImport` and `perform` obey it, because the
  question before Eject can be answered after a copy has started behind it. The
  panel then opens on what is going on. An unmount asked in Finder is not the
  app's to refuse.
- **One thing unfolds.** Only a mounted camera card has a backup to talk
  about, so only that tile is tall. Unmounted, it folds to one line and keeps
  its percentage. With more than two cards mounted the days are folded away,
  so that the panel fits a laptop's screen.
- **100 % means the card can be formatted.** The percentage counts every file
  in the card's DCIM folder, the ones fujimm does not copy included (decision 5
  has the folders it skips), and is rounded down. A copy carries it on from
  where it was, to 99 at most: 100 is for the check that follows to say. A card
  whose only missing files are of a type fujimm does not copy is a state of its
  own (`BackupState.backedUpExcept`): orange, "3 files left out", the types
  named, never the tick in the menu bar, and a question before Eject.
- **Without the backup disk, nothing is judged.** When the destination is on a
  volume that is not mounted, the cards keep what was known of them, Back up is
  disabled and the caption says "Samsung T7 is not mounted". Compared with a
  folder that is not there, every card would read 0 %, so a check that ends
  after the disk has left says nothing.
- **What is known of a card is about one backup folder.** When the folder
  changes it is forgotten, also for a card that is not mounted and cannot be
  compared with the new one: Eject asks about it again.
- **What is known of a card ends when it leaves the reader.** The next one is
  "Untitled" too, mounted at the same path, often with the same BSD name, and
  the same card comes back from the camera with other files. If a listing sees
  only the result (the Mac slept through the change), the card is checked
  afresh; without the backup disk it says it cannot be, and never "Backed up".
  DiskWatcher counts how many disks have had each BSD name, and
  `RemovableDevice.isStill` compares. The volume UUID alone would not do: it is
  the serial number the card was formatted with, and two can have the same. The
  answer to the question before Eject counts only for the card it was asked
  about; with another in its place the panel opens. A dry run reads whatever is
  at the path by the time it starts: when something else moved before it ended,
  or the card has left by then, what it says is shown until the listing that
  follows and never remembered. Unmount pressed meanwhile changes nothing: a
  card that is still there when the dry run ends has been read whole.
- **Commands are behind one button** (…): backup folder ⌘O, settings ⌘, and
  quit ⌘Q. Their shortcuts work whenever the panel is open.

**Glass**

- Two surfaces, and nothing else is glass. Apple keeps Liquid Glass for the
  layer that floats, and asks for fills and vibrancy on top of it, not more
  glass (HIG, Materials; WWDC25, "Meet Liquid Glass"). Before this,
  `glassEffect` was called from six places, buttons included. In the kit,
  `GlassSurface` is now the only one; buttons are `PanelButtonStyle`, on the
  system's fills.
- Glass goes *behind* the content. Wrapped around it, it recolours the green
  and the orange that say what state a card is in.
- And in a layer that holds nothing else. A `GlassEffectContainer` draws its
  glass over whatever else is in it, blurred past reading. So a view says where
  it wants glass (`glassPiece`), and `glassLayer` draws all of it behind the
  board, in one container, where the pieces can still flow into each other.
- The panel follows the system's appearance, light or dark, and the user's
  glass setting: untinted, no forced dark. Text is primary or secondary only;
  state colours are on bars and symbols, and every one of them is also said
  in words.
- 22 pt corners, tiles 6 pt in with 16 pt corners: concentric.

**Motion** (`PanelMotion`, all of it in one place)

- `ZoneBoard` keeps each volume as one view for as long as it is listed, and
  one layout places everything, so a move is a view going from one place to
  another: a spring of 0.5 s with a bounce of 0.32, which can be retargeted at
  any moment. The two surfaces resize on the same spring.
- On its way a tile is a drop of the same glass with a frosted face, over the
  tiles it crosses. How far it already flows into a surface is `fusion`, 18 pt.
  At rest that reach stays under the gap (8 pt) whatever `fusion` says, so the
  zones are two surfaces; above it, they join for the length of a trip.
- The author chose these three numbers on the prototype, on 26 December 2026.
  Its glass is simulated, so the real one has the last word:
  `swift run FujimmBar --tune` holds the panel open on demo data, keeps two
  volumes going back and forth, and puts the three on sliders. Nothing is
  saved, and it never touches a real volume; the values that win are written in
  `PanelMotion`.
- Reduce Motion: a short crossfade, nothing crosses the panel.
- Only what changes while the panel is open moves. What changed while it was
  closed is simply how it opens (`EnvironmentValues.isPanelOpen`).
- The window grows at once and shrinks a second later, or it would cut the
  surfaces still on their way (`PanelPlacement.height`).

**Opening and closing** (`MenuBarPanel`)

- macOS 27's expanded interface session (`NSStatusItem.expandedInterfaceDelegate`)
  opens the panel: the menu bar, which now draws the items itself, lights the
  item and ends the session when another item is pressed. Before this the panel
  used the button's action and `highlight(_:)`. With the item drawn outside the
  app, a second press on it can arrive first as a press elsewhere, which closes
  the panel, and then as the action, which opens it again.
- What the menu bar leaves to the app is what happens elsewhere: a press in
  another window, another app coming forward, Escape, a change of screens.
  Those close the panel and cancel the session, or the item would stay lit.
- Only the menu bar can begin a session. Opened from a notification, the panel
  has none and the item is not lit; everything else is the same.

**Accessibility.** Each tile is a container named after its volume; the actions
say which volume they are about; a move is announced ("Untitled mounted"); a day
reads as one phrase; the figures are read once, not the bar beside them. Buttons
gain a border under Increase Contrast.

**What it replaced.** The design of 4 December (one dark glass card: header, card
platter with capacity and state chips, folding "Other volumes", three command
rows), itself chosen from five candidates (commit `25716b8`). What it kept from
there: the strip of days, one row anatomy for every volume, one right click to
back up a single day.

How it is checked: `--snapshot` renders every state in light and dark on
simulated glass (`ImageRenderer` cannot draw the real one); `--window-snapshot`
goes through a real AppKit window, which is where the pager is exercised. The
real panel is checked on screen with `GLASSMENU_OPEN_PANEL=1 swift run
FujimmBar`, which opens it at launch so that `screencapture -l <window>` can
capture it, with the display awake. Do it after any change to what lies on
what: on simulated glass an unreadable panel looked right in every picture.
`ZoneBoardGlassTests` reads that order from the layers of a real window. The
geometry, the dismissal rules, the store and every word are covered by
`GlassMenuKitTests` and `FujimmBarTests`.

## Menu bar glyph (15 December 2026)

The status item shows an animated portrait SD card instead of the SF Symbol
it showed until 1.2.0. The brief is `design/icon/carte-v2/brief/states.md`, the
rules are MR9 to MR20 of `design/icon/carte-v2/research/motion.md`, and the
drawing is the `2-native` mockup. `design/icon`, where the icon and the glyph
were worked out, is not in the published repository. Not yet seen in a real
menu bar: the probe of motion.md's blocker B2 (energy, the highlighted look, the
clock during menu tracking) waits for the author.

### Where the frames come from

The frames are rendered at build time, never at run time:
`scripts/menubar-glyph.mjs` reads a variant's `motion.json` and its SVGs,
renders every still and frame at 18 and 36 px with CoreSVG (the motion
bench's engine), and writes them as two PNG atlases embedded in
`App/Sources/FujimmBar/Glyph/GlyphFrames.generated.swift`, with an index of
the stills and animations. `GlyphLibrary` turns them into cached 18 x 18 pt
template images.

The file in the tree comes from the 2-native mockup's second round (16
December 2026, the final design): 20 stills, 10 animations in 55 frame
lists, 839 frames, which render to 408 distinct cells. It weighs 128.5 KB
and compiles in about 0.1 s on its own (0.3 s optimised). Every shipped
frame was compared with svg2png's render of the SVG it came from, at 18 and
36 px, decoded through `GlyphLibrary`: 1718 renders, 0 pixels differ.
After the designers revise the mockup, from the repository root:

```bash
node scripts/menubar-glyph.mjs design/icon/carte-v2/mockups/2-native
cd App && swift test
# optional: the file in the tree matches what the generator makes now
# (the variant path is read from the repository root)
FUJIMM_GLYPH_VARIANT=design/icon/carte-v2/mockups/2-native swift test --filter testTheGeneratedFileMatchesTheGenerator
```

The tests check the contract on the decoded pixels (every state and step has
a still, each one-shot ends on its target still from every origin, the loop
starts on its state's still), the frame budget of MR19 (30 frames a
one-shot, 50 a loop; the generator only warns), and that every origin the
contract lists has its frames. An event carries one frame list per state it
can start from (motion.json's `origin`, `origins` and `target`, the
amendment of 16 December 2026 at the end of states.md); the generator
refuses a `target` that is not the one the app lands on. The 2-native
export draws all 55, so only the starts the contract leaves out (`error`
from `copied`, `empty`, `incomplete` or `not-mounted`, for instance) take
the fallback below. An event listed with `"frames": []`, the brief's "no
animation, switch directly", is a cut from any origin; the generator
refuses `origins` beside it, and the tests ask it for no frames.

The generator writes nothing on bad input (exit 2, an `--out` it cannot
write included), on a tool failure (3), or when interrupted (128 plus the
signal, 130 for Ctrl-C), and removes its temporary folder in every case.
The header's regenerate command names each path from the repository root,
or in full when it lies outside, quoted for the shell.

### The pieces

| | |
|---|---|
| `GlyphState`, `GlyphSummary` (`Glyph/GlyphState.swift`) | The nine states, and the one the glyph shows, derived from the store. |
| `GlyphEvent`, `GlyphPlan` (same file) | The brief's event table, and what a run of changes draws. |
| `GlyphOutcomes` (`Store/Events.swift`) | What the glyph keeps of how an import ended. |
| `KnownVolumes`, `VolumeRole` (`Store/KnownVolumes.swift`) | Which volumes fujimm listed as cards the last time they were mounted: what the panel and the glyph call a card waiting to be mounted, and what fujimm last said of it. |
| `GlyphDirector` (`Glyph/GlyphDirector.swift`) | The timing rules, Reduce Motion, visibility, the description. Its clock is injected, so the rules are unit-tested without waiting. |
| `MenuBarGlyph`, `GlyphRenderer` (`Glyph/MenuBarGlyph.swift`) | Follows the store, Reduce Motion and the item's visibility; draws the director's commands with `StatusItemPlayer` into `MenuBarPanel.setImage`. |
| `StatusItemPlayer`, `MenuBarPanel` (GlassMenuKit) | Frames on the item, one clock only while something moves; the item's label, tooltip and visibility, and whether the panel is open. No fujimm types. |
| `GlyphRecording` (`Glyph/GlyphRecording.swift`) | The director, renderer and player on a simulated clock, for `--glyph-snapshot` and the tests. |

All the wording is in `Views/Presentation.swift`. The app decides nothing
about imports here: a card's state is its `BackupState`, read one to one,
and an import's end is its `ImportOutcome`.

### States, and which one shows

| State | From |
|---|---|
| `no-card` | No card, and no device waiting to be mounted that could be one |
| `not-mounted` | A device under "Not mounted" that the panel calls a card; or, with no card at all, one it cannot tell from a card (below) |
| `checking` | `BackupState.checking` or `.unknown` |
| `to-back-up` | `.notBackedUp` or `.partial`; also right after a Stop |
| `copying` | `.importing`, at the byte fraction rounded down to a 10 % step, so 100 % shows only when the copy is complete |
| `copied` | `.backedUp`; also right after an import that exited 0 and left nothing behind |
| `empty` | `.empty` |
| `incomplete` | The last import exited 3, or 130 without a Stop from the panel; or `.backedUpExcept`: everything fujimm copies is saved and the card also holds files it does not |
| `error` | The last import failed (exit 2, fujimm missing, unreadable output), or `.failed` (the dry run failed) |

One card shows its own state. Several show the most urgent, in the brief's
order: `copying`, `error`, `incomplete`, `to-back-up`, `checking`,
`not-mounted`, `copied`, `empty`, `no-card`.

**What counts as a card not mounted.** A mounted volume is a card when
`fujimm --list` lists it. A volume that is not mounted cannot be asked:
diskutil gives its bus and its size, and whether it holds a DCIM folder is
fujimm's to read once it is mounted. So the app remembers, for each volume
still attached (by DiskArbitration's volume UUID when it has one, by its BSD
identifier otherwise, as in demo mode), whether fujimm listed it the last
time it was mounted (`KnownVolumes`), and each device the panel offers
to mount is one of three things:

- **A card**: fujimm listed it the last time it was mounted (a card the user
  unmounted from the panel), or the app has not seen it mounted and it sits
  in an SD slot (bus "Secure Digital": the built-in reader). The panel calls
  it a card ("Card · 41 % saved") and shows the SD card symbol; the glyph
  counts it like any card, so it can show `not-mounted` over a `copied` card,
  and two of them turn the event animations off (MR13).
- **Not a card**: it was mounted and fujimm did not list it (the backup
  disk, unmounted). The glyph ignores it.
- **Unknown**: not in an SD slot (on USB, say) and never seen mounted, such
  as a disk that was already unmounted when the app started. A card in a USB reader and a
  backup disk look the same until they mount: the panel gives its bus and its
  size and no more. The glyph shows `not-mounted` for it only when there is no card at all
  (with nothing better to say, it says what the panel offers: Mount), and
  as one card however many there are. Next to a card, mounted or waiting,
  it counts for nothing: it never pins the glyph to `not-mounted` over a
  card's own state, and never turns the event animations off. Shown, it is
  a stand-in, not a card the app knows of (`GlyphSummary.Detail.standIn`):
  the glyph says "fujimm, volume not mounted", and plays around it only the
  events that are certain (Events, below).

A volume that is ejected or pulled out is forgotten, so one that comes back
starts unknown (or a card, in the SD slot) until it mounts.

### Sticky outcomes (what the glyph keeps of an import's end)

BarStore remembers how the last import on each card ended, by volume UUID
(live mode) or card path (`GlyphOutcomes`):

- **The glyph follows the exit code at once** when an import ends: exit 0
  is `copied` (`incomplete` when its summary lists files fujimm does not
  copy), exit 3 and an interruption from outside are `incomplete`, a
  failure is `error`, a Stop is `to-back-up`. BarStore puts the card in
  `checking` for the dry run that follows; the kept outcome hides it, so the
  glyph **never replays `checking` after an import** (MR12).
- `copied` and `to-back-up` give way as soon as that dry run answers. If it
  disagrees (one day copied on a card with other days left), the glyph
  switches to the card's own state without an animation.
- **`incomplete` and `error` stay** until the user has looked: the panel
  opens (they then give way at the card's next dry run, the one the panel's
  refresh runs), a new import starts on that card, or the card goes
  (unmounted, ejected, pulled out).
- **A card goes when a refresh no longer lists it.** DiskArbitration reports
  a card pulled out at once, and the refresh that drops it from the list
  takes its `diskutil` calls first; until then the glyph keeps the outcome,
  so the card leaves from it (`eject` from `error`, not from the dry run's
  `to-back-up`). A card that comes back before that refresh starts afresh.
- **An outcome that arrives while the panel is open has been seen**: it
  shows at once, then gives way when the card's next dry run answers, as
  `copied` does. BarStore asks `MenuBarPanel.isOpen` as the import ends.
- The glyph is not touched before the first successful refresh after
  launch, and that refresh is shown without an animation: a card already in
  the reader did not just arrive.

### Events

Exactly the brief's table (`GlyphEvent.between`): `no-card` to `checking`
is `insert`; `not-mounted` to `checking` is `mount`; any mounted state to
`not-mounted` is `unmount`; any card state to `no-card` is `eject`;
`to-back-up`, `incomplete` or `error` to `copying` is `copy-start`;
`copying` to `copied` is `done`, to `incomplete` is `incomplete`, to
`to-back-up` is `stop`; anything to `error` is `error`; `checking` that
holds runs `check-loop`. Any other change (`checking` to `to-back-up`, a
progress step, `copied` to `checking`) has no animation of its own.

**Around the stand-in** (an unknown volume shown as `not-mounted` when there
is no card), the table, which is about cards, plays only what is certain,
since the stand-in may be the backup disk (`GlyphEvent.between(_:_:standIn:)`):
the last card leaving with only the stand-in left is `eject`, then a switch
to `not-mounted`, not `unmount`; the stand-in giving way to `no-card` (the
disk was mounted and is not a card, or went) is a plain switch, not
`eject`. From the stand-in, `checking` is still `mount`, the panel's own
offer for it, and `error` is `error`.

An event's frames are the library's frames from the still on screen: a
retry after an incomplete import plays `copy-start` from `incomplete`, an
error at 70 % plays `error` from `copying@p070`, an eject from an
unmounted card plays `eject` from `not-mounted`. An origin without a frame
list falls back to a 0.2 s crossfade from what is on screen to the target
still; an event listed with no frames at all is a cut. `done` always starts
from 100 %: exit 0 means the copy is complete, and the last progress line
rarely says so.

### Timing rules (`GlyphDirector`)

- **Windows.** A change that plays an event, or a progress step, is drawn
  once it has held 0.25 s; a plain switch once it has held 0.3 s. Changes
  inside the window coalesce and only the last is drawn, so a state that
  lasts less than 0.3 s is never drawn on its own (MR12, MR13). Under a
  stream of changes faster than the window (a fast copy's steps), the latest
  is drawn at least once a second.
- **A run of changes** plays its last event, then switches to where it
  ended: a dry run that answers in 50 ms after an insertion still plays
  `insert`, then settles on the card's state; a copy that fails at once
  plays `error`, not `copy-start`.
- **While a one-shot plays** (MR11, with no jump): a switch waits for it to
  land; so do an event whose frames start where it lands and an event with
  no animation at all; an event with no frames from there crossfades from
  the frame on screen at once.
- **A loop** is left at once: a switch fades from its frame; an event first
  fades back to the still its frames start from, then plays.
- **`check-loop`** starts only once `checking` has held 0.3 s and nothing
  else runs, so after `insert` lands when the check is still going.
- **Two cards or more:** no event animation, every change is a 0.2 s
  crossfade (MR13). `check-loop` still runs while the glyph shows `checking`.
- **Progress** redraws only when the visible 10 % step changes, never at the
  CLI's line rate, as an instant swap.

### Reduce Motion, visibility, energy

- **Reduce Motion** (`NSWorkspace.accessibilityDisplayShouldReduceMotion`,
  followed live): each one-shot does what motion.json's `reduceMotion` says
  (`instant`, or a crossfade of at most 0.25 s; the 2-native export says
  crossfade for all of them); loops do not run; progress steps still update.
  Turned on mid-animation, the glyph jumps to where it was going. The
  panel's own pulsing icons do not follow it yet.
- **Not visible:** while the displays sleep, the user's session is switched
  out, or the item's window is occluded (`MenuBarPanel.isItemVisible`),
  every change is shown as a still at once and no clock runs (MR16), and the
  count of cards keeps up, so the next change still knows whether it may
  play its event (MR13). Whether the status item's window reports occlusion
  when the menu bar hides is not verified; until it says otherwise the item
  counts as visible.
- **Energy:** the player runs one 25 fps Timer only while something moves
  (4 ms tolerance, common run loop modes); the director runs one one-shot
  Timer only while a window or the loop's start is pending. BarStore holds
  a `.userInitiated` activity for the length of an import, so App Nap does
  not throttle the run or the clock.

### Accessibility

One description per state, set on the button as its accessibility label
and tooltip when the glyph changes, never per frame (MR17), in the panel's
words: "fujimm, no card", "fujimm, card not mounted" ("fujimm, volume not
mounted" for the stand-in), "fujimm, checking card", "fujimm, card not
backed up" or "partly backed up", "fujimm, importing, 40 percent" (each
10 % step), "fujimm, card backed up", "fujimm, nothing to import on the
card", "fujimm, import incomplete", "fujimm, import failed" or "fujimm,
card could not be checked". Several cards say how many: "fujimm, 2 cards,
importing, 40 percent". No accessibility announcement is posted for an
import's end: the notification already says it.

### Demo mode, and how it is checked

`--glyph-demo` (or `FUJIMM_GLYPH_DEMO=1`, for the bundled app:
`FUJIMM_GLYPH_DEMO=1 /Applications/Fujimm.app/Contents/MacOS/FujimmBar`)
plays the brief's two storyboards in a loop in the real status item, through
the real director, whatever the cards, and with Reduce Motion as the system
has it (the brief's third storyboard is the same with the setting on). Never
on by default. The panel works as usual meanwhile.

Offline, `swift run FujimmBar --glyph-snapshot <dir>` writes, next to the
stills, the strips and the contact sheet, `storyboards/`: both storyboards,
with and without Reduce Motion, as every image the status item would
receive with its time, from the director, renderer and player on a
simulated clock. `swift run FujimmBar --probe [--live]` ends with the state
the glyph would show and its description. The tests (`GlyphStateTests`,
`GlyphDirectorTests`, `GlyphLibraryTests`, `BarStoreGlyphTests`) check
the tables, the outcomes, every timing rule on an injected clock, the
wording, the real frames reaching the item in order (both storyboards),
every origin of the contract, the frame budget, and, through BarStore with
an engine that answers at once, the open panel at an import's end, a card
reported gone keeping its outcome until the list drops it, and which
volumes count as cards across mount, unmount and eject.

Held against the bench's storyboards (`bench/storyboards/*-keyframes.png`),
the app's storyboards play the same events with the same frames, with three
differences, all by design: a change with no event of its own (`checking`
to `to-back-up`, `checking` to `copied`, `error` to `to-back-up`) is a
0.2 s crossfade where the bench cuts; under Reduce Motion an event's fade
lasts 0.2 s (5 frames) where the bench's lasts 6 frames; and a retry after
an incomplete import plays `copy-start`'s own frames from `incomplete`,
where the bench, which plays default frames only, flashes the solid
`to-back-up` card for a frame. The demo's holds also add each change's
window, so its timings are not the bench's.

## Phases

**Phase 0: design and skeleton.** Done. `App/` package, GlassMenuKit,
Weather replica, FujimmBar on demo data, live list and status, snapshots.

**Phase 1: CLI, release 1.2.0.** Done, on `feature/cli-progress`: `byDay`,
`--progress ndjson`, 24 new tests in `Tests/fujimmTests`, `--help`, the
README's "Machine-readable output" section and the CHANGELOG entry. Released
on 11 December 2026, with phase 2.

**Phase 2: a real app, and shipped.** One build, not four: decision 7 dropped
notarization, which was the only part that needed anything the author does not
already have. The brief was `docs/claude-code/phase-2-ship.md`. In order, with
the ship line marked:

1. **Done.** `scripts/bundle-app.sh` assembles `Fujimm.app` (Info.plist
   with `LSUIElement`, bundle id, version read from `Options.version`), embeds
   the `fujimm` binary in `Contents/MacOS`, ad-hoc signs the inner binary first
   and then the bundle, and verifies. `LSUIElement` keeps the bundle out of the
   Dock; `setActivationPolicy(.accessory)` stays, but runs only outside a
   bundle, for `swift run`, where there is no Info.plist.
2. **Done.** Install and distribute: a DMG, an `/Applications` install step,
   and the `xattr -dr com.apple.quarantine` instruction in the README.
3. **Done, checked 11 December.** Login item with `SMAppService.mainApp`; the
   Settings toggle shows the system's status, read each time, and is disabled
   outside `/Applications`, since registering from the build directory breaks
   when it moves. `notFound`, `enabled` and `notRegistered` seen for real.
4. **Done.** `DiskWatcher`: a DiskArbitration session replacing the 20 s poll
   (disk appeared, disappeared, description changed), coalesced into one
   refresh, the NSWorkspace observers kept. Checked with the card on
   insertion, and with a disk image on the case only it sees.
5. **Done.** Notifications: card inserted (with its state and a Back up
   action), import finished or failed; the insertion rule is under
   "Architecture". Insertion and "Import finished" seen for real.
6. **Done with accepted gaps, 11 December.** *Ship line: this is the last
   thing that must be done before a build goes out.* Seen through the panel
   with a card: the import with a moving progress bar, the day strip's
   right-click "back up this day" (on a one-day card, the same run as the
   whole card), and the panel's eject alert. Not seen: stopping mid-import and resuming, both
   branches of the CLI's eject gate through an import, the unmounted card
   pulled out, mount and unmount from the panel, and paging the day strip. The
   list, and what covers each gap meanwhile, is in "Status". The author
   accepted these gaps for the 1.2.0 release on 11 December 2026, so they do
   not hold it back; they stay unverified through the panel until a later
   live test.
7. **Dropped.** Optional and droppable without blocking the ship: opt-in
   automatic import on insertion, and a String Catalog in English and French.
   Neither was started. The session's time went to the ship line, and both
   can land in a later release without touching anything shipped: automatic
   import is one more Settings toggle on top of the insertion notification,
   and the catalog means moving the strings already gathered in
   `Presentation.swift`. 1.2.0 ships in English, with no automatic import.

**Release 1.3.0: the two-zone panel, macOS 27, the icon and the name.** Written
from 25 to 29 December 2026; what is left is in "Status". The icon is
`App/Resources/AppIcon.icon`, compiled by `bundle-app.sh` with `actool`; its
drawing, the wordmark and the lockups are in [`design/identity`](../design/identity).
CI builds and tests `App/` on an `xcode-27` runner.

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
   is on, it imports but never ejects on its own. *The notification shipped
   in phase 2; the setting did not (phase 2, item 7, dropped).*
4. **Interface in English and French**, English being the source language
   like the CLI; the app follows the Mac's language. *Not in 1.2.0, which is
   English only (phase 2, item 7, dropped).*
5. **Name:** Fujimm (28 December), in Finder, in System Settings and in its
   notifications. FujimmBar, the working name, stays in the code, in the bundle
   identifier, which keeps the user's settings, and as the executable: `Fujimm`
   beside `fujimm` would be one file on a Mac's disk.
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

On 25 December 2026, for 1.3.0:

10. **Two zones, mounted above and not mounted below**, and volumes that travel
    between them, whatever kind they are.
11. **The panel follows the system's appearance.** Supersedes "dark whatever the
    system's".
12. **macOS 27 is the app's minimum** (decision 8 above).
13. **Files fujimm does not copy are a state of their own**, with the question
    before Eject. The app does not offer `--other`.
14. **The existing identity is finished, not replaced**: the "carte" icon with a
    slider that reads at 32 px, and the "Rhythm" wordmark set a little tighter.

## Running the mockup

```bash
cd App
swift run FujimmBar                        # demo data, no card needed
swift run FujimmBar --live                 # the real fujimm, diskutil and DiskArbitration
swift run FujimmBar --tune                 # the real panel moving on demo data, its spring and glass on sliders
swift run FujimmBar --probe --live         # print what the live engine sees
swift run FujimmBar --snapshot /tmp/shots  # every state on simulated glass, plus final.png
swift run FujimmBar --window-snapshot /tmp/shots  # every state through a real AppKit window
swift run FujimmBar --glyph-snapshot /tmp/glyph   # the menu bar glyph: stills, strips, storyboards
swift run FujimmBar --glyph-demo           # the glyph plays the brief's storyboards in the menu bar
swift run GlassMenuDemo                    # the Weather replica
open Package.swift                         # Xcode, with #Preview canvases
```

The fujimm binary is looked up in `$FUJIMM_PATH`, the app bundle,
`~/.local/bin`, `/usr/local/bin` and `/opt/homebrew/bin`, because a GUI app
does not inherit the shell's `PATH`.
