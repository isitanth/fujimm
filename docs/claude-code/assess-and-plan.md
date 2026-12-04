# Claude Code brief: assess the setup and plan stable development

Run this before the phase 1 and phase 2 briefs (menubar-kickoff.md). Start a
Claude Code session at the repository root and paste the block. It reads and
measures first, proposes a plan, and changes nothing until it is approved.

```text
Read CLAUDE.md, README.md, docs/menubar-app.md and
docs/claude-code/menubar-kickoff.md before anything else.

Context: fujimm is a Swift CLI (1.1.1, zero dependencies, tested by driving
the built binary) with a SwiftUI menu bar app in App/ (separate package,
final panel design done, demo data or --live on the real binary). Two
phases are briefed next: CLI 1.2.0 (byDay, --progress ndjson) and the real
app (bundle, DiskArbitration, notifications, opt-in auto-import, EN/FR).
Before they start I want the development setup assessed and a plan that
keeps development smooth and stable: main always green, nothing lost, each
phase landing in small reviewable steps.

Until I approve the plan, change nothing: no file edits, no commits,
branches, tags, merges, deletions, GitHub settings or CI re-runs. Read-only
commands only (git, gh, ls, cat, grep), plus swift build / swift test /
swift run, which only write under .build. Use a temporary directory for any
output.

PART 1: ASSESS. For each point, give the evidence (command and what it
showed), not an impression.

1. Git and GitHub: local and remote branches, ahead/behind, merged but not
   deleted, worktrees (including those created by other tools), untracked
   files, tags vs Options.version vs CHANGELOG.md, PRs and issues.
2. CI: what .github/workflows/ci.yml builds and tests and what it misses
   (App/ is not built); runner image and Xcode version vs the local
   toolchain (swift --version, xcodebuild -version, sw_vers); warnings in the
   latest runs (gh run view --log); run time.
3. Local builds and tests: root `swift build -c release && swift test`;
   `cd App && swift build`; `swift run FujimmBar --snapshot <tmp>` and
   `--window-snapshot <tmp>`; count warnings. App/ has no test target: list
   what deserves unit tests (decoding the CLI's JSON including the no-card
   and nothing-to-import shapes, BackupState from a RunSummary, DayBucket
   from byDay, CLIEngine.decode(line:), pagesFromEnd, Fmt).
4. Toolchain drift: local Xcode/Swift/macOS vs CI vs the packages' minimums
   (CLI: macOS 13, Swift 5.9; App: macOS 14, tools 6.0; Liquid Glass behind
   #if compiler(>=6.2) and #available(macOS 26)). Which code paths CI never
   compiles, and whether a newer runner image exists.
5. Claude Code setup: is CLAUDE.md accurate against the code; what lives in
   .claude/settings.local.json (gitignored) and what should move to a shared
   .claude/settings.json; permission rules that would enforce the
   invariants (never write under /Volumes, never delete on a card, no
   force-push, no push to main); hooks worth having; the prompts in
   docs/claude-code.
6. Docs consistency: README, CLAUDE.md, docs/menubar-app.md, App/README.md
   and the briefs against the code (flags, file names, status table).
7. Release process: how 1.1.0 and 1.1.1 shipped (release branches, PRs,
   tags), what 1.2.0 needs, and how install.sh and the future app bundle
   will be sure to ship the same binary.
8. Risks for phases 1 and 2: anything that could break the CLI's invariants
   or the JSON contract; merge order between phase-1-hygiene,
   feature/menubar-app and the phase branches; tests that need a real SD
   card; machine-specific paths or settings.

Known so far, to verify rather than assume:
- main is red since 1b5f79c (it deleted CHANGELOG.md, which HelpTests
  reads); phase-1-hygiene restores it, is green, and is not merged;
- feature/menubar-app contains phase-1-hygiene and App/, and is green;
- local branches v1.1.0 (remote gone) and v1.1.1 (merged in PR #2, remote
  still there);
- three opencode worktrees (g1/g2/g3, "feature-1/omlx-server-...") pinned
  at 88ceab0, outside the repository folder;
- an untracked "Claude outputs/" folder of PNG renders at the root;
- actions/checkout@v4 raises a Node 20 deprecation warning;
- App/ is never built or tested in CI.

PART 2: PLAN.

- Findings table: area | finding | evidence | risk (high/medium/low) | fix |
  effort.
- Target workflow, as rules I can keep: branch naming, one PR per step,
  CI green required before merge, who merges and tags (me), commit
  conventions (CLAUDE.md), when CHANGELOG.md and the docs are updated, and
  how several agents (Claude Code, opencode, others) share the repository
  without stepping on each other (worktrees, branch ownership).
- Ordered steps in three groups:
  a) before phase 1: merge order, stale branches and worktrees, CI for App/,
     an App test target, shared Claude Code settings and guardrails,
     .gitignore;
  b) during phases 1 and 2: definition of done for each phase, the checks
     to run, the docs to update;
  c) releasing 1.2.0 and the app: a checklist.
- For each step: what changes, in which files, how it is verified, and
  whether it needs me (merges, deletions, GitHub settings such as branch
  protection).
- The decisions you need from me, as short questions, at most three.

Rules throughout: never write under /Volumes; keep the CLI's invariants and
JSON contract (CLAUDE.md); do not delete, merge, rebase, force-push, tag,
change GitHub settings or remove worktrees yourself, list those for me.
Answer me in French; write repository files in English.

Once I approve: write the plan to docs/dev-plan.md on a branch
chore/dev-plan from feature/menubar-app, then carry out the steps marked as
yours, one conventional commit each, running the checks listed for each.
Push, report CI, and stop before phase 1.
```
