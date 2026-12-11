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

**Superseded on 7 December 2026 by `phase-2-ship.md`.** This brief assumed
Developer ID signing and notarization; decision 7 in `docs/menubar-app.md`
dropped both, which collapses phase 2 into a single build. Use
`phase-2-ship.md` instead — it covers the same ground plus installing,
distributing and the live test through the panel, ordered so that a session
which runs long still ends in something installable.

The brief it replaced is in this file's history (`git log -p` on it) if the
Developer ID route is ever revisited.
