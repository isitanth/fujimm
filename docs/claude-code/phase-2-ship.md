# Claude Code brief: phase 2, finish FujimmBar before it ships

One session finishes phase 2 on `feature/menubar-bundle`: the login item,
DiskArbitration, notifications, and the live test through the panel with a
real card, which is the ship line. The release comes after it, from
`docs/claude-code/github-release.md`.

This brief was first written on 7 December 2026 and revised on 8 December.
Steps 1 and 2 of the original are done: the bundle script, installing, the
DMG, and the README's quarantine instruction. Since then the panel has moved
to its own glass window, tested on screen and committed on 8 December. This
brief replaces the phase 2 brief in `menubar-kickoff.md`,
which assumed Developer ID signing and notarization; decision 7 in
`docs/menubar-app.md` dropped both.

How to start it: a new Claude Code session at the repository root, on
`feature/menubar-bundle` (this checkout or a worktree of the branch). Paste
the block below. Put `ultracode` before it to let the session run agent workflows.

For the live test you need:

- **A Fujifilm card.** Ideally it holds shots from six or more different days,
  and stills as well as clips. The day strip shows five days per page, so
  with fewer days there is nothing to swipe.
- **An empty destination folder.** A card that is already backed up imports
  nothing, and the progress bar never moves.
- **About an hour at the Mac.** Every click in the panel, its menus and
  Settings is yours unless you give the session computer-use access to
  FujimmBar.

---

```text
Goal: finish phase 2 of FujimmBar, so that the next session can release it.
Talk to me in French. Everything you write in the repository is in English.

Read first: CLAUDE.md; docs/menubar-app.md ("Decisions" 2, 6 and 7, "Final
design", "Phases", "Status"); App/README.md;
App/Sources/GlassMenuKit/MenuBarPanel.swift;
App/Sources/FujimmBar/FujimmBarApp.swift;
App/Sources/FujimmBar/Store/BarStore.swift;
App/Sources/FujimmBar/Engine/DiskutilService.swift and CLIEngine.swift;
App/Sources/FujimmBar/Views/SettingsView.swift and PanelChrome.swift
(EjectFlow); scripts/bundle-app.sh.

WHERE THINGS STAND (8 December 2026; re-check, do not trust)

- feature/menubar-bundle, pushed, holds phase 1 (the 1.2.0 CLI with byDay
  and --progress ndjson; PR #5 is open and not in main) and the app.
- Phase 2 items 1 and 2 are done:
  - scripts/bundle-app.sh assembles App/build/FujimmBar.app with the CLI
    embedded in Contents/MacOS, the version read from Options.version,
    LSUIElement, and an ad-hoc signature (inner binary first, then
    verified);
  - --install puts the app in /Applications; --dmg makes a DMG;
  - the README explains `xattr -dr com.apple.quarantine`;
  - setActivationPolicy(.accessory) now runs only outside a bundle, for
    swift run.
- Committed on 8 December, tested on screen by me and working: the panel
  draws in its own glass window. MenuBarPanel in GlassMenuKit replaces
  MenuBarExtra's window and the old WindowBackground workaround. Also
  committed: this brief and docs/claude-code/github-release.md, the next
  session's brief. Leave that one alone.
- The look is settled, and I approved it: clear glass like the Weather
  panel (GlassMenuTheme.fujimm has glassTint nil), and 18 pt continuous
  corners. Do not change it.
- Not done yet:
  - 3, the login item. Settings shows a disabled "Open at login" toggle,
    captioned "Phase 2: needs the bundled .app (SMAppService.mainApp).";
  - 4, DiskArbitration. BarStore still polls every 20 s in live mode, to
    see media that appear or disappear while not mounted;
  - 5, notifications;
  - 6, the live test through the panel: the ship line;
  - 7, optional: opt-in automatic import, and a French String Catalog.
- Installed on this Mac, and in use:
  - /Applications/FujimmBar.app, my build;
  - ~/.local/bin/fujimm, my CLI. It is still 1.1.1: no byDay, no
    --progress. Under swift run, CLIEngine finds that copy and not the
    1.2.0 build, so every day reads "Not checked" and the progress bar
    never moves. Run swift run with
    FUJIMM_PATH="$PWD/../.build/release/fujimm" from App/. The bundle
    embeds 1.2.0 and is not affected.
- The app's saved settings are empty: there is no destination yet, so an
  import goes to ~/Documents/Fujifilm. Verify and "Eject after a clean
  import" are off.
- How eject really works, from the code. The panel's Eject is the app's own
  rule (decision 6). It ejects at once when the card is fully backed up.
  Otherwise it shows an alert (Back Up First / Eject Anyway / Cancel), then
  runs `diskutil eject`. The CLI's eject gate runs only when an import is
  started with --eject. That happens only with Settings > "Eject after a
  clean import" on, and never for a single day. The gate's refusal goes to
  fujimm's stderr only, so the panel does not show it.
- Here: Apple silicon, macOS 27.2.1, Xcode 27.2, Swift 6.4.2, App package
  in Swift 6 language mode.
- Guardrails are thinner than CLAUDE.md says. .claude/settings.json denies
  the usual spellings of merge, rebase, tag, force-push and push to main,
  not every spelling, and main has no branch protection. The rules below
  hold because you follow them.

KEEP

The app calls the fujimm binary and shows the answer; it never re-implements
import policy. Anything the app needs from the CLI becomes a flag plus JSON
in the CLI first, with tests (CLAUDE.md).

Keep the panel design as it is: layout, row anatomy, action shapes, colours
and glass. Ask me before changing any of it. Explain any change to
GlassMenuKit's public API, since the kit is meant for reuse.

Put the wording and glyphs of new states (the login item states, the
notifications) in Views/Presentation.swift. Leave the existing strings in
other views where they are.

WHO DOES WHAT

You have a shell; the app is a GUI.
- I insert and remove the card, and I do the trackpad swipe.
- Clicks in the panel, its menus, its alerts, Settings and System Settings
  are mine. You may make them through the computer-use tools only if I
  grant FujimmBar to you, and only after my yes for that action.
- Never script input through osascript or System Events, and never ask for
  an Accessibility or Screen Recording grant.
- Never run fujimm from the shell to stand in for a panel action. The point
  of this phase is that the panel does it.
- Between actions: tell me exactly what to do next, wait for my "done",
  then look at the evidence. That means the log, the destination (are there
  .part files?), `diskutil list`, and a capture of the panel. If
  `screencapture -l` fails or comes back blank, ask me what the panel
  shows.

WHAT YOU MUST NOT DO

- These are mine: merge, rebase, tag, push to main, force-push, delete a
  branch, open, close or retarget a pull request, and anything to do with
  releases. The next session opens the one pull request.
- Push only with `git push origin feature/menubar-bundle`. Never rewrite a
  pushed commit: fix forward.
- Never write under /Volumes. Never run ./install.sh: my CLI stays as it is.
- Ask for my yes in the chat, every time, before any of these:
  - mounting, unmounting or ejecting a physical disk or card. Unmount or
    eject only the card. First resolve its identifier with `diskutil info
    /Volumes/<card>`: it must be removable media with a DCIM folder, not a
    disk image and not the backup disk. Resolve it again after every
    insertion, and put the exact command in your question. Never force,
    never unmountDisk;
  - an import. Name its destination in the question. For a moving bar, ask
    me for an empty folder;
  - changing a saved setting: the destination, Verify, "Eject after a clean
    import", automatic import, open at login. Note the old values first
    (`defaults read com.isitanth.FujimmBar`), and put them back when the
    live test is over;
  - installing. `scripts/bundle-app.sh --install` quits my running
    FujimmBar and replaces my installed copy. Item 3 needs the app in
    /Applications, so you will have to install: ask, wait, then install.

STEPS

0. Preflight. Stop and tell me if anything here fails.
   - `git branch --show-current` is feature/menubar-bundle.
   - Run `git fetch origin`. `git log origin/feature/menubar-bundle..HEAD`
     is empty.
   - `git status` is clean. If it is not, show me what is there and change
     nothing until I say what it is.
   - At the root, `swift build -c release && swift test`. In App, the same.
     Note the test counts.
   - `.build/release/fujimm --version` prints `fujimm 1.2.0`, and its --help
     mentions --progress.

1. Done on 8 December: the panel work and both briefs are committed and
   pushed. Go on to step 2.

2. Item 3: open at login.
   - Use SMAppService.mainApp. The Settings toggle shows the real
     registration state, read from `status` each time Settings appears, not
     from a stored Bool.
     - .enabled: on.
     - .notRegistered and .notFound: off, and can be switched on. For
       mainApp, .notFound is not an error. A build the system has not seen
       yet reports it, and an ad-hoc build is a new one after every rebuild.
     - .requiresApproval: off, with a button that calls
       SMAppService.openSystemSettingsLoginItems().
   - Turning the toggle on calls register(); turning it off calls
     unregister(). A thrown error shows as one line under the toggle, and
     the toggle goes back to the real state.
   - Registration needs the app to stay in /Applications: registering from
     App/build breaks as soon as the bundle moves. When
     Bundle.main.bundleURL is not inside /Applications, disable the toggle
     and replace today's "Phase 2: …" caption with one line saying the app
     must be in Applications. Under swift run there is no bundle, so the
     toggle is disabled there too.
   - Put the mapping from status to what Settings shows in a pure function,
     with its wording in Presentation.swift. Unit-test every status in
     FujimmBarTests.
   - Real check, with my yes to install:
     - install, launch the installed copy (see step 5), and note the status
       before the first register();
     - I open Settings and turn the toggle on. I confirm that FujimmBar
       appears in System Settings > General > Login Items & Extensions;
     - I turn it off, and it disappears there;
     - after the next rebuild and reinstall, note the status again, and
       write in the README whether an old entry lingers or a duplicate
       appears.
     If entries pile up, stop and tell me. Never run `sfltool resetbtm`: it
     wipes every app's login items. Logging out to test is my call.

3. Item 4: DiskArbitration instead of the 20 s poll.
   - A new Engine/DiskWatcher.swift:
     - a DASession on the main queue (DASessionSetDispatchQueue);
     - DARegisterDiskAppearedCallback, DARegisterDiskDisappearedCallback and
       DARegisterDiskDescriptionChangedCallback;
     - the C callbacks reach Swift through an Unmanaged context pointer.
       They run on the main queue, so use MainActor.assumeIsolated.
   - No match dictionary, or kDADiskDescriptionMediaRemovableKey = true.
     Never kDADiskDescriptionDeviceInternalKey = false: the built-in SD slot
     reports internal ("Status" in docs/menubar-app.md).
   - On stop, unschedule with DASessionSetDispatchQueue(session, nil) before
     releasing the session, and only then let the context go. There is no
     retain cycle, and no callback can reach a freed watcher.
   - Registering the appeared callback replays every disk already attached,
     so the watcher starts with a burst. Coalesce callbacks, about 300 ms
     after the last one, into one BarStore.refresh(): that covers the launch
     burst and the several callbacks of one insertion.
   - Keep the NSWorkspace observers. Remove the poll in live mode. Demo mode
     (MockWorld) gets no watcher.
   - Log every callback with os.Logger (subsystem com.isitanth.FujimmBar,
     category "disks"):
     - at .notice, not .debug or .info, which `log stream` hides by
       default;
     - with the BSD name and the volume path marked `privacy: .public`, or
       they print as <private>.
     Also log which source triggered each refresh: DiskWatcher, NSWorkspace
     or the panel.
     Read the log after each event with `log show --last 2m --style compact
     --predicate 'subsystem == "com.isitanth.FujimmBar"'`. A bare `log
     stream` never exits; if you stream, run it in the background with
     --timeout.
   - Update the DiskutilService comment that says phase 2 replaces the
     polling.
   - Prove the watcher, not just the panel. NSWorkspace already reports an
     unmount (diskutil's included), the mount of an inserted card and the
     eject of a mounted one. Every panel action refreshes by itself
     (BarStore.perform). So those cases prove nothing about DiskArbitration.
     The evidence is the cases only DiskArbitration sees, each with my yes:
     - unmount the card (`diskutil unmount <its partition>`); its row moves
       to "Not mounted";
     - with the card still unmounted, I take it out of the reader. The row
       must disappear within a second or two, and the log must show
       DiskWatcher as the trigger. Before phase 2 it stayed until the next
       poll;
     - I put it back in. Then, each with my yes: mount it from the panel,
       eject it from the panel.
     Report the trigger of every refresh.
   - Without a card: a disk image attached without -nobrowse fires the
     callbacks (read the log). DiskutilService filters out Disk Image
     devices, so the panel will not show it. That proves the watcher, not
     the panel.

4. Item 5: notifications, with UserNotifications.
   - Not without a bundle. In a process with no app bundle (swift run,
     --probe, the xctest runner), UNUserNotificationCenter.current() raises
     NSInternalInconsistencyException ("bundleProxyForCurrentProcess is
     nil") and kills the process. Touch the notification center only when
     Bundle.main.bundleURL ends in .app and Bundle.main.bundleIdentifier is
     set. Otherwise use a notifier that does nothing.
   - Behind that check, set the delegate in FujimmBarApp.init. Apple wants it
     set before launch finishes, and FujimmBarApp holds both the store and
     the MenuBarPanel.
   - Swift 6 mode. The completion handlers of UserNotifications run on a
     background queue, so a completion closure written in a @MainActor type
     traps at run time; the compiler does not catch it. Use only the async
     forms: `try await center.requestAuthorization(options:)`, `await
     center.notificationSettings()`, `try await center.add(_:)`. Make the
     delegate methods `nonisolated` async, and hop to the main actor before
     touching BarStore or MenuBarPanel.
   - One notification per event:
     - A Fujifilm card was inserted, with its backup state and a "Back up"
       action. Once per insertion:
       - take the volume UUID from the DiskArbitration description
         (kDADiskDescriptionVolumeUUIDKey) into RemovableDevice, not from
         the CLI, and match it to the card by mount point, as the refresh
         already matches devices;
       - send the notification only after that card's dry run has given a
         state;
       - forget the UUID when the disk disappears;
       - a card that is already there at the first successful refresh after
         launch (at login, after an install) is not an insertion. Seed the
         known UUIDs from that refresh. Record this rule in
         docs/menubar-app.md.
     - An import finished, with its figures.
     - An import failed, with its reason. For exit 3, use the summary's
       failures and unreadable (the count and the first reason). Exit 2
       prints no summary, so use the stderr text that CLIEngine carries in
       EngineError.cli. A Stop that I pressed is not a failure and sends
       nothing.
   - Ask for authorization the first time a notification would be sent, not
     at launch. If I refuse, send nothing and ask nothing more. An
     authorization error (UNErrorDomain), for example from the ad-hoc
     signature, is not my refusal: report it.
   - A click on the notification opens the panel (MenuBarPanel.open()).
     "Back up" starts the same import the panel's button starts, through
     BarStore. If the panel flashes open and shut after a click, the cause is
     MenuBarPanel's didActivateApplication observer reacting to FujimmBar's
     own activation. In that case, make it ignore NSRunningApplication.current,
     and explain that GlassMenuKit change in the commit.
   - Show banners while the app is active, through the delegate.
   - Which event produces which notification is a pure function,
     unit-tested; its wording lives in Presentation.swift. FujimmBarTests
     never touches the notification center.
   - Before committing, check that `swift run FujimmBar`, `swift run
     FujimmBar --live` and `swift run FujimmBar --probe --live` still
     start.
   - Real check with the card, on the installed copy, with my yes for each
     insertion and each import.

5. Item 6: the live test through the panel. This is the reason this session
   exists. Follow WHO DOES WHAT.
   - Run the installed copy, as people will, and only one copy:
     - install with my yes. bundle-app.sh --install quits every running
       FujimmBar;
     - `pgrep -lx FujimmBar` shows none;
     - `open --env GLASSMENU_OPEN_PANEL=1 /Applications/FujimmBar.app`.
       --env reaches only a freshly launched process.
     Never use App/build/FujimmBar.app here: it is not in /Applications, so
     its login toggle is disabled, and with two copies installed, `open -a`
     may pick either. Never run the binary from a shell: macOS would put the
     removable-volume question to the terminal, not the app.
   - Before any import, the destination is an empty folder that I name, set
     in Settings with my yes.
   - Capture the panel with `screencapture -l <window id>` (find the window
     through CGWindowList by the app's pid), and look at each capture.
   - Report what you see, not what should happen:
     - inserting the card: the panel notices without a poll, and the log
       says which source triggered the refresh;
     - the import: does the progress bar actually move? This is what
       --progress ndjson was added for, and it has never driven a real bar;
     - Stop mid-import, then resume: no .part is left at the destination;
     - backing up a single day from the day strip's right-click menu. That
       needs a day missing at the destination, and on a one-day card it is
       the same run as the whole card: say so;
     - the day strip under a two-finger swipe, and through the chevrons. It
       pages only when the card has six days or more. With five or fewer,
       say so, and have me check both on demo data (`swift run FujimmBar`)
       instead;
     - the panel's eject, decision 6. With the card fully backed up, it
       ejects at once. With it not fully backed up, the app's own alert
       appears (Back Up First / Eject Anyway / Cancel). I choose; you report
       which;
     - the CLI's eject gate, through the UI. It runs only with "Eject after
       a clean import" on: ask before turning it on, and turn it off again
       afterwards. A stopped import must leave the card mounted, because the
       CLI refuses: "the run was interrupted". The refusal is on stderr and
       the panel does not show it, so judge by `diskutil list`. A clean full
       import must eject the card;
     - the removable-volume prompt: it appears, and the app works once it is
       granted. README.md and decision 7 already say that every rebuild asks
       again (TCC keys the grant to the ad-hoc signature's cdhash). Change
       them only if you saw something different.
   - If no card is available, say so, and stop short of claiming any of it
     works.
   - At the end, put my saved settings back, and tell me to start my own
     copy if it is not running.

6. Item 7, only if there is time left. It can be dropped without blocking
   the ship.
   - Automatic import on insertion: opt-in, through a Settings toggle that
     is off by default. A Fujifilm card that is not fully backed up starts
     an import when inserted. It never ejects on its own, whatever "Eject
     after a clean import" says. Its real check needs my yes, like any
     import.
   - A String Catalog, English (the source) and French, for every
     user-facing string. It has to reach the .app:
     - add defaultLocalization "en" and the catalog as a resource in
       App/Package.swift;
     - have bundle-app.sh put the compiled en.lproj and fr.lproj in
       Contents/Resources, or copy SwiftPM's resource bundle there and use
       `bundle: .module`;
     - add CFBundleDevelopmentRegion and CFBundleLocalizations to the
       Info.plist;
     - check the French UI from the installed copy with App/.build renamed
       away. Bundle.module silently falls back to the .build path on this
       Mac, so it works here and breaks on anyone else's.
   If you drop either, say so in docs/menubar-app.md and in your report.

7. Documentation, in the same commits as the code where you can.
   - docs/menubar-app.md:
     - "Status", dated, with the live test results;
     - "Phases": items 1 to 6 marked done, or what is left, and item 7 done
       or dropped. Reword item 1 so that setActivationPolicy(.accessory) runs
       only outside a bundle;
     - the architecture diagram's "(phase 2: DiskArbitration callbacks)"
       line, and "Refresh triggers";
     - the insertion rule from step 4;
     - decision 7's TCC note, only if the live test showed something new.
   - README.md: that the login item needs the app in /Applications; the
     notifications; what you saw about stale login entries.
   - App/README.md: the new files in the tree under "FujimmBar".
   - CLAUDE.md:
     - add the new files under "How the code is organised";
     - in "Prompts", mark phase-2-ship.md done and make github-release.md
       the current brief;
     - in "Commands", note that swift run --live needs FUJIMM_PATH while
       ~/.local/bin/fujimm is older than the build.

8. Review (see "Using agents"). Fix what survives in new commits.

9. Push and report:
   - CI, both jobs;
   - each item, what it does;
   - the live test, what you saw, with the captures;
   - what was dropped, and what is not checked.
   End with "Next: docs/claude-code/github-release.md". Leave that brief
   unedited, and list anything in it that is now wrong.

CONSTRAINTS

After every UI change, run `swift run FujimmBar --snapshot .build/shots` and
look at the PNGs. Keep captures, logs and disk images in your scratchpad or
under .build/, never in the tracked tree: the release session starts by
requiring a clean `git status`. The root package keeps zero dependencies.
Make small conventional commits, each with a why in the body, and keep both
test suites green before every commit.

USING AGENTS

You may run workflows and fan out agents where it pays, about 10 agents in
all. You alone build, test, commit and push in this checkout, and never two
builds at once: two builds fight over .build.
- At the start, read-only research agents can work side by side, one per
  API. Each returns a short, sourced note, not code to paste:
  - SMAppService for an ad-hoc signed LSUIElement app: its states, its
    failure modes, stale entries after rebuilds;
  - DiskArbitration from Swift 6 with strict concurrency: the callbacks,
    the context pointer, DAUnregisterCallback with the same function
    pointer, teardown, the initial replay;
  - UserNotifications in an ad-hoc signed LSUIElement app under Swift 6:
    authorization and its errors, categories and actions, the delegate's
    isolation, behaviour without a bundle.
- Write items 3, 4 and 5 yourself, one after the other: 4 and 5 both touch
  BarStore.swift.
- Step 8: four reviewers, one lens each. Each finding goes to a second agent
  that tries to refute it before you act on it. Reviewers read; they do not
  build in this checkout. The lenses:
  (a) concurrency and lifetimes: the DA callbacks, Unmanaged, teardown, the
      UN delegate and its isolation, the observers;
  (b) behaviour against the decisions: the card stays read-only; the app
      re-implements no import policy; eject is decision 6 in the panel and
      the CLI's gate in an import; a notification cannot start anything the
      panel could not;
  (c) the UI against "Final design" and Presentation.swift: the wording,
      the states, Settings for every SMAppService status;
  (d) the repository's rules: CLAUDE.md, the commit style, English, a test
      for every pure function added, and swift run still launching.

DONE MEANS

- The login item works from /Applications. .enabled and .notRegistered
  were seen for real, and every status is covered by the unit test of the
  mapping.
- The panel follows the card without polling, and the log shows
  DiskArbitration triggering a refresh in a case NSWorkspace cannot see (an
  unmounted card removed).
- Notifications arrive once per event, and authorization is asked when
  first needed. swift run still launches.
- With a real card: an import from the panel with a moving progress bar;
  Stop and resume with no .part left; the single-day backup; the panel's
  eject alert; and both branches of the CLI's gate (a stopped import does
  not eject, a clean one does). Each was seen, or each gap is reported.
- docs/menubar-app.md, the READMEs and CLAUDE.md say all of this.
- My saved settings are back as they were. CI is green and the branch is
  pushed. The release brief is next.
```

---

## Why it is one session and not four

Notarization was the only part of the original phase 2 that needed something
the author does not have. Without it, "build a bundle", "sign it", "get it
notarized" and "distribute it" became one scripted step, and that step is
done. Four pieces of app behaviour are left, plus the one test that proves
them, all on the same branch and in the same files.

The order follows what the build needs. 3 to 5 make the app worth keeping
running, 6 is the check that must not be skipped, and 7 can be dropped. A
session that runs out of room after 6 still ends in a build the release
session can ship.

## What is not in it

- **An icon.** Not code, and not something to invent. The bundle script picks
  one up when it appears.
- **Automatic updates.** Sparkle wants a signed feed. Downloads are manual.
- **The release itself.** `fresh.sh`, the DMG on GitHub and the release
  workflow come after this, in `docs/claude-code/github-release.md`.
- **Phase 3 preview thumbnails.** Still optional, and they still need a
  per-day file list from the CLI first.
