# Claude Code brief: phase 2, FujimmBar as a shipped app

One session, one build. Supersedes the phase 2 brief in `menubar-kickoff.md`,
which assumed Developer ID signing and notarization; decision 7 in
`docs/menubar-app.md` dropped both on 7 December 2026. Paste the block below
into a fresh Claude Code session at the repository root.

Phase 1 (`feature/cli-progress`, release 1.2.0) must be merged first, so the
branch has `byDay`, `--progress ndjson` and the `FujimmBarTests` target.

---

```text
Read CLAUDE.md, then docs/menubar-app.md — "Decisions" (especially 7, on
ad-hoc distribution), "Decisions taken", "Final design" and "Status" — before
writing code. App/ holds the app with its final panel design, running on demo
data or, with --live, on the real fujimm binary.

Goal: FujimmBar.app, installable, that I can keep running. One build, shipped
at the end of it, ad-hoc signed and not notarized — there is no paid Apple
Developer account and there will not be one. Branch: feature/menubar-bundle,
from the branch that has phase 1.

Keep the architecture: the app calls the fujimm binary and shows the answer;
it never re-implements import policy. Keep the panel design exactly as it is —
layout, row anatomy, action shapes, colours. Ask me before changing any of it.

0. `swift build -c release && swift test` at the root, then `cd App &&
   swift build && swift test`. Both must pass before anything changes. Stop
   and tell me if they do not. Confirm `fujimm --version` reports 1.2.0 and
   `--help` mentions --progress; if it does not, phase 1 is not merged into
   this branch and everything below is built on sand.

1. scripts/bundle-app.sh. Builds the CLI (root package) and the app (App/)
   with -c release, then assembles App/build/FujimmBar.app:
   - Contents/MacOS/FujimmBar, Contents/MacOS/fujimm (CLIEngine already finds
     the embedded copy through Bundle.main.url(forAuxiliaryExecutable:);
     FUJIMM_PATH stays a development override),
   - Contents/Info.plist: CFBundleIdentifier com.isitanth.FujimmBar,
     CFBundleExecutable FujimmBar, LSUIElement true, LSMinimumSystemVersion
     14.0, and CFBundleShortVersionString read out of Options.version rather
     than written twice — one source of truth, and the script fails if it
     cannot find it,
   - Contents/Resources/AppIcon.icns and CFBundleIconFile only when
     App/Resources/AppIcon.icns exists. There is no icon yet; ship the generic
     one and make adding one later a drop-in, do not invent artwork,
   - ad-hoc signature: sign Contents/MacOS/fujimm first, then the bundle, with
     `codesign --force --sign -`. Inner-out, not --deep, which is deprecated.
     Then `codesign --verify --verbose=2` and fail the script if it fails.
     This is not optional polish: on Apple Silicon an unsigned executable does
     not run at all.
   Set -euo pipefail, make it rerunnable, and have it print the bundle path
   and version at the end. Then remove the
   NSApplication.shared.setActivationPolicy(.accessory) call in
   FujimmBarApp.init — LSUIElement does that job now — and check the app still
   launches with no Dock icon.

2. Installing it, and what that costs other people. Add to scripts/ (or to
   bundle-app.sh behind a flag) a step that installs the bundle into
   /Applications, and build a DMG for handing out. Then write the install
   instructions in README.md, including, verbatim and explained:

       xattr -dr com.apple.quarantine /Applications/FujimmBar.app

   A downloaded ad-hoc app usually fails with "damaged and can't be opened",
   and right-click → Open does not reliably clear it the way it does for a
   Developer-ID-signed-but-unnotarized app. Do not write that disabling SIP
   helps: SIP and the quarantine attribute are different mechanisms, and my
   machine's settings say nothing about anyone else's. Say plainly that the
   app is unsigned beyond an ad-hoc signature, so people know what they are
   installing.

3. Open at login: SMAppService.mainApp, wired to the existing Settings toggle,
   reflecting the real registration state rather than a stored Bool, and
   handling the failure path. It needs the app to be in /Applications —
   registering from the build directory breaks as soon as the bundle moves —
   so say so in the Settings UI or the README, whichever is less intrusive.

4. Replace the 20 s poll in BarStore with a DiskArbitration session: disk
   appeared, disappeared, description changed, callbacks on the main queue.
   Keep the NSWorkspace observers. The poll exists because an *unmounted*
   volume raises no NSWorkspace notification — I confirmed that with a card on
   7 December — so test that specific case after the change: unmount the card
   with diskutil and check the panel notices without the poll.

5. Notifications (UserNotifications), one per event: a camera card was
   inserted, with its backup state and a "Back up" action; an import finished;
   an import failed. Ask for authorisation at the right moment, not at launch,
   and do nothing noisy when it is refused.

6. The live test, and the reason this session exists. Everything below has
   never run against a card through the app — the CLI side is covered, the app
   driving it is not. I will have a card in the reader; ask me if you need it
   inserted or removed. Check, and report what you see rather than what should
   happen:
   - insert, and the panel notices without a poll;
   - the import action, with the progress bar actually moving — this is what
     --progress ndjson was added for in 1.2.0 and it has never fed a real
     progress bar;
   - stop mid-import, then resume, and confirm no .part is left behind;
   - back up a single day from the day strip's right-click menu;
   - eject with and without a full backup, so both branches of the CLI's gate
     are seen through the UI;
   - the removable-volume permission prompt: confirm it appears, that the app
     works once granted, and note in the README that every rebuild re-asks,
     because TCC keys the grant to the ad-hoc signature's cdhash.
   If no card is available, say so and stop short of claiming any of it works.

7. Only if there is time left, and droppable without blocking the build:
   - automatic import on insertion, opt-in, a Settings toggle off by default;
     a Fujifilm card that is not fully backed up starts an import when
     inserted, and it never ejects on its own whatever "Eject after a clean
     import" says;
   - a String Catalog, English (source) and French, for every user-facing
     string: Views/Presentation.swift, FujimmPanel, CardPlatter, PanelChrome,
     SettingsView, the eject alert and the notifications.
   If you cut either, say so explicitly in the PR rather than leaving it
   implied.

Also check on screen what snapshots cannot show, and tell me which values you
kept: the real Liquid Glass of the panel (adjust GlassMenuTheme.fujimm's
glassTint, 0.42 black today, if it is too dark or too light), and the day
strip under a two-finger trackpad swipe and under a mouse with the chevrons.

Constraints: run `swift run FujimmBar --snapshot .build/shots` after every UI
change and look at the PNGs. Do not change GlassMenuKit's public API without
saying why — it is meant to be reused elsewhere. Zero dependencies in the root
package. Small conventional commits, each with a why in the body, and both
test suites green before every one. Push the branch and report CI. Do not
merge and do not tag: I do that.

Done means: `scripts/bundle-app.sh` produces an app I can drag to
/Applications and launch, the login item works, the panel reacts to a card
without polling, an import runs from the UI with a live progress bar, the
README tells someone else how to install it and what it is unsigned, and
anything in docs/menubar-app.md the work makes out of date is fixed in the
same pull request.
```

---

## Why it is one session and not four

Notarization was the only part of the original phase 2 that needed something
the author does not have. Removing it collapses "build a bundle", "sign it",
"get it notarized" and "distribute it" into one scripted step, and the rest of
phase 2 was already written as independent pieces.

The risk is a long session, so the brief is ordered by what a build needs: 1–3
produce something installable, 4–5 make it worth keeping running, 6 is the
verification that must not be skipped, and 7 is explicitly droppable. A
session that runs out of room after 6 still ends in a shippable build.

## What is not in it

- **An icon.** Not code, and not something to invent. The bundle script picks
  one up when it appears.
- **Automatic updates.** Sparkle wants a signed feed. Downloads are manual.
- **Phase 3 preview thumbnails.** Still optional, still needs a per-day file
  list from the CLI first.
