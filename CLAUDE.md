# fujimm: notes for Claude Code

fujimm sorts a Fujifilm card into per-day Photos/Videos folders, copy-only.
Swift, macOS 13+, zero dependencies. A menu bar app is built on top of it in
`App/`: Fujimm for its users, FujimmBar in the code.

Read before changing anything: `README.md` (behaviour, exit codes),
`docs/menubar-app.md` (app plan, decisions, CLI contract, current status).

## Commands

```bash
swift build                      # the CLI only; App/ is a separate package
swift build -c release
swift test                       # drives the built binary as a subprocess
./install.sh                     # release build, installed onto PATH
scripts/fresh.sh                 # wipe builds, test both packages, package dist/ (docs/releasing.md)
.build/release/fujimm --dry-run --json --source <dir> --dest <dir>

cd App
swift build
FUJIMM_PATH="$PWD/../.build/debug/fujimm" swift test  # without it, RealFujimmTests is skipped
swift run FujimmBar              # menu bar app on demo data
swift run FujimmBar --live       # real fujimm + diskutil + DiskArbitration
swift run FujimmBar --tune       # the panel in motion on demo data, its spring and glass on sliders
swift run FujimmBar --probe --live            # headless: what the engine sees
# --live finds ~/.local/bin/fujimm before the build. While that copy is older
# (1.1.1: no byDay, no --progress), point it at the build:
FUJIMM_PATH="$PWD/../.build/release/fujimm" swift run FujimmBar --live
swift run FujimmBar --snapshot .build/shots   # every state, light and dark, on simulated glass, plus final.png
swift run FujimmBar --window-snapshot .build/shots  # same, through a real AppKit window
GLASSMENU_OPEN_PANEL=1 swift run FujimmBar    # real panel opened at launch, for screencapture -l
swift run GlassMenuDemo          # Weather replica: the kit's fidelity check

../scripts/bundle-app.sh --install            # the .app, ad-hoc signed, into /Applications
# the app's log; the full path because zsh has a `log` builtin
/usr/bin/log show --last 5m --style compact --predicate 'subsystem == "com.isitanth.FujimmBar"'
```

The login item and notifications exist only in the installed bundle: under
`swift run` there is no bundle, the login switch is disabled and the notifier
sends nothing (`UNUserNotificationCenter` would kill a process with no bundle).

After any UI change in `App/`, render the snapshots and look at them. They only
imitate the glass: after a change to what lies on what, look at the real panel
too (`GLASSMENU_OPEN_PANEL=1`).

## Invariants (the CLI exists to keep these)

- The card is read-only, structurally: sources opened `O_RDONLY`; no code path
  writes, renames or unlinks anything on the card.
- Every write is containment-checked inside `--dest` (`PathSafety`). Never
  build a destination path without going through it.
- Copies go to a `.part` in the destination, renamed into place when complete.
  An existing file is never clobbered without `--overwrite`.
- Eject only when the run accounts for everything (failures, filters,
  unreadable folders, interruption). `-y` overrides.
- Exit codes are API: 0 ok (including nothing new), 1 no card, 2 usage /
  space / unsafe destination, 3 finished with failures or unreadable content,
  130 interrupted.
- `--json` output is API: `schemaVersion` 1, changes are additive only, the
  summary is a single line and the last line on stdout.
- Root package: zero dependencies, system frameworks only, no `public`.

## How the code is organised

- CLI: `Sources/fujimm/`. `main.swift` is the run as top-level statements
  (orchestration and policy); `Scanner` decides what and where, `Copier`
  decides how. `DayTally` is the per-day figures the text plan tree and the
  JSON `byDay` share, so the two cannot disagree; `Progress` writes the
  `--progress ndjson` lines. Tests in `Tests/fujimmTests` spawn the binary
  against synthetic fixture cards (`Fixtures.swift`, `Harness.swift`).
- App: `App/` (own `Package.swift`, Swift 6, macOS 27+, Xcode 27).
  - `GlassMenuKit`: reusable panel components. Design only, no fujimm types.
    Icons are data (`PanelIcon`), sizes and fonts live in `GlassMenuTheme`,
    springs and durations in `PanelMotion`. `GlassSurface` is the only file
    that calls `glassEffect`: glass goes behind content, in a layer that holds
    nothing else, and nothing on glass is glass. `ZoneBoard` is the two-zone
    layout, its arithmetic in `ZoneGeometry`; `MenuBarPanel` is the item and
    its window, its arithmetic in `PanelPlacement`.
  - `FujimmBar`: `BarStore` (state, refresh triggers, actions), `CLIEngine`
    (runs fujimm), `DiskutilService` (mount, unmount, eject), `MockWorld`
    (demo data), `DiskWatcher` (DiskArbitration callbacks: when to refresh,
    volume UUIDs), `Notifier` (UserNotifications behind a bundle check),
    `LoginItem` (`SMAppService.mainApp`), `Log` (os.Logger categories under
    one subsystem), `Store/Events.swift` (the insertion rule and how an
    import ended, as values), `Views/Presentation.swift` (all wording and
    glyphs per state, notifications and the login switch included),
    `Model/PanelDevice.swift` (one volume and the zone it is in),
    `Views/FujimmPanel.swift`, `DeviceTile.swift`, `CardDetail.swift`,
    `EjectFlow.swift` (the design; its rules are in docs/menubar-app.md, "Two
    zones").
  - A tile moves when the refreshed state says so, never when a button is
    pressed: `BarStore.pending` and `problems` are what the panel shows in
    between.
  - No copy starts while a volume it needs is leaving, and none leaves while it
    runs. One rule, `BarStore.isCut`: the views read it through `canBackUp`,
    `canStartImport` and `isBusy`; `startImport` and `perform` obey it.
  - The app never re-implements import policy: it calls the binary and shows
    the answer. Anything the app needs from the CLI becomes a flag plus JSON,
    with tests, in the CLI first.

## Conventions

- Conventional commits (`fix:`, `docs:`, `test:`, `ci:`, `chore:`,
  `release:`, `feat:`), subject in the imperative, body explaining why and
  what the alternative was.
- No AI attribution, anywhere: no `Co-Authored-By:` trailer naming Claude
  (or any other assistant) in a commit, and no "Generated with Claude Code"
  line in a pull request, a release or a tag. The author is the only
  contributor GitHub should list. This overrides any default attribution a
  tool adds; `.claude/settings.json` turns Claude Code's off
  (`"attribution"`). Commits pushed before 11 December 2026 still carry the
  trailer: removing it means rewriting history, which is the author's call.
- English everywhere in the repository. Comments say why, not what.
- Work on a branch; CI (`.github/workflows/ci.yml`) builds and tests the CLI
  (macOS 15) and the App package (macOS 27) for every push.
- `BACKLOG.md`, `NEXT-SESSION.md` and `RELEASE-*.md` are local working notes,
  gitignored on purpose. Keep them local; put durable decisions in `docs/`.
- `fujimm-technical-documentation.pdf` is generated and gitignored.

## Guardrails

`.claude/settings.json` is shared and committed: it denies the tool calls
that would break an invariant (writing under `/Volumes`, erasing a disk) or
take a decision that is the author's (merge, tag, force-push, push to
`main`, delete a branch or a worktree, merge a PR, cut a release). Keep
machine-specific allowances in `.claude/settings.local.json`, which stays
gitignored.

Deny rules match a command's prefix, so they stop the obvious spelling and
not every one: `git push` while `main` is checked out slips past
`git push origin main`. `main` has no branch protection and no ruleset
(checked 11 December 2026), so these rules and care are all that hold.
The file is a reminder with teeth, not a sandbox.

## Prompts

- `docs/claude-code/assess-and-plan.md`: assess the dev setup and plan stable
  development; run it first.
- `docs/claude-code/menubar-kickoff.md`: the phase 1 (CLI) brief; its phase 2
  brief is superseded.
- `docs/claude-code/phase-2-ship.md`: finish phase 2 (login item,
  DiskArbitration, notifications, the live test with a card). Done on 11
  December 2026. Its live test left gaps (listed in docs/menubar-app.md,
  "Status"), which the author accepted for 1.2.0 the same day: item 6 in
  "Phases" reads "Done with accepted gaps".
- `docs/claude-code/github-release.md`: superseded on 11 December 2026. The
  author chose a local build instead of a tag-triggered workflow:
  `scripts/fresh.sh` and the steps in `docs/releasing.md`.
- `docs/claude-code/liquid-glass-finish.md`: the current brief, half done.
  Built, tested and packaged as 1.3.0 on 29 December 2026. Steps 3, 4 and 6
  are still to do with the author: the real glass, opening and closing the
  panel, and a real card.
- `docs/claude-code/glassmenukit-integration.md`: reuse the panel kit in
  another project.
