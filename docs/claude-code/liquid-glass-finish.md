# Claude Code brief: finish the two-zone panel on a Mac

One session takes `feature/liquid-glass` from "it compiles" to "ready to
release". The code was written on 25 and 26 December 2026 away from a Mac, so
this session is the first that can build, test and look at all of it. The
release itself is the author's, from `docs/releasing.md`.

How to start it: a new Claude Code session at the repository root, on
`feature/liquid-glass`. Paste the block below.

You need about an hour at the Mac. A Fujifilm card is needed for step 6 only,
which can wait for another day.

**Where it stands, 29 December 2026.** Steps 0 to 2 and 8 are done, but for the
look at `GlassMenuDemo`, and step 5 as far as the bundle and its DMG, which were
not installed. The version, in step 7, is 1.3.0; the exit code and the wip
commit are still open. Steps 3, 4 and 6 are still to do, with the author: the
real glass, opening and closing the panel, and a card. Start there, and read
what the block says of the state of things as history. The real glass was
photographed and filmed on 29 December, and two defects fixed: what it showed is
in docs/menubar-app.md, "Status".

Step 9 is replaced. The work is published as `release/1.3.0`: the same commits
under other ids, without `design/icon`. Do not push `feature/liquid-glass`,
which still holds that folder.

---

```text
Goal: take the two-zone FujimmBar panel from "it compiles" to "ready to
release". Talk to me in French. Everything you write in the repository is in
English.

Read first: CLAUDE.md; docs/menubar-app.md ("Status", "Two zones", "Decisions"
8 and 10 to 14); App/README.md; design/identity/README.md; in
App/Sources/GlassMenuKit: MenuBarPanel.swift, ZoneBoard.swift,
GlassSurface.swift, PanelMotion.swift, PanelPlacement.swift; in
App/Sources/FujimmBar: Views/, Model/PanelDevice.swift, Store/BarStore.swift,
Tuning/MotionTuning.swift.

WHERE THINGS STAND (26 December 2026; re-check, do not trust)

- feature/liquid-glass is local and was never pushed. It sits on
  design/app-icon (f9bb3f8, two design commits, not pushed either):
  - 7a5ced1 wip: my menu bar glyph as it stood in the working tree, committed
    untouched so that the rest could go on top. The message is not mine;
  - 6b7719c the CLI says what stays on a card with nothing to import;
  - f8a4c6c the finished icon and wordmark;
  - d9513ad the panel in two zones, macOS 27 only;
  - 0b98eca `--tune`; 78ec874 my values for the motion; then this brief.
- What has run:
  - On Linux, against stand-ins for SwiftUI and AppKit: GlassMenuKitTests (17)
    and 184 of the 232 FujimmBarTests, all passing. DiskWatcherTests,
    GlyphLibraryTests and LoginItemTests need a Mac and did not run. The CLI's
    60 tests passed there too.
  - On this Mac, macOS 27.3.1: Xcode built the FujimmBar target in Debug and
    ran it with --tune. No test, no release build, no GlassMenuDemo, no
    snapshot, no bundle, and none of the window's behaviour was checked.
- I approved: the design (two zones, one tile unfolds, the system's
  appearance), the "carte" icon and the "Rhythm" wordmark as finished, and the
  motion values (0.5 s, bounce 0.32, fusion 18), picked on a prototype whose
  glass is simulated. Ask me before changing any of it.
- Left over from the previous session, ignored by git: the "Fujimm *" schemes
  in App/.swiftpm/xcode/xcshareddata/xcschemes, which run the demo, --tune and
  the snapshots from Xcode. Delete them if they are in the way.

KEEP

- The app calls the fujimm binary and shows the answer; it never re-implements
  import policy. What it needs from the CLI becomes a flag or JSON there first,
  with tests. The CLI's invariants are in CLAUDE.md.
- The two zone surfaces and the travelling drop are the only glass, all of it
  through GlassSurface. What sits on them uses the system's fills.
- A tile moves when macOS confirms, never when a button is pressed.
- Wording and glyphs of a state live in Views/Presentation.swift.

WHO DOES WHAT

- You have a shell; the app is a GUI. Clicks in the panel, its menus, its
  alerts and Settings are mine, unless I give you computer use for FujimmBar.
  Never script input through osascript or System Events, and never ask for an
  Accessibility or Screen Recording grant.
- To see the real glass, use `screencapture -x -o -l <window id>`, the id found
  through CGWindowList by the app's pid. If it fails or comes back blank, ask
  me what I see. Snapshots simulate the glass and prove nothing about it.
- For a GUI check, tell me exactly what to do, wait for my "done", then look at
  the evidence. Report what was seen, not what should happen.
- Check Apple's API with Context7 when it is connected
  (/websites/developer_apple_swiftui), not from memory.

ASK FOR MY YES, EVERY TIME

- Before mounting, unmounting or ejecting a real disk, before an import, before
  changing a saved setting, and before `scripts/bundle-app.sh --install`, which
  quits a running FujimmBar and replaces the installed one.
- Before the first push of this branch: the repository is public, and the push
  publishes my glyph work and the design folder with it.
- Merge, rebase, tag, force-push, push to main, deleting a branch, the pull
  request and the release are mine. Never write under /Volumes, not even to
  set up a test. No AI attribution in a commit.

STEPS

0. Preflight. On feature/liquid-glass, clean `git status`, the commits above,
   the versions of macOS, Xcode and Swift. If something differs, tell me before
   changing anything.

1. Build and test, one build at a time.
   - Root: `swift build -c release && swift test` (62 tests).
   - App: `swift build`, `swift build -c release`, `swift test` with
     `FUJIMM_PATH` set as in CLAUDE.md: 22 tests in GlassMenuKitTests, 288 in
     FujimmBarTests.
   - Fix the code, not the test, unless the test states something the new
     design changed on purpose; then say which and why. List the warnings that
     are new since main.

2. Look at it without me: `--snapshot`, `--window-snapshot` and
   `--glyph-snapshot` into App/.build/shots. Every state in light and in dark:
   nothing cut, tiles concentric with their surface, orange and never a tick for
   a card with files fujimm does not copy, days folded with more than two cards,
   dates and sizes in my French locale. `swift run GlassMenuDemo` must still
   open: it is the kit's fidelity check, and I look at that one.

3. The real glass, with me. Start with `swift run FujimmBar --tune` and ask me
   what I think before you say anything.
   - Fusion. On the prototype a tile flowed into a surface from 18 pt while the
     two zones stayed apart: between them it was capped at 11. SwiftUI has one
     spacing for a whole GlassEffectContainer, and 18 is more than the 8 pt gap,
     so here the zones may join for the length of a trip. Capture a few trips
     and show me. If I do not want it, `fusion` under 8 keeps them apart; if I
     want both, propose a way before writing it.
   - The values I settle on go into PanelMotion.swift and into "Motion" in
     docs/menubar-app.md, in one commit.
   - Look closely at: the start and the end of a trip (a jump when the
     container's spacing changes?), a tile that overshoots its zone, the bottom
     edge while a card unfolds (the window grows at once and shrinks a second
     later), three moves in a row, a bright wallpaper and a dark one.

4. Opening and closing, with me, on `swift run FujimmBar`. MenuBarPanel now
   uses NSStatusItemExpandedInterfaceDelegate, new in macOS 27.
   - A press opens it and lights the item. A second press closes it and does
     not open it again. That is what 1.2.0 probably got wrong on macOS 27.
   - It closes on: a press on another item, on the desktop, in another app; an
     app switch; Escape; a change of screens. The item is never left lit.
   - It stays open on a press in the panel, on the space between the zones and
     in the "…" menu. Settings and the question before Eject take the keyboard,
     so it closes behind them, and they stay in front.
   - The "…" button looks like the refresh button: a Menu can ignore a custom
     ButtonStyle on macOS. No focus ring shows on opening.
   - Then Reduce Motion, Reduce Transparency, Increase Contrast, and VoiceOver
     through one mount.

5. The bundle: `scripts/bundle-app.sh`, without --install. actool must compile
   App/Resources/AppIcon.icon for macOS 27. Look at the icon in the Finder, at
   128, 32 and 16. It is weak at 16, which is known. Then, with my yes,
   --install, and check the login item and one notification: both exist only in
   an installed app.

6. A real card, with me and my yes for each action. This also closes what 1.2.0
   shipped without ("Not checked through the panel" in docs/menubar-app.md).
   - It appears, unfolds, and its figures match `fujimm --dry-run --json`.
   - Unmount and mount from the tile: it travels once macOS is done, and a
     refusal (a file open on the card) leaves it in place with the reason.
   - An import, Stop, and resume: no .part left. Eject on a card that is not
     fully backed up asks first; on one that is, it does not.
   - With the backup disk unmounted, the cards keep their last figures and Back
     up is disabled.
   If there is no card today, say so, and claim none of it.

7. Decisions I owe you. Ask one at a time, each with your recommendation.
   - Exit code. When a folder cannot be read and nothing else is importable,
     the CLI exits 0: the `allItems.isEmpty` branch of main.swift ends in
     `exit(options.failOnEmpty ? 1 : 0)`. The README says an unreadable folder
     exits 3. Recommended: 3, same status and JSON, a test in ExitCodeTests, a
     CHANGELOG line. The app accepts 3 from a dry run already
     (CLIEngine.report); check what it says after an import that ends so.
   - The wip commit: one commit with a proper message, or several. Rewriting
     history is mine: give me the commands.
   - The version. The CLI only gains JSON, but the app's minimum goes from
     macOS 14 to 27. Propose a number and draft the CHANGELOG entry in the
     chat; both belong to my `release:` commit.

8. Documentation, with the code it describes: "Status" in docs/menubar-app.md
   (dated, what was seen and by whom, what was not), App/README.md, and this
   brief marked done in CLAUDE.md under "Prompts".

9. With my yes, `git push -u origin feature/liquid-glass`, then read CI. The app
   job asks for the runner label `xcode-27`, which has never run here: if GitHub
   refuses it, find the current label for macOS 27 in actions/runner-images.

10. Report: what works and how you know, what I decided, what is not checked.
    End with "Next: docs/releasing.md".

DONE MEANS

- Both packages build and every test passes on this Mac.
- I have seen the panel on the real glass, and the motion values are the ones I
  chose there.
- Every line of step 4 was seen, or is listed as not checked.
- The bundle builds with its icon.
- Step 6 is done, or written down as still to do.
- The documents say all of this, and nothing in them claims more.
```

---

## What is not in it

- **Automatic import, a French interface, `--other` in the app.** Out of this
  version. The last one is decision 13 in `docs/menubar-app.md`.
- **The release.** `scripts/fresh.sh`, the tag and the DMG come after, from
  `docs/releasing.md`.
