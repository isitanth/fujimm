<picture>
  <source media="(prefers-color-scheme: dark)" srcset="design/identity/logotype/lockup-horizontal-dark.svg">
  <img alt="fujimm" src="design/identity/logotype/lockup-horizontal.svg" width="300">
</picture>

# fujimm (fuji media manager)

Current feature is to sort a Fujifilm card into per-day folders over a simple CLI command.

```
fujimm
```

---

## Why

A Fujifilm card places everything at one flat folder:

```
/Volumes/Untitled/DCIM/100_FUJI/
    DSCF6803.RAF  DSCF6804.RAF  DSCF6807.MOV  DSCF6810.RAF  …  ×245
```

Two hundred files named after a counter, six weeks of shooting, stills and clips
mixed.

The obvious ways out are all slightly wrong:

- **Photos.app / Lightroom** import your files into a catalogue and then own
  them. Fine until you want the originals back as plain folders.
- **Image Capture** copies the card, flat, into one directory. You still have to
  sort it.
- **Dragging in Finder** and sorting by date is the trap: on an exFAT card
  Finder's *Date Created* is not the capture date, and it silently writes 18
  `._DSCF*` AppleDouble stubs onto your card the moment you open it.

It was boring for me and needed a simple cleaner and non-destructive solution.

## The outcome

```console
$ fujimm
Card /Volumes/Untitled  Fujifilm
Destination ~/Documents/Fujifilm

6 days, 245 files, 20.7 GB
  2026-06-15  1.5 GB
    Photos/  8
    Videos/  4
  2026-07-19  2.9 GB
    Photos/  18
    Videos/  14
  2026-07-27  135.2 MB
    Videos/  1
  2026-08-03  2.8 GB
    Photos/  35
  2026-08-04  2.5 GB
    Photos/  31
  2026-08-05  10.9 GB
    Photos/  131
    Videos/  3

27%  [60/245] 2026-08-03/Photos/DSCF6892.RAF  123.7 MB/s  ETA 2m 4s
```

```
~/Documents/Fujifilm/
├── 2026-06-15/
│   ├── Photos/    DSCF6803.RAF  DSCF6804.RAF  …
│   └── Videos/    DSCF6807.MOV  DSCF6808.MOV  …
├── 2026-07-19/
│   ├── Photos/
│   └── Videos/
├── 2026-07-27/
│   └── Videos/
└── 2026-08-05/
    ├── Photos/
    └── Videos/
```

Look before you leap with `fujimm --dry-run`, which prints exactly the tree above
and copies nothing.

## Install

Each [release](https://github.com/isitanth/fujimm/releases) carries the CLI
for Apple silicon (`fujimm-<v>-macos-arm64.tar.gz`) and the menu bar app
(`Fujimm-<v>-macos-arm64.dmg`, for macOS 27), each with its SHA-256. On macOS 14
to 26, take `FujimmBar-1.2.0-macos-arm64.dmg` from the release tagged `v1.1.2`.
Or build from source:

```bash
git clone https://github.com/isitanth/fujimm.git
cd fujimm
./install.sh
```

Builds a release binary and puts it on your `PATH`. It runs on macOS 13 or later;
building it takes Swift 5.10 or later (Xcode 15.3). No dependencies: `swift build`
works offline and links only against system frameworks. `scripts/fresh.sh` (Xcode
27) removes every earlier build, tests both packages and produces the release
files in `dist/`; see [docs/releasing.md](docs/releasing.md).

## Use

```bash
fujimm                                   # detect the card, import it
fujimm --dry-run                         # show the plan, copy nothing
fujimm --list                            # what cards can you see?
fujimm --dest ~/Pictures/Iceland         # somewhere else
fujimm --only photos --since 2026-08-01  # just this month's stills
fujimm --verify --eject                  # checksum every copy, then eject
fujimm --flat                            # one folder per day, no Photos/Videos
fujimm --date-format 'yyyy/MM/dd'        # year/month/day nesting
fujimm --source ~/old-offload            # re-sort a folder you already copied
```

`fujimm --help` lists everything.

## Context

**Videos are dated by modification time, on purpose.** Fujifilm cards are exFAT,
which stores wall-clock time, so mtime reproduces the camera's own clock and
matches what Finder shows. The QuickTime container date does *not*: on this card
`DSCF6807.MOV` carries an `mvhd` creation date of 07:13:02 against a camera clock
of 06:12:38 — an hour out, enough to push a late-evening clip onto the wrong day.
`--video-date quicktime` switches to it anyway for footage that has been through
other software.

*Tested on a real X-T5 card: across all 223 RAF files, the EXIF day and the
modification-time day agreed on every single one.*

**The card is read-only, structurally.** Sources are opened `O_RDONLY`; there is
no code path in this tool that writes to, renames or unlinks a file on the card.
Everything else follows from that:

- Each file is streamed to a temporary `.part` **in the destination** and renamed
  into place only once complete, so an interrupted run never leaves a truncated
  file wearing a real name. Ctrl-C is safe; re-run to resume.
- Already-imported files are detected by size, date and a checksum of their first
  and last 64 KB — by the SHA-256 of the whole file under `--verify` — and
  skipped, so re-running costs next to nothing.
- An existing destination file is never clobbered. Same name, different bytes
  means the new copy lands beside it as `DSCF6803-1.RAF`. `--overwrite` opts out,
  and then two different photographs of one day with the same name end up as one:
  leave it out when names can repeat, as with two cameras.
- The camera's timestamps are carried onto the copies, so the sorted tree still
  sorts by capture time.
- `FFDB/` and `UPD/` (the camera's own database and firmware folders), `MISC/`,
  `PRIVATE/`, hidden files and folders (the `._*` stubs among them) and packages
  such as a `.photoslibrary` are skipped, and the summary does not count them.
  Unrecognised extensions are *reported*, never silently dropped; `--other` copies
  them into `Other/`.

## Formats

| | |
|---|---|
| **Photos** | `RAF` `JPG` `JPEG` `JPE` `HIF` `HEIF` `HEIC` `HEICS` `TIF` `TIFF` `MPO` `DNG` `PNG` `BMP` `AVIF` `WEBP` |
| **Videos** | `MOV` `MP4` `M4V` `AVI` `MTS` `M2TS` `3GP` `3G2` `MPG` `MPEG` `MKV` `QT` |
| **Sidecars** | `XMP` `THM` `LRV` `AAE` `CTG` — follow whichever file shares their basename |

Covers Fujifilm RAW from every X and GFX body, the 10-bit `HIF` files from the
X-H2 / X-T5 / X-S20 / GFX100 II, in-camera TIFF from the GFX line, and the `MPO`
stereo pairs from the FinePix REAL 3D bodies. X-series bodies record `.MOV`; the
X-A, X-T200 and HS lines record `.MP4`; `.AVI` and `.3GP` come from older FinePix
compacts.

## Project structure

```
Sources/fujimm/
├── main.swift           entry point — plan, copy loop, summary, exit codes
├── Options.swift        argument parsing and the help text
├── Volumes.swift        card detection, Fujifilm signature, eject
├── Scanner.swift        walks DCIM, classifies, filters, builds destination paths
├── DateResolver.swift   EXIF / QuickTime / mtime → the day a file belongs to
├── Copier.swift         streaming copy, SHA-256 verify, collision handling
├── PathSafety.swift     every destination path, proven to be inside --dest
├── DayTally.swift       per-day figures, for the plan tree and `byDay`
├── Progress.swift       `--progress ndjson` lines
├── Formats.swift        extension tables
└── Term.swift           tty colour, byte / rate / duration formatting
Package.swift            no dependencies; system frameworks only
install.sh               swift build -c release, then put it on your PATH
```

About 2,100 lines of Swift. `Scanner` decides *what* and *where*, `Copier` decides
*how* — they share nothing but the `MediaItem` struct, so either can be read on
its own.

## Exit codes

| Code | Meaning |
|-----:|---------|
| `0` | Success — including when everything was already imported |
| `1` | No card found (or nothing to import, with `--fail-on-empty`) |
| `2` | Bad arguments, not enough space, or unsafe destination |
| `3` | Finished, but some files failed or could not be read |
| `130` | Interrupted with Ctrl-C |

Since 1.1.0, a run that finds nothing new to import exits `0`: a fully-imported
card is not an error, and `fujimm --json && post-process` should proceed. Pass
`--fail-on-empty` for the old behaviour. An unreadable folder now exits `3` —
it means photographs are still on the card.

## Fujimm, the menu bar app

`App/` holds a menu bar app around the same binary, for macOS 27 or later: it
shows what is on the card, which days are already backed up, and runs the
import with a progress bar. It never re-implements any of the import policy —
it calls `fujimm` and shows the answer.

Its panel has two halves: the volumes that are mounted above, the ones that are
not below. **Unmount** and **Mount** send a volume from one to the other.
**Eject** is offered below, and in a right click everywhere. It asks first when,
at its last check, the card's DCIM folder held anything the backup does not,
files of a type `fujimm` does not copy included, but not the folders it skips
(above). A card that has not been mounted since the app started has not been
checked, and is ejected without a question.

Download the DMG from the latest release, open it and drag Fujimm to
Applications (then see "signed ad hoc" below). If you have FujimmBar 1.2.0, quit
it and delete it first: macOS could open one for the other. Or build it:

```bash
scripts/bundle-app.sh --install    # build it and put it in /Applications
scripts/bundle-app.sh --dmg        # also produce a DMG to hand out
```

The bundle embeds its own `fujimm`, so the app and the CLI it drives are always
the same version, whatever is on your `PATH`.

It follows the card reader through DiskArbitration, so a card shows up, or
goes away, as soon as it is inserted, mounted, unmounted or pulled out.

**Open at login** (Settings) makes the app its own login item. It needs the
app in `/Applications`: anywhere else the switch is disabled and says so,
because a login item registered from a build folder breaks as soon as that
folder moves. The switch shows what macOS reports each time Settings opens,
so turning it off in System Settings > General > Login Items shows here too.
What was seen on 11 December 2026: the entry appears once, it survives a
rebuild and a reinstall to the same place without a duplicate or a stale
entry left behind, and turning the switch off removes it at once.

**Notifications.** The app tells you when a Fujifilm card is inserted, with
whether it is backed up and a **Back up** button whenever the panel would
offer one, and when an import finishes or fails, with its figures or its
reason. A
card that is already in the reader when the app starts (at login, say) is not
announced. macOS asks for permission the first time a notification is due,
not at launch; refuse, and the app sends nothing and does not ask again.
Clicking a notification opens the panel.

**It is signed ad hoc and not notarized.** There is no paid Apple Developer
account behind it. Building and installing it yourself, as above, works
without ceremony: a local copy carries no quarantine flag. But a copy you
**download** does, and macOS will refuse it — usually with "damaged and can't
be opened", and right-click → Open does not reliably get past that for an
ad-hoc signature. Clear the flag explicitly:

```bash
xattr -dr com.apple.quarantine /Applications/Fujimm.app
```

Know what that means before you run it: you are installing an application
whose publisher macOS cannot verify. Two consequences worth expecting rather
than discovering — macOS asks for access to removable volumes the first time
the app reads a card, and asks again after every rebuild, because the
permission is tied to the signature; and there are no automatic updates.

## Machine-readable output

`--json` replaces the report with a single-line summary, the last line on
stdout. `schemaVersion` is `1`; fields are only ever added, never renamed or
given a new meaning, so a parser written against an older release keeps
working.

```console
$ fujimm --dry-run --json
{"schemaVersion":1,"status":"ok","dryRun":true,"destination":"/Users/me/Documents/Fujifilm",
 "days":["2026-08-04","2026-08-05"],
 "byDay":[{"day":"2026-08-04","photos":31,"videos":0,"other":0,
           "bytes":2680000000,"planned":10,"skipped":21}],
 "scanned":245,"copied":0,"renamed":0,"skipped":101,"planned":144,"failed":0,
 "bytes":0,"plannedBytes":13000000000,"renamedBytes":0,
 "failures":[],"unreadable":[],"unknownExtensions":{"CR3":2},"seconds":1.50}
```

`status` is `ok`, `partial` (something failed or could not be read),
`interrupted`, or `nothing-to-import` — which is a deliberately minimal
document with no counts to report, only what stays on the card, since a card
that holds nothing fujimm copies is not an empty card:
`{"schemaVersion":1,"status":"nothing-to-import","imported":0,"failed":0,"unreadable":[],"unknownExtensions":{}}`.
`fujimm --list --json` is its own document again: `{"cards":[…]}`, or
`{"status":"no-card","cards":[],"imported":0}` with exit 1.

`byDay` is the summary split by shooting day, in day order. `photos`, `videos`
and `other` count what was scanned for that day and `bytes` is all of it.
`skipped` is that day's share of the top-level `skipped`: files already at the
destination. `planned` is everything of that day the run did **not** put at the
destination, so in a dry run it is the top-level `planned` split by day, a
clean run reports `0` everywhere, and a run that failed or was interrupted
reports what is still only on the card — including files it never reached.
`planned == 0` therefore means "nothing of this day is left", whatever ended
the run, with one exception: a file whose name is taken by another one at the
destination is in neither figure of a dry run, nor in `plannedBytes`, only in
the top-level `renamed` and `renamedBytes`. After a dry run, nothing of a day is
left when `skipped` reaches `photos` + `videos` + `other`. A day a filter removed
entirely is absent rather than empty.

`byDay` is only about the files fujimm copies. What else it came across in DCIM is
in `unknownExtensions` and `unreadable`: before it calls a card safe to format, a
script has to find both empty, and that is still not the whole card. The files and
folders fujimm skips (above), anything outside DCIM, and what `--only`, `--since`
or `--until` left out are in no key. With `--other`, the files in
`unknownExtensions` are copied too, and still listed there.

### Progress

`--progress ndjson`, which needs `--json`, puts one progress object per line on
stdout ahead of the summary:

```json
{"event":"progress","index":161,"total":245,"skipped":101,"file":"2026-08-05/Photos/DSCF6892.RAF","bytesDone":13070000000,"bytesTotal":22250000000,"bytesSkipped":9650000000,"rate":123700000,"eta":74}
```

`index` is the file being copied of `total`, and `file` is where it is headed
relative to `--dest` — the path it takes absent a name clash, since the `-1`
suffix is chosen while the file is being written and the line goes out before
that; the summary's `renamed` count is what reports those. `bytesDone` never
exceeds `bytesTotal`. Both `index` and `bytesDone` count the files passed over
because the destination has them already: `skipped` is how many so far and
`bytesSkipped` their bytes, so `bytesDone - bytesSkipped` is what has been
copied. `rate` is the bytes copied per second and `eta` the seconds remaining,
if every file not reached yet has to be copied. Both are omitted while nothing
has been copied, and omitted altogether in a dry run, where a rate computed
from the bytes scanned would be wrong by orders of magnitude. A line goes out
as each file starts and at most about every 100 ms while a large one copies;
the summary is still the last line, interruption included. Without the flag
nothing is added to stdout.

## License

[MIT](LICENSE)
