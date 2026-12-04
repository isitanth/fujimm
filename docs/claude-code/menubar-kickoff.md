# Claude Code briefs: FujimmBar

Two briefs, one per phase, to run in order. Start a Claude Code session at the
repository root and paste one; `CLAUDE.md` loads on its own. Each brief is
self-contained.

Before phase 1: run `assess-and-plan.md` (setup audit and development plan),
and merge `phase-1-hygiene` into `main` once its CI is green (CHANGELOG.md
was restored on it on 4 December; see docs/menubar-app.md, "Status").

---

## Phase 1: the CLI contract (release 1.2.0)

```text
Read CLAUDE.md, README.md and docs/menubar-app.md (sections "Decisions",
"Decisions taken" and "CLI contract") before writing code.

Goal: give the menu bar app in App/ what it needs from the CLI, without
changing anything for existing users. Branch: feature/cli-progress, from
feature/menubar-app.

0. Run `swift build -c release && swift test`. Everything should pass
   (CHANGELOG.md was restored for HelpTests). If anything fails, stop and
   tell me what before changing code.

1. Run `cd App && swift run FujimmBar --probe --live` with a card in the
   reader and tell me what it prints. If no card is available, say so and
   build a fixture folder instead (Tests/fujimmTests has helpers). This is
   the first real check of the dry-run status path.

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

5. Update --help (Options.helpText) and the README (JSON section), bump
   Options.version to 1.2.0 and add a "## 1.2.0" entry at the top of
   CHANGELOG.md (HelpTests checks that the newest entry matches --version).

Constraints: zero dependencies; keep orchestration in main.swift; every new
write path goes through PathSafety (there should be none); no `public`.
Commit in small conventional commits with a why in the body. Run
`swift build -c release && swift test` before each commit. Push the branch
and report CI status. Do not merge, do not tag: I will.

When done, list what changed in the JSON contract and anything in
docs/menubar-app.md that is now out of date, and fix that doc.
```

---

## Phase 2: the real menu bar app

```text
Read CLAUDE.md and docs/menubar-app.md first, especially "Final design" and
"Decisions taken". App/ holds the app with its final panel design, running
on demo data or, with --live, on the fujimm binary. Keep its architecture:
the app calls the fujimm binary and shows the answer; it never
re-implements import policy. Keep the panel design as it is: layout, row
anatomy, action shapes, colours. Ask me before changing any of it.

Goal: turn it into an app I can keep running. Branch: feature/menubar-bundle,
from the branch that has phase 1.

1. scripts/bundle-app.sh: build the CLI (root package) and the app (App/)
   with -c release, assemble App/build/FujimmBar.app (Info.plist:
   LSUIElement, bundle id com.isitanth.FujimmBar, version from
   Options.version), copy the fujimm binary into Contents/MacOS, ad-hoc
   sign (Developer ID later). The app always uses this embedded copy;
   CLIEngine already finds it through Bundle.main, and FUJIMM_PATH stays as
   a development override. Remove the setActivationPolicy call once
   LSUIElement is set.

2. Open at login with SMAppService.mainApp, wired to the Settings toggle.

3. Replace the 20 s poll in BarStore with a DiskArbitration session (disk
   appeared, disappeared, description changed) on the main queue. Keep the
   NSWorkspace observers.

4. Notifications (UserNotifications), one per event: a camera card was
   inserted, with its backup state and a "Back up" action; an import
   finished or failed.

5. Automatic import, opt-in: a Settings toggle "Back up new cards
   automatically", off by default. When on, a Fujifilm card that is not
   fully backed up starts an import on insertion. It never ejects on its
   own, whatever "Eject after a clean import" says.

6. A String Catalog, English (source) and French, for every user-facing
   string: Views/Presentation.swift, FujimmPanel, CardPlatter, PanelChrome,
   SettingsView, the eject alert and the notifications. The app follows the
   Mac's language.

7. Check on screen what snapshots cannot show, and report:
   - the real Liquid Glass of the panel: adjust GlassMenuTheme.fujimm's
     glassTint (0.42 black today) if it is too dark or too light, and say
     which value you kept;
   - the day strip: two-finger swipe on a trackpad, chevrons with a mouse.

8. Live-test with a real card: insert, check status, mount/unmount, eject
   with and without a full backup, import with progress, stop mid-import and
   resume, back up a single day from the strip's right-click menu.

After every UI change run `swift run FujimmBar --snapshot .build/shots` and
look at the PNGs. Do not change GlassMenuKit's public API without saying
why; it is meant to be reused elsewhere. Conventional commits, push the
branch, report CI. Do not merge.
```
