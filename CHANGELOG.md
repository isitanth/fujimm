# Changelog

## 1.3.0

The menu bar app is called **Fujimm** now. It has an icon and a new panel, and
it needs **macOS 27**. The CLI's JSON says more, and gives the right speed for an
import that resumes. Nothing else changes there: `schemaVersion` stays `1`, and
it still runs on macOS 13.

### Coming from FujimmBar 1.2.0

Quit FujimmBar and delete `/Applications/FujimmBar.app` before you open Fujimm:
the two share one identifier, and macOS could open one for the other. The backup
folder and the settings are kept. If you use **Open at login**, turn it off and on
again in Fujimm's settings. macOS may ask again for access to removable volumes:
the permission is tied to one build.

On macOS 14 to 26, stay on 1.2.0, the release tagged `v1.1.2`.

### The panel

- **Two halves.** The volumes that are mounted are above, the others below, each
  with its button, **Unmount** or **Mount**. A volume goes to the other half
  once macOS has done it, not when the button is pressed. When macOS refuses,
  it stays where it is and says why: "Not unmounted: in use by Photos".
- **A mounted card unfolds**: how much of it is saved, what is left to copy,
  **Back up**, and its days, unless three cards or more are mounted.
- **Eject** has its button on the volumes below, and is in a right click on any
  volume. In 1.2.0 the button was on the mounted ones.
- The backup folder, the settings and Quit are behind the **…** button, with the
  same shortcuts. The space left for the backup shows when the backup is on an
  external disk.
- While a card is copied, the file count, the speed and the time left are about
  the files to copy. 1.2.0 counted the ones already saved too.
- It is Liquid Glass, and follows the system, light or dark.
- **The menu bar shows an SD card** that says where things stand: no card, not
  mounted, being checked, to back up, copying and how far, copied, incomplete,
  error.

### Is this card safe to format?

- **A card whose DCIM folder holds files fujimm does not copy no longer reads
  "Backed up".** It says how many are left out and of which types, the
  percentage counts them, and Eject asks first. 1.2.0 showed a tick and ejected
  without a word.
- **File names alone no longer tick a day.** Photographs from another camera, or
  from yours once its numbering has started again, can have the names of others
  from the same day. fujimm copies them beside those, but 1.2.0 showed the day as
  backed up before it had.
- **A card that cannot be read is no longer called empty.** When fujimm could not
  open the folder that holds the photographs, 1.2.0 read "Empty card" and ejected
  it without a question. The panel says that a folder could not be read, and
  Eject asks first.
- Eject also asks about a card that is not mounted, from what its last check
  said. A card that has not been mounted since Fujimm was opened has not been
  checked: it is ejected without a question, which does not mean that it is
  saved.
- With the backup disk unmounted, a card keeps what was last known of it, and
  Back up is off. In 1.2.0 every card then read "Not backed up".
- **A card is never taken for the one before it.** Every card a Fujifilm camera
  formats is called "Untitled". One swapped for another while the Mac slept
  could show what was known of the first, "Backed up" included, until it had
  been checked.

### A copy and its volumes wait for each other

- No copy starts from a card, or onto a backup disk, that is being unmounted or
  ejected.
- The panel unmounts and ejects neither while a copy runs. After **Stop**, that
  lasts until `fujimm` has finished; 1.2.0 stopped following it at once.

### CLI

- The `nothing-to-import` document of `--json` also carries `unreadable` and
  `unknownExtensions`, with the meaning they have in the summary. A card that
  holds only files fujimm does not copy looked the same as an empty one.
- The summary also carries `renamedBytes`, the size of the files in `renamed`. In
  a dry run they are in neither `bytes` nor `plannedBytes`, although they would
  be copied.
- Each line of `--progress ndjson` also carries `skipped` and `bytesSkipped`:
  the files passed over so far because the destination has them, and their
  bytes. `index` and `bytesDone` count them, as before.
- `rate` and `eta` no longer count those files. An import that resumed started at
  several GB/s, with next to nothing left to wait for.

### Known limits in 1.3.0

- The new panel has been checked on demo data only. Copying, stopping and
  resuming, mounting, unmounting and ejecting have not been clicked through it
  with a card yet. The copying itself is the CLI's, and has not changed since
  1.2.0.
- Only the card's DCIM folder is looked at, and in it neither hidden files and
  folders nor the folders called PRIVATE, MISC, UPD or FFDB. What another camera
  wrote there, or elsewhere on the card, is not copied, not counted and not asked
  about: look before you format such a card.
- The check for free space counts the whole card, files already saved included.
  On a disk that is nearly full, an import that was stopped can be refused
  although the rest would fit. The other days can be backed up one at a time; the
  day that was stopped needs room for all of its files.
- Quitting Fujimm during a copy stops the copy and leaves a hidden
  `.fujimm-….part` file in the folder it was writing to, which can be deleted.
  The next **Back up** goes on from the last complete file. Press **Stop**
  before quitting and nothing is left.
- **Deep Check** can start while the card or the backup disk is on its way out,
  and cannot be stopped. Do not change the backup folder while it runs: its
  answer is about the former one. What it finds shows only until the next
  ordinary check, and opening the panel or changing a setting starts one. To save
  a good copy beside a damaged one, turn on **Verify every copy** first, then run
  **Deep Check** and press **Back up** before you close the panel.
- When a single day is copied, its files that are already saved count as left to
  copy until fujimm comes to them, so the time left can be too long.
- In the CLI, `--overwrite` can lose a copy. When two different photographs of one
  day have the same name, the second replaces the first in the backup and the run
  reports success. The app never uses that option.

## 1.2.0

Two additions to `--json`, for programs that drive fujimm — the menu bar app
being the first. Nothing changes for anyone who does not ask: `schemaVersion`
stays `1`, every existing key keeps its name, type and meaning, the
`nothing-to-import` shape is untouched, and without the new flag stdout is
byte-for-byte what 1.1.1 printed.

### `byDay` in the summary

The summary named the shooting days it found; it now also says what each one
holds and how much of it is already at the destination.

```json
"byDay":[{"day":"2026-08-04","photos":31,"videos":0,"other":0,
          "bytes":2680000000,"planned":10,"skipped":21}]
```

`skipped` is that day's share of the top-level `skipped`. `planned` is
everything of that day the run did not put at the destination: the top-level
`planned` split by day in a dry run, `0` after a clean one, and what is still
on the card after a run that failed or was interrupted — files it never
reached included. So `planned == 0` always means "nothing of this day is
left". Answering "is this day already backed up?" previously meant one run per
day with `--since` and `--until`.

### `--progress ndjson`

Valid with `--json`, and a usage error (exit 2) without it. stdout becomes one
JSON object per line, the summary last:

```json
{"event":"progress","index":60,"total":144,"file":"2026-08-05/Photos/DSCF6892.RAF","bytesDone":3420000000,"bytesTotal":12600000000,"rate":123700000,"eta":124}
```

A line as each file starts, and at most about every 100 ms while a large file
copies. `rate` and `eta` are optional, and are left out of a dry run entirely —
nothing is being copied there, so a rate taken from the bytes scanned would be
wrong by orders of magnitude. `--progress` exists because the human progress
bar is written to the terminal only, so a program calling fujimm saw nothing at
all between the first byte and the summary.

Ctrl-C is unchanged — partial file removed, summary printed, exit 130 — and is
now covered by a test, which the progress stream is what made possible.

### FujimmBar, the menu bar app

New in this release, and the first program to use the two additions above. It
shows what is on the card and which days are already backed up, imports with
a progress bar, and ejects. It never re-implements import policy: it runs the
`fujimm` it carries inside its bundle and shows the answer. It follows the
card reader through DiskArbitration, notifies when a card is inserted and when
an import ends, and can open at login. It is for Apple silicon, macOS 14 or
later, and is signed ad hoc and not notarized: a downloaded copy needs
`xattr -dr com.apple.quarantine /Applications/FujimmBar.app` once.

Known limits in 1.2.0:

- A card that holds files fujimm does not recognise, which it copies only
  with `--other`, shows as "Backed up", and the panel's Eject skips its
  not-backed-up alert. The CLI's own eject gate does count those files.
- After **Stop**, the panel stops following the import as soon as it sends
  the stop signal, not when `fujimm` has actually finished; the CLI itself
  still removes the partial file and exits 130.
- Stopping and resuming, mounting and unmounting, and paging the day strip
  are covered by tests, and the CLI side of the first two by a real card, but
  none of them has been clicked through the panel with a card yet.

## 1.1.1

Minor change fixes.

## 1.1.0

### If you are using 1.0.0, please read this

**1.0.0 could silently discard a photograph.** When a file on the card had the
same name and the same size as one already at the destination, fujimm treated it
as already imported: it was never copied, never renamed, and never mentioned.
The run reported it under "already there" and exited 0.

This was not a rare edge case for Fujifilm cards. Counters wrap at `DSCF9999`
and restart, a second body reuses the same `DSCF####` names, and uncompressed
RAF is a fixed byte size for a given body — so same name, same size, different
photograph is the *normal* case when two cards merge into one day folder.

**What to do.** If you have ever imported two cards, or two bodies, into the
same day folder, and you still have the original cards, re-import them with
1.1.0 and compare the file counts. Frames that were dropped will appear this
time with a `-1` suffix. If the cards have been formatted, the affected frames
are not recoverable and nothing in this release can bring them back.

Passing `--verify` avoided the bug in 1.0.0, because it compared checksums
instead of sizes.

### Fixed — data loss

- A destination file with the same name and size as the source is no longer
  treated as already imported. Identity is now decided by size, modification
  time within two seconds, and a SHA-256 of the first and last 64 KB — a full
  hash of both sides under `--verify`. Anything not provably identical is kept
  alongside rather than skipped.
- Re-running after a name collision no longer adds another `-N` copy every time.
  `DSCF0001-1.JPG` is now recognised on the next run instead of becoming `-2`,
  then `-3`. Exhausting all 9999 slots is a reported failure rather than a
  silent skip.
- A symlinked source is no longer re-copied on every run. The scanner stated
  the link rather than its target, so the recorded size was the length of the
  link's path — reachable through the documented `fujimm --source ~/old-offload`
  workflow.

### Fixed — writing outside the destination

- `--photos-dir`, `--videos-dir`, `--other-dir` and `--date-format` can no
  longer contain a `..` path component. Previously `--photos-dir '../..'` wrote
  files outside `--dest`, including back onto the card, while the summary still
  printed "The card was not modified."
- Every write is checked against the destination root immediately beforehand,
  and directories are created without following symlinks — a symlink planted
  inside the destination could previously redirect the write outside it.
- `--dest ""` is rejected. An unset shell variable used to import into the
  current working directory.
- The "don't import a card into itself" guard now resolves symlinks and case
  correctly. It previously compared raw paths, so a symlink into the card passed
  and a case variant on APFS or exFAT was not recognised.

### Fixed — the output tells the truth

- `--json` reports `failures`, `unreadable` and `unknownExtensions`. A scripted
  run could previously see `{"status":"ok"}` for an import that left an
  unreadable folder full of photographs on the card.
- Failures and unreadable folders are written to stderr in every output mode,
  including `--quiet`, which `--help` already described as "errors only".
- The JSON summary carries `"schemaVersion": 1`.
- Renamed files' bytes are counted in the byte total, the throughput figure and
  the JSON `bytes` field. They were written in full but reported as zero.
- `--dry-run` names the destination the real run will use, instead of always
  claiming a `-1` suffix.
- Importing to an **exFAT** destination works. The free-space check read a
  capacity key that reports 0 on exFAT, so every import to a cross-platform
  archive drive failed with "not enough space, free 0 B".

### Changed — please check your scripts

- **A run with nothing new to import now exits 0, not 1.** It shared exit 1 with
  "no card found", so `fujimm --json && post-process` treated a fully-imported
  card as a failure. Pass `--fail-on-empty` for the old behaviour.
- **An unreadable folder now exits 3.** It means photographs are still on the
  card; it previously exited 0.
- **`--eject` refuses when the card still holds content this run did not copy** —
  after `--only`, `--since`/`--until`, an unreadable folder, or unrecognised
  types skipped without `--other`. `fujimm --only photos --eject` used to leave
  every video on the card and eject it anyway. Pass `-y` to override.
- `-y/--yes` now does something. It was accepted and read nowhere.

### Added

- `--fail-on-empty`.
- A test suite, and CI running it on macOS. 31 tests, including one that hashes
  the whole card tree before and after a real import and requires it to be
  byte-identical — the README's central claim, previously verified by nothing.

## 1.0.0

First release.
