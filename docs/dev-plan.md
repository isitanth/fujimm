# Development plan: keeping main green through phases 1 and 2

Written 4 December 2026, from the assessment briefed in
[`docs/claude-code/assess-and-plan.md`](claude-code/assess-and-plan.md), and
agreed before phase 1 starts. It records what the setup was, the rules the
work follows from here, and the ordered steps. Status of the app itself stays
in [`docs/menubar-app.md`](menubar-app.md).

## Why this exists

CI was red on `main` from 19 September to 4 December, and nobody noticed for
eleven weeks. The cause is worth stating plainly, because the rule that
follows from it is the main thing this document adds:

`1b5f79c` ("chore: drop internal notes") deleted `BACKLOG.md`,
`NEXT-SESSION.md`, `RELEASE-1.1.0.md` **and `CHANGELOG.md`** — 2,595 lines.
The first three are local working notes. The fourth is read by
`HelpTests.testVersionMatchesTheChangelog`, which compares `--version`
against the newest `## ` entry. Every run since failed on
`NSCocoaErrorDomain Code=260`, one test out of thirty-four, in a job whose
other steps all passed.

`feature/menubar-app` branched from that `main` and inherited the deletion,
so the whole app mockup was built on a red branch. `051589f` on
`phase-1-hygiene` restores the file; merging that branch into
`feature/menubar-app` (`32f55d6`) turned the feature branch green.
`main` stays red until the same merge lands there.

**`CHANGELOG.md` is a tested file, not a note.** So is anything else a test
reads from the repository root.

## State at the time of writing

| | |
|---|---|
| CLI | 1.1.1, tags `v1.0.0` `v1.1.0` `v1.1.1`, 34 tests, 0 warnings |
| `main` | `1b5f79c`, **red**, no `CHANGELOG.md` |
| `phase-1-hygiene` | `051589f`, green, 3 commits ahead of `main`, not merged |
| `feature/menubar-app` | `75293b2`, green, contains `phase-1-hygiene` and `App/` |
| CI | `macos-15`: Swift 6.1.2, Xcode 16.4, macOS 15.8.2; 1–2 min; builds the CLI only |
| Local | Swift 6.4.2, Xcode 27.2, macOS 27.2.1 |
| `App/` | builds in 3 s, 0 warnings, no test target, never built in CI |

Four code paths are compiled nowhere but on the author's Mac — the real
Liquid Glass branches behind `#if compiler(>=6.2)` and
`#available(macOS 26)`: `GlassMenuKit/Controls.swift:113` and `:169`,
`Layout.swift:69`, `GlassPanel.swift:119`. Xcode 16.4 is Swift 6.1, so
`macos-15` would not compile them even if it built `App/`.

## Rules

1. **`main` is always green.** It is only ever updated by a pull request
   whose CI is green. If `main` breaks, nothing else happens until it is
   fixed.
2. **Branch names.** `feature/*` for a feature, `fix/*` for a fix, `chore/*`
   for tooling, `vX.Y.Z` for a release. A phase branch starts from the branch
   carrying the previous phase, not from `main`.
3. **One pull request per step.** Small, reviewable, one subject.
4. **The author merges, tags, deletes branches, removes worktrees and changes
   GitHub settings.** Agents create branches, commit, push and report CI.
5. **Conventional commits**, imperative subject, body saying why and what the
   alternative was (`CLAUDE.md`).
6. **`CHANGELOG.md` gets its entry in the `release:` commit that bumps
   `Options.version`**, never afterwards. `HelpTests` fails until they agree.
7. **Documentation changes in the pull request that changes the behaviour**,
   not in a docs pull request that follows.
8. **Sharing the repository between agents.** Claude Code works in the
   checkout at the repository root, on `feature/*`, `fix/*` and `chore/*`
   branches. Other agents (opencode and the rest) work in their own
   worktrees, on their own branches, and touch neither `main` nor the phase
   branches. A worktree with no work in progress is removed: while it exists
   its branches cannot be deleted.

## Steps

### a) Before phase 1

| # | Step | Files | Verified by | Who |
|---|---|---|---|---|
| a1 | Merge `phase-1-hygiene` into `main` by pull request | — | a green CI run on `main` | author |
| a2 | Delete the merged release branches `v1.1.0` (local) and `v1.1.1` (local and remote) | — | `git branch -vv` | author |
| a3 | Remove the three opencode worktrees pinned at `88ceab0`, or keep them deliberately | — | `git worktree list` | author |
| a4 | Ignore the PNG scratch folders | `.gitignore` | `git status` clean | agent |
| a5 | `actions/checkout@v4` → `@v5` | `.github/workflows/ci.yml` | run with no Node 20 warning | agent |
| a6 | Unit tests for the pure logic in `App/` | `App/Package.swift`, `App/Tests/FujimmBarTests/` | `cd App && swift test` | agent |
| a7 | A CI job building and testing `App/` on `macos-26` | `.github/workflows/ci.yml` | the job compiles the four Liquid Glass branches | agent |
| a8 | Shared Claude Code settings enforcing the invariants | `.claude/settings.json` | a denied command is refused | agent |
| a9 | Documentation drift | `README.md`, `App/README.md` | reading | agent |
| a10 | Branch protection on `main`: CI required, no force-push | GitHub settings | — | author |

a1 comes first: everything else stacks on a proven base or on nothing.
a4–a9 land together on `chore/dev-plan`. a10 last, once CI has a shape worth
requiring.

What `App/` deserves unit tests for, in order of value — all of it pure, no
screen and no card:

1. `CLIEngine.decode(line:)` — the boundary with the JSON contract, which is
   what phase 1 changes.
2. The CLI JSON shapes: a normal summary, `{"status":"no-card"}`,
   `{"status":"nothing-to-import"}`.
3. `BackupState` from a `RunSummary` (the fully / partly / not thresholds).
4. `DayBucket(entry:)` from a `byDay` entry.
5. `pagesFromEnd(_:size:)` — paging from the end, at 0, 1, 5, 6 and 11 items.
6. `Fmt` — bytes, rates, durations.

### b) During phases 1 and 2

**Phase 1 is done when:**

- `byDay` is in the dry-run and real-run summaries, `schemaVersion` is still
  1, and no existing key changed name, type or meaning;
- `--progress ndjson` without `--json` is a usage error (exit 2), and without
  the flag stdout is byte-for-byte what 1.1.1 prints;
- tests cover: `byDay` totals equal the top-level counts, every progress line
  parses, indexes increase, the last line is the summary, exit codes
  unchanged, no progress line without the flag;
- `--help`, the README's JSON section, `CHANGELOG.md` and `Options.version`
  agree;
- `swift build -c release && swift test` ran before every commit;
- `swift run FujimmBar --probe --live` ran **with a card in the reader** and
  its output was reported — the first real exercise of the status path.

**Phase 2 is done when:**

- `scripts/bundle-app.sh` produces `App/build/FujimmBar.app` whose embedded
  `fujimm` was built from the same checkout, not copied from `PATH`;
- `cd App && swift test` is green;
- `swift run FujimmBar --snapshot` was re-rendered and the PNGs were looked
  at after every UI change;
- the on-screen checks (real Liquid Glass, the day strip's swipe) and the
  real-card checks in the phase 2 brief were done and reported;
- `docs/menubar-app.md` was updated in the same pull request.

### c) Releasing 1.2.0 and the app

1. Branch `v1.2.0` from `main`, once phase 1 is merged.
2. A `## 1.2.0` entry at the top of `CHANGELOG.md` and
   `Options.version = "1.2.0"` in the same `release:` commit.
3. `swift build -c release && swift test` — `HelpTests` proves the two agree.
4. Pull request, green CI, merge, tag `v1.2.0` on the merge commit (author).
5. `./install.sh` from the tag, then `fujimm --version`.
6. For the app: `bundle-app.sh` at the same tag, ad-hoc signed; Developer ID
   and notarization when it is distributed.

## Risks carried into the phases

| Risk | Level | Held by |
|---|---|---|
| `main` red, so 1.2.0 would start from an unproven base | high | a1 |
| `byDay` and `--progress` change the JSON, which is API | medium | phase 1 tests |
| A CI job for `App/` writing PNGs into the checkout would fail the "working tree is clean" step | medium | a7 builds and tests only; rendering the panels stays local, where the PNGs are actually looked at |
| Merge order between `phase-1-hygiene`, `feature/menubar-app` and the phase branches | medium | rule 2 |
| The Liquid Glass paths compile only on the author's Mac | medium | a7 |
| Nothing has ever been tested with a real card: status, mount, unmount, eject, import | medium | phase 1 step 1, phase 2 step 8 |
| Three opencode worktrees pin `88ceab0`, blocking branch deletion | low | a3 |
| `Claude outputs/` untracked at the root, 5.3 MB of PNG | low | a4 |
| Machine-specific paths in `.claude/settings.local.json` | low | a8 |

No test needs a real SD card: the suite drives the binary against synthetic
fixture cards.
