# Claude Code brief: fujimm 1.2.0 on GitHub, the CLI and a DMG

> **Superseded on 11 December 2026.** The author asked for the release without
> the workflow this brief plans: `scripts/fresh.sh` builds the files locally
> and `docs/releasing.md` lists the publishing steps. Kept for the reasoning.

One session, **after phase 2** (`docs/claude-code/phase-2-ship.md`) is
finished and pushed. It adds `scripts/fresh.sh` (wipe earlier builds,
rebuild and test everything, produce the release files) and a release
workflow that builds those files on GitHub from the tag. It writes the install
documentation and opens one pull request. It ends with the exact commands
the author runs to merge, tag, check the draft and publish. The session never
merges, tags or publishes.

How to start it: a new Claude Code session at the repository root, on
`feature/menubar-bundle`, once the phase 2 session has pushed. Paste the
block below. Put `ultracode` before it to let the session run agent
workflows. If phase 2 is not finished, the session stops at its first step.

Two decisions in the brief are the author's to confirm before pasting:

- **`scripts/fresh.sh`, not `script/fresh.sh`.** The repository already has
  `scripts/`, where `bundle-app.sh` lives. If you want `script/`, replace
  every `scripts/fresh.sh` in the block (about ten places) and the
  parenthesis in "What I want" item 2; you would then have two script
  folders.
- **The release runner.** The DMG should be built with the Xcode that the
  panel was checked on: Xcode 27.2 here. `macos-26` runners have Xcode 26;
  GitHub's `xcode-27` image defaults to 27.1 with 27.2 installed beside it.
  The brief selects 27.2 on `xcode-27`, and says to name the Xcode in the
  pull request if that is not possible.

The file is not named `release-….md` on purpose: `.gitignore` ignores
`RELEASE-*.md`, and on this checkout `core.ignorecase` is true.

---

```text
Goal: release fujimm 1.2.0 on GitHub. The CLI as before (a tarball, like
1.1.1) and, for the first time, the menu bar app FujimmBar as a DMG. Talk to
me in French. Everything you write in the repository is in English.

Read first: CLAUDE.md; README.md ("Install", "FujimmBar, the menu bar app");
docs/menubar-app.md ("Status", "Decisions" 7, "Phases"); CHANGELOG.md;
scripts/bundle-app.sh; install.sh; .github/workflows/ci.yml;
.claude/settings.json.

WHERE THINGS STAND (written 8 December 2026, before the phase 2 session
changed the branch: re-check all of it, commit ids included, with read-only
commands. `git tag` is denied even for listing, so use `git for-each-ref
refs/tags`, `git ls-remote --tags origin` and `gh release list`)

- github.com/isitanth/fujimm, public. main is at da0e172 (1.1.1 plus the
  phase-1-hygiene merge).
- feature/menubar-bundle (eab3853 on 7 December, then the panel commits of
  8 December and phase 2's on top) contains three other branches. feature/cli-progress is PR #5, open, with base chore/dev-plan.
  chore/dev-plan is PR #3, open, with base feature/menubar-app.
  feature/menubar-app has no PR. These are stacked PRs: neither one targets
  main. Running `git merge-tree --write-tree origin/main
  feature/menubar-bundle` shows no conflict.
- Phase 2 comes first. The panel's own glass window (MenuBarPanel) and both
  briefs were committed on 8 December. The phase 2 session
  (docs/claude-code/phase-2-ship.md) then added the login item,
  DiskArbitration and notifications, and ran the live test through the
  panel with a card, which is the ship line in docs/menubar-app.md
  ("Phases").
- Options.version is 1.2.0. CHANGELOG.md's first "## " heading is 1.2.0, and
  HelpTests.testVersionMatchesTheChangelog requires that. 1.2.0 was never
  tagged. The latest release, v1.1.1, has an annotated tag and two assets:
  fujimm-1.1.1-macos-arm64.tar.gz and its .sha256. The checksum file is
  `shasum -a 256` output: the hash, two spaces, the bare file name.
- A remote BRANCH v1.1.1 sits beside the TAG v1.1.1, so always write tags as
  refs/tags/<name>, and never create a branch named like a version.
- What scripts/bundle-app.sh does today:
  - builds both packages with -c release;
  - assembles App/build/FujimmBar.app with the CLI embedded in
    Contents/MacOS and the version read from Options.version;
  - ad-hoc signs it, inner binary first, verifies the signature, and checks
    the embedded fujimm's --version;
  - --dmg also writes App/build/FujimmBar-<version>.dmg;
  - --install quits FujimmBar and replaces /Applications/FujimmBar.app.
- Toolchains differ. Here: Apple silicon, macOS 27.2.1, Xcode 27.2, Swift
  6.4.2. The ci.yml app job runs on macos-26: Xcode 26.6, Swift 6.3.3, SDK
  26 (run 47826139352). The CLI job is on macos-15. The glass code sits
  behind `#if compiler(>=6.2)` and compiles out on older Swift. The panel
  has only been checked on screen as an Xcode 27 build.
- Installed on this Mac, and in use: /Applications/FujimmBar.app (my build,
  which the phase 2 session installed) and ~/.local/bin/fujimm (the CLI on
  my PATH).
- Guardrails are thinner than CLAUDE.md says.
  - .claude/settings.json denies the usual spellings of merge, rebase, tag,
    force-push, push to main, gh release create and gh pr merge.
  - It does not block a tag pushed through a refspec, gh release edit or
    upload, gh workflow run, or gh pr close.
  - main has no branch protection and no ruleset. CLAUDE.md's sentence
    "Branch protection on main is what actually holds" is wrong; fix it in
    step 5.
  - The rules below hold because you follow them, not because anything
    stops you.

WHAT I WANT AT THE END

1. Everything on feature/menubar-bundle committed and pushed, CI green, one
   pull request to main.
2. scripts/fresh.sh: one command that wipes earlier build output and this
   repository's caches, rebuilds and tests everything from scratch, and
   leaves verified release files in dist/. (I first said "script/fresh.sh";
   it goes in scripts/, next to bundle-app.sh, so there is one scripts
   folder.)
3. .github/workflows/release.yml: pushing the tag v1.2.0 builds the release
   files on GitHub from the tagged commit and attaches them to a DRAFT
   release. The files people download come from the tag, not from my Mac.
4. README instructions to download and install the app (DMG) and the CLI
   (tarball), honest about the ad-hoc signature.
5. The exact commands for me: retarget, merge, tag, check the draft,
   publish. Then a checklist for once the release is public.

WHAT YOU MUST NOT DO

- These are mine: merge, rebase, tag, push to main, force-push, delete a
  branch, close or retarget a PR, and create, edit, upload to, publish or
  delete a release. Do not start the release workflow another way either:
  no workflow_dispatch, no `gh workflow run`, no API call. When a step
  needs one of these, stop and give me the exact command.
- Push only with `git push origin feature/menubar-bundle`, never a refspec
  with refs/tags/ or main in it. Never rewrite a pushed commit: fix forward
  with a new commit.
- Do not run scripts/fresh.sh --install, scripts/bundle-app.sh --install or
  ./install.sh, and do not let an agent run them. Do not write to
  /Applications or ~/.local/bin. They quit my running FujimmBar, replace the
  copies I use, and install.sh can fall back to sudo. You check --install
  by reading it and with `bash -n`; I run it.
- Never write under /Volumes. Never mount, unmount or eject a physical disk
  or card, or start an import, without my yes in the chat. A DMG this work
  built needs no yes: attach it read-only on a mktemp mountpoint and detach
  it afterwards (fresh.sh's Verify, the step 8 reviewers).

STEPS

0. Preflight. Stop and tell me if anything here fails.
   - `git branch --show-current` is feature/menubar-bundle.
   - Run `git fetch origin`. `git log origin/feature/menubar-bundle..HEAD`
     is empty.
   - Phase 2 is finished: docs/menubar-app.md ("Phases") marks items 3 to 6
     done, and "Status" records the live test with a card. If it does not,
     stop and tell me. This brief releases a finished phase 2.
   - `git status` is clean. If it is not, show me what is there, and commit
     nothing until I say what it is.
   - `gh auth status` passes.
   - At the root, `swift build -c release && swift test` passes. In App,
     the same passes. Note the test counts.
   - `.build/release/fujimm --version` prints `fujimm 1.2.0`.

1. Nothing to commit from earlier work: the panel and both briefs were
   committed on 8 December, and phase 2 committed its own. Go on to step 2.

2. The interface, before any script. Write the first section of
   docs/releasing.md (new). It holds: fresh.sh's flags and exit codes (0 ok,
   1 failed, 2 usage), the dist/ file names, what release-notes.md
   contains, and the runner label (step 4). Everything after this step
   depends on it.

3. scripts/fresh.sh.

   Flags:
     (none)        clean, build, test, bundle, package, verify, summary
     --dry-run     list what clean would delete, with sizes, then exit;
                   deletes and builds nothing
     --skip-tests  skip both swift test runs; the summary says so
     --ci          for CI and release.yml: skips the DerivedData step and
                   refuses --install
     --install     after a successful run, `scripts/bundle-app.sh --install`
                   then `./install.sh`. For me, in a terminal.
     -h, --help    printed from the header comment, as bundle-app.sh does
   The script never prompts in its own code: no `read`, nothing that waits
   for a key. The one exception is --install, which hands over to
   install.sh, and that can still ask for a sudo password as it does today.

   The root. Resolve the script's own symlinks (readlink -f exists on this
   macOS), then `ROOT=$(CDPATH= cd -P "$dir/.." && pwd -P)`. Before
   deleting anything, prove that ROOT is this repository:
   "$ROOT/scripts/fresh.sh" must be the running script (`-ef`), and
   "$ROOT/Sources/fujimm/Options.swift" and "$ROOT/App/Package.swift" must
   exist. Otherwise stop. The script works the same when run from any
   folder, through a symlink, or from a path with spaces.

   Clean. Every deletion goes through one function, which accepts only:
   a) exactly "$ROOT/.build", "$ROOT/App/.build", "$ROOT/App/build" and
      "$ROOT/dist", compared as strings. If one of them is a symlink, remove
      the link itself with `rm -f --` and never follow it;
   b) the temporary folders this run created, by their recorded paths (see
      Verify);
   c) DerivedData folders that pass every one of these checks:
      - each is a direct child of the DerivedData folder: FRESH_DERIVED_DATA
        if set (for tests; it must be an existing absolute folder, not / or
        $HOME), otherwise ~/Library/Developer/Xcode/DerivedData;
      - it is not a symlink and it has an info.plist;
      - its WorkspacePath, read with `plutil -extract WorkspacePath raw -o -
        info.plist`, matches `case "$P" in "$ROOT"|"$ROOT"/*)`. The root
        package records the root itself, so a sibling such as "Fujimm 2" or
        Fujimm-old must not match;
      - folders with no info.plist (ModuleCache.noindex and the like) are
        skipped;
      - the whole step is skipped when HOME is unset or empty, and with --ci.
   Refuse anything else with an error. Delete with `rm -rf -- "$path"`, the
   variable quoted, never a glob after a variable.
   Do not touch: .swiftpm/ (my Xcode schemes); "Claude outputs/"; the global
   SwiftPM and clang caches (other projects use them, and neither package
   has a dependency); /Applications; anything on PATH.
   Write for bash 3.2, the only bash on macOS and on the runners: no
   mapfile, no associative arrays, and guard empty arrays under set -u.

   Build and test:
   - at the root, `swift build -c release`, then `swift test`;
   - before the App build, read the compiler version from the number after
     "Apple Swift version". The driver's own version comes first on the same
     line here, so do not take the first number. Refuse anything below 6.2:
     the app would build with the glass compiled out, and the DMG would ship
     the material fallback without a word. This check is for the app; the
     CLI keeps its own floor;
   - in App, `swift build -c release`, then `swift test`.

   Bundle: call `scripts/bundle-app.sh --dmg` and do not copy its logic. Its
   build is incremental after yours, so it costs seconds; add no speed
   flags. Change bundle-app.sh for two things only, and keep it working when
   run on its own:
   - The DMG holds FujimmBar.app, an Applications link, and "Read me
     first.txt". That file says what the app is, that it is ad-hoc signed and
     not notarized, gives `xattr -dr com.apple.quarantine
     /Applications/FujimmBar.app` with one sentence on what it does, and
     links to the README on GitHub.
   - `hdiutil create` sometimes fails with "Resource busy" on GitHub's macOS
     runners, because XProtect holds the new image. Retry only on that
     message, at most 3 attempts. Before each attempt, `rm -f` the output DMG.
     Wait about 2, then 4, then 8 seconds, and print hdiutil's output each
     time (-quiet hides it). Do not kill XProtect.

   Package into dist/, and add dist/ to .gitignore. <v> comes from
   Options.version, read the way bundle-app.sh reads it.
     fujimm-<v>-macos-arm64.tar.gz           the CLI
     fujimm-<v>-macos-arm64.tar.gz.sha256
     FujimmBar-<v>-macos-arm64.dmg           the app
     FujimmBar-<v>-macos-arm64.dmg.sha256
     release-notes.md                        the release body
   - The tarball has the same layout as 1.1.1's. Look at that one first:
     `gh release download v1.1.1 --pattern '*.tar.gz' --dir <tmp>`, then
     `tar tzvf`. If your permissions ask before a download, ask me. Build
     the archive from a staging folder with COPYFILE_DISABLE=1: no ._ files,
     no extended attributes, no ./ prefix.
   - Make the .sha256 files with `shasum -a 256 <name>` run from inside
     dist/, so they hold bare file names, as 1.1.1's does.
   - release-notes.md: the CHANGELOG section for <v> (from "## <v>" to the
     next "## "), then a "Downloads" section. It covers:
     - the two files and what each one is;
     - the app: drag it to Applications, then the xattr command;
     - the CLI: extract, move fujimm onto PATH, and run
       `xattr -d com.apple.quarantine fujimm` if a browser downloaded it;
     - checking either file: `shasum -a 256 -c <file>.sha256`.

   Verify. This part always runs.
   - Make temporary folders with `mktemp -d
     "${TMPDIR:-/tmp}/fujimm-fresh.XXXXXX"` and record their paths when you
     make them. Never put a mountpoint inside the repository: clean deletes
     .build/.
   - `hdiutil verify` the DMG.
   - Attach it with `-readonly -nobrowse -noautoopen -mountpoint <tmp>/mnt`.
     Then check the app inside:
     - `codesign --verify --strict --verbose=2` passes;
     - Contents/MacOS/fujimm --version prints `fujimm <v>`;
     - CFBundleShortVersionString is <v>;
     - `lipo -archs` lists arm64;
     - "Read me first.txt" is there.
   - Detach by the mountpoint this run created (`hdiutil detach "$MNT"`),
     never by a /dev/disk number, with the same retry as create, then
     `hdiutil detach -force "$MNT"` if it still fails. Skip the detach when
     nothing was attached: the trap also runs on a Ctrl-C before the
     attach. Remove the mountpoint with `rmdir`, never `rm -rf`: if the
     volume is still mounted, rmdir fails loudly instead of walking into
     it.
   - Extract the tarball into a temporary folder and run its fujimm
     --version.
   - Run `shasum -a 256 -c` on both .sha256 files.
   - A trap does the detach, the rmdir and removal of the recorded folders
     on every exit, failures and Ctrl-C included. If that cleanup fails after
     every check has passed, it warns and does not fail the run.

   Summary: the version, each file in dist/ with its size and hash, whether
   tests ran, the time taken. Stages print as `==>` lines, as in
   bundle-app.sh. `set -euo pipefail`. Comments say why.

   Check fresh.sh yourself:
   - `bash -n`, plus shellcheck if it is installed (do not install it).
   - A real run, then a second real run on the already-built tree, then
     --dry-run. After that, `git status` shows only your edits.
   - On a throwaway copy, never this checkout:
     `C="$(mktemp -d)/fujimm copy"; rsync -a --exclude .build --exclude
     App/.build --exclude App/build --exclude dist ./ "$C/"`. The space in
     the name is deliberate. On that copy, with --skip-tests:
     - run the script through a symlink, and from another folder;
     - interrupt it the way Ctrl-C does, with SIGINT to its whole process
       group: `set -m; "$C/scripts/fresh.sh" --skip-tests & pid=$!`, wait
       until a stage is running (once while the DMG is attached), then
       `kill -INT -- -$pid; wait $pid`. Without `set -m`, a background job
       ignores SIGINT and the test proves nothing. Afterwards, `hdiutil
       info` shows no fujimm-fresh mountpoint, and no fujimm-fresh.* folder
       is left in $TMPDIR;
     - run it with FRESH_DERIVED_DATA pointing at a temporary folder that
       holds five entries: one whose info.plist names the copy's root, one
       that names root/App, one that names "<root> 2", one with no
       info.plist, and one symlink. Run --dry-run first, then for real.
       Only the first two may go.
     Nothing here points at the real ~/Library.

4. .github/workflows/release.yml, and the matching CI job.
   - The runner: the DMG must be built with the Xcode that the panel was
     checked on, Xcode 27, not the Xcode 26 on macos-26. GitHub announced an
     Xcode 27 runner image as generally available in October 2026 (label
     `xcode-27`). Confirm the label in the actions/runner-images README or
     the GitHub changelog. That image defaults to Xcode 27.1, with Xcode 27.2
     beside it. In release.yml and in the package job, select 27.2 at job
     level with `env: DEVELOPER_DIR:
     /Applications/Xcode_27.2.app/Contents/Developer`, after checking that
     path in the image README. The toolchain step prints `xcodebuild
     -version` and fails if it is not 27.2. If the image no longer has 27.2,
     use the 27.2.x it ships; if there is no xcode-27 label at all, use
     macos-26. Either way, name the Xcode that built the files in the PR.
   - release.yml:
     - on: push: tags: ['v*.*.*'], nothing else;
     - runs-on: that label; timeout-minutes: 45; permissions: contents:
       write; concurrency group release-${{ github.ref }},
       cancel-in-progress: false.
     Steps, in order:
     - actions/checkout@v5, as in ci.yml;
     - print the toolchain;
     - check that the tag is "v" plus Options.version and that CHANGELOG.md's
       first "## " heading is that version. If not, fail with a message that
       says which one is wrong;
     - check that no release, draft or published, exists for the tag.
       `gh release create --draft` does not check this itself: it makes a
       second draft. List the releases, drafts included (with GH_TOKEN, `gh
       api "repos/$GITHUB_REPOSITORY/releases?per_page=100"`), and fail if
       any has tag_name equal to the tag. Name the release in the error, and
       say to delete it before pushing the tag again;
     - `scripts/fresh.sh --ci`;
     - actions/upload-artifact at its current major (v7 today; confirm with
       `gh api repos/actions/upload-artifact/releases/latest --jq
       .tag_name`), path dist/, retention-days: 14, if-no-files-found:
       error, `if: always()`;
     - then, with GH_TOKEN: ${{ github.token }}:
         gh release create "$TAG" --draft --verify-tag \
           --title "fujimm $VERSION" --notes-file dist/release-notes.md \
           dist/*.tar.gz dist/*.dmg dist/*.sha256
     No third-party actions.
   - ci.yml:
     - in the CLI job, add `bash -n` on every script in scripts/;
     - add a job named "package" on the same runner as release.yml. It runs
       checkout, the toolchain print, `scripts/fresh.sh --ci` with tests,
       and the "Working tree is clean" step;
     - leave the existing jobs as they are.
     The package job is what proves the runner label and the toolchain on
     every push. It is also the first place the CLI tests run on that
     toolchain, so a failure shows up before release day. If the job is
     still "queued" 10 minutes after the push, the label is wrong.
   - The workflow cannot run before the tag exists, so check it in other
     ways:
     - parse the YAML with any parser you have (actionlint if it is
       installed; do not install it);
     - run every shell step yourself, with TAG=v1.2.0 and
       GITHUB_REPOSITORY=isitanth/fujimm, stopping before gh release
       create.
     The pre-check only reads.

5. Documentation.
   - docs/releasing.md: below the interface section, write:
     - the procedure from fresh.sh to a published release, and who does
       each step;
     - the pre-publish check of the draft (step 10);
     - how to redo a failed release:
       - `gh release list`, then delete every draft for the version,
         including a partial one left by a failed upload;
       - delete the tag on GitHub and here, and push it again;
       - "Re-run jobs" fails at the pre-check until the draft is gone, on
         purpose.
     Commands for me, not for you.
   - README.md, "Install": downloading first, building second.
     - Downloading: the Releases page. For the app, the DMG: drag it to
       Applications, then the xattr command, explained as the README does
       today. For the CLI alone, the tarball: extract, put fujimm in
       ~/.local/bin or /usr/local/bin, clear the quarantine flag if a
       browser downloaded it, check the checksum.
     - Building: ./install.sh for the CLI; scripts/fresh.sh for everything,
       with its flags.
     - Say it is Apple silicon only. Keep the existing text on the ad-hoc
       signature, and correct it where this work makes it wrong.
   - CHANGELOG.md: "## 1.2.0" stays the first "## " heading, and you add no
     new version heading.
     - Its opening paragraph ("Two additions to --json … Nothing changes for
       anyone who does not ask") becomes the top of the release page.
       Rewrite it to introduce both halves: the CLI additions, with the
       substance kept, and the first build of the app.
     - Add a "### FujimmBar" part: what the app does (the panel, the login
       item, notifications); how it is distributed; the ad-hoc caveat in one
       line; anything phase 2 dropped (item 7), if it did.
   - docs/menubar-app.md: "Status" (dated today), "Phases" (phase 2 ships
     in 1.2.0), and anything else this work makes out of date.
   - CLAUDE.md:
     - "Commands": add scripts/fresh.sh;
     - "Read before changing anything": add docs/releasing.md;
     - "Guardrails": replace the branch-protection sentence with what is
       true, unless the phase 2 session already did;
     - "Prompts": mark github-release.md done.

6. Commit steps 2 to 5 in small conventional commits, with both test suites
   green before each one. Push. Report the CI run, including the new
   package job's time beside an earlier run's (`gh run list`). Fix anything
   red with a new commit.

7. A short check of this build with a card. Phase 2 did the full live test,
   so this one only confirms that the release build still finds a card. Ask
   me whether a card is in the reader, and wait for my answer.
   - With my yes:
     - I quit the installed FujimmBar;
     - you launch `open --env GLASSMENU_OPEN_PANEL=1
       App/build/FujimmBar.app`, not the binary from a shell, which would make
       the terminal the app macOS asks about;
     - I answer the removable-volume prompt;
     - you capture the panel with `screencapture -l <window id>`, or ask me
       what it shows, and check that it shows the card and its backup state;
     - no import is needed here; one happens only if I ask for it.
     Report what you saw, not what should happen.
   - If there is no card, or I say skip: say so in the PR.

8. Review before the pull request (see "Using agents"). Fix what survives
   in new commits and push them. Then:
   - clone the pushed branch into a temporary folder with a space in its
     path: `git clone --branch feature/menubar-bundle <origin URL>
     "$(mktemp -d)/fujimm clone"`;
   - run `scripts/fresh.sh` there, tests included, from start to finish.
   That run is the proof that the script depends on nothing in this
   checkout.

9. Pull request. Run `gh pr create` from feature/menubar-bundle to main,
    titled "release: fujimm 1.2.0, with FujimmBar as a DMG". The body
    covers:
    - What it contains. The branch contains #5 and #3, but those PRs target
      chore/dev-plan and feature/menubar-app, not main. Merging this PR on
      its own leaves them open. If I retarget both to main first, merging
      this PR with a merge commit (not squash, not rebase) marks both as
      merged. Otherwise I close them by hand.
    - The runner and toolchain that build the published files.
    - How it was tested: test counts, the fresh.sh runs (here, on the copy,
      on the clean clone), the DMG checks, what you looked at on screen, and
      the live check or why there was none.
    - What is not done, including anything phase 2 dropped.
    Wait for CI, report it, and fix it if it is red.

10. Hand-off. Give me the following, with real values. Put each command in
    its own code block.
    - What changed, by commit.
    - My commands, in order:
        gh pr edit 3 --base main
        gh pr edit 5 --base main
        gh pr merge <this PR's number> --merge
        gh pr view 3 --json state ; gh pr view 5 --json state   (MERGED)
        git switch main && git pull --ff-only origin main
        git tag -a v1.2.0 -m "fujimm 1.2.0"
        git push origin refs/tags/v1.2.0
        until RUN=$(gh run list --workflow release.yml --event push --commit "$(git rev-parse HEAD)" --limit 1 --json databaseId --jq '.[0].databaseId') && [ -n "$RUN" ]; do sleep 5; done
        gh run watch "$RUN" --exit-status
    - Before publishing, the check of the draft, on the files GitHub built:
      - D="$(mktemp -d)"; gh release download v1.2.0 --pattern 'FujimmBar-*'
        --dir "$D"; then, in "$D", shasum -a 256 -c on the .sha256. If gh
        cannot find the draft by its tag, download from the draft's page;
      - quit the installed FujimmBar, open the DMG and run the app from it;
      - open the panel and compare the glass and the corners with today's
        build;
      - then gh release edit v1.2.0 --draft=false --latest.
    - After publishing, on a real download in Safari:
      - the DMG: check its sha256, open it, read "Read me first.txt", drag
        the app to Applications, launch it and note what macOS says, run the
        xattr command, launch it again. The panel opens, and the
        removable-volume prompt appears with the first card;
      - the CLI: download it, check it, extract it, xattr, fujimm --version.
    - Optional, my call: a ruleset on main that requires a pull request and
      blocks force-pushes (Settings > Rules > Rulesets).
    - What is left, and what you could not check.

USING AGENTS

You may run workflows and fan out agents where it pays, about 12 agents in
all. You alone commit, push and open the pull request. You alone run
fresh.sh, bundle-app.sh, swift build, swift test or swift run in this
checkout, and never two at once: two runs delete each other's .build.
Agents may run read-only commands anywhere: gh api GET, git log, `shasum -a
256 -c` in this checkout's dist/, `tar x` or `hdiutil attach -readonly` into
a mktemp folder. Anything that builds, or runs fresh.sh or bundle-app.sh,
happens on the agent's own rsync copy (see step 3), with --skip-tests and
never --install. You schedule those runs so that only one fresh.sh runs on
this Mac at a time.
- After step 2, these can run side by side, with no worktrees needed:
  - you write fresh.sh and the bundle-app.sh changes;
  - one agent writes release.yml and the ci.yml change, and builds nothing;
  - one agent writes README.md, CHANGELOG.md, docs/menubar-app.md, CLAUDE.md,
    and docs/releasing.md below your interface section, which it does not
    rewrite.
- Step 8: four reviewers, one lens each. Each finding then goes to a second
  agent that tries to refute it, before you act on it. The lenses:
  (a) what fresh.sh deletes. Can any input or environment make it delete
      outside its list? Unset HOME, spaces, a symlinked checkout or script,
      another working folder, Ctrl-C at each stage. On a copy.
  (b) the release workflow: the trigger, the permissions, the tag and version
      check, the existing-release check, the draft, a tag pushed twice, a
      step that fails, the runner label.
  (c) the docs against what the scripts actually produce: file names,
      commands, the xattr lines, the checksum format. Run what only reads,
      or what works only inside a mktemp folder: extract the tarball, run
      shasum -c in dist/, attach the DMG on a temporary mountpoint. Check
      install, xattr-on-/Applications and download commands by reading them.
  (d) the repository's rules: the CLAUDE.md invariants, settings.json,
      commit style, English only, and a root package with zero dependencies
      and no `public`.

DONE MEANS

- fresh.sh runs from start to finish with no manual step: here, a second time
  on the built tree, and on a clean clone. Each run leaves four files in
  dist/ that pass every check, plus the release notes. The hashes differ
  from run to run, because DMG and tar embed timestamps, and that is
  expected.
- --dry-run deletes nothing. The deletion guard holds on the copy tests.
- CI is green, and its package job builds and verifies the DMG on the
  release runner on every push.
- release.yml is in place and checked as far as it can be without a tag.
- The README tells a stranger how to install both the app and the CLI, and
  what the ad-hoc signature means for them.
- The pull request is open and its body is accurate. I have the exact
  commands to retarget, merge, tag, check the draft and publish.
```

---

## Why it is shaped this way

**One version.** 1.2.0 was never tagged, `Options.version` already says
1.2.0, and `bundle-app.sh` reads the app's version from it. The first public
build of the app ships under the same number as the CLI it embeds. A new
version heading would also break `HelpTests.testVersionMatchesTheChangelog`.

**GitHub builds the files people download.** A file built on the author's
Mac depends on whatever is in that checkout. One built by the workflow comes
from the tagged commit on a known runner. The runner's Xcode still differs
from the author's unless both are Xcode 27, and that is why the author
opens the draft DMG before publishing it.

**The release is a draft.** The author pushes the tag, checks the draft and
publishes it; the workflow only assembles. Cutting a release is the author's
decision. `.claude/settings.json` denies the obvious spellings, and the brief
covers the rest by instruction.

**#3 and #5 are stacked.** They target `chore/dev-plan` and
`feature/menubar-app`, not `main`. GitHub marks a pull request as merged only
when its head commits reach that PR's own base branch. Merging the release
PR into `main` does not change either base, so both PRs stay open unless they
are retargeted to `main` first.

## What is not in it

- **Notarization and Developer ID.** Decision 7: no paid account.
- **An Intel or universal build.** 1.1.1 shipped arm64 only, and the DMG
  follows.
- **A styled DMG** (background, icon layout). Driving Finder with
  AppleScript on a CI runner is fragile, and it adds nothing to the install.
- **Homebrew, Sparkle.** There is no tap, and Sparkle wants a signed feed.
- **An app icon.** Not code. `bundle-app.sh` picks one up when it appears.
