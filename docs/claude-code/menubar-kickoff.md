# Claude Code briefs: FujimmBar

Two briefs, one per phase. Start a Claude Code session at the repository root
and paste one. Each is self-contained; `CLAUDE.md` loads on its own.

---

## Phase 1: the CLI contract (release 1.2.0)

```text
Read CLAUDE.md, README.md and docs/menubar-app.md (sections "Decisions" and
"CLI contract") before writing code.

Goal: give the menu bar app in App/ what it needs from the CLI, without
changing anything for existing users. Branch: feature/cli-progress, from
feature/menubar-app.

0. CI has been red on main since 1b5f79c: that commit deleted CHANGELOG.md
   and HelpTests.testVersionMatchesTheChangelog still reads it. Run
   `swift test` to confirm, then ask me which fix I want: restore
   CHANGELOG.md (from 1b5f79c^), or make the test check --version against
   another source (Options.version vs the latest git tag, for instance).
   Get CI green before anything else.

1. Before changing code, run `cd App && swift run FujimmBar --probe --live`
   with a card in the reader and tell me what it prints. If no card is
   available, say so and build a fixture folder instead (Tests/fujimmTests
   has helpers). This is the first real check of the dry-run status path.

2. Add `byDay` to the --json summary (dry run and real run), as specified in
   docs/menubar-app.md: day, photos, videos, other, bytes, planned, skipped.
   Additive only: schemaVersion stays 1, every existing key keeps its name,
   type and meaning. The nothing-to-import shape is unchanged.

3. Add `--progress ndjson`, valid only together with --json (usage error,
   exit 2, otherwise). Progress lines as specified, on file boundaries and at
   most every ~100 ms inside a large file; the summary stays the last line.
   Without the flag, stdout must be byte-for-byte what 1.1.1 prints.
   Ctrl-C keeps its behaviour: partial removed, summary printed, exit 130.

4. Tests in Tests/fujimmTests, driving the binary like the existing suites:
   byDay totals equal the top-level counts; every progress line parses;
   indexes increase; the last line is the summary; exit codes unchanged; no
   progress line without the flag; --progress without --json is exit 2.

5. Update --help (Options.helpText), the README (JSON section, exit codes if
   touched) and bump Options.version to 1.2.0, plus CHANGELOG.md if step 0
   brought it back.

Constraints: zero dependencies; keep orchestration in main.swift; every new
write path goes through PathSafety (there should be none); no `public`.
Commit in small conventional commits with a why in the body. Run
`swift build -c release && swift test` before each commit. Push the branch
and report CI status. Do not merge, do not tag: I will.

When done, list what changed in the JSON contract and anything in
docs/menubar-app.md that is now out of date, and fix that doc.
```

---

## Phase 2: a real menu bar app

```text
Read CLAUDE.md and docs/menubar-app.md first. App/ holds a working SwiftUI
mockup (GlassMenuKit + FujimmBar). Keep its architecture: the app calls the
fujimm binary and shows the answer; it never re-implements import policy.

Goal: turn the mockup into an app I can keep running. Branch:
feature/menubar-bundle, from the branch that has phase 1.

1. scripts/bundle-app.sh: swift build -c release for both packages, assemble
   App/build/FujimmBar.app (Info.plist: LSUIElement, bundle id
   com.isitanth.FujimmBar, version from the CLI's Options.version), copy the
   fujimm binary into Contents/MacOS, ad-hoc sign (Developer ID later). The
   engine already finds it with Bundle.main.url(forAuxiliaryExecutable:).
   Remove the setActivationPolicy call once LSUIElement is set.
2. Open at login with SMAppService.mainApp, wired to the Settings toggle.
3. Replace the 20 s poll in BarStore with a DiskArbitration session (disk
   appeared, disappeared, description changed) on the main queue. Keep the
   NSWorkspace observers.
4. Notifications (UserNotifications): a card was inserted (with its backup
   state), an import finished or failed. One notification per event.
5. A String Catalog with English and French for every string in
   Views/Presentation.swift, FujimmPanel and SettingsView.
6. Live-test with a real card: insert, check status, mount/unmount, eject
   with and without a full backup, import with progress, stop mid-import and
   resume. Report what you saw.

After every UI change run `swift run FujimmBar --snapshot .build/shots`
and look at the PNGs. Do not touch GlassMenuKit's public API without saying
why; it is meant to be reused elsewhere. Conventional commits, push the
branch, report CI. Do not merge.
```
