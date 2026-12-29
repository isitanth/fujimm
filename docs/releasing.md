# Releasing

A release is built on the author's Mac by `scripts/fresh.sh` and published by
hand. There is no release workflow: the app is signed ad hoc on the machine
that builds it, and one script that anyone can run and read was judged enough
for a project with one author.

## Build

```bash
scripts/fresh.sh
```

It removes every build product of this checkout (`.build`, `App/.build`,
`App/build`, `dist`, and Xcode's DerivedData folders for this checkout only),
checks that `Options.version` and the first `## ` heading of `CHANGELOG.md`
agree, runs both test suites, builds both packages in release through
`scripts/bundle-app.sh --dmg`, and writes `dist/`:

| File | What it is |
|---|---|
| `fujimm-<v>-macos-arm64.tar.gz` | the CLI binary alone, the layout of every earlier release |
| `Fujimm-<v>-macos-arm64.dmg` | the app, ad-hoc signed, with its own `fujimm` inside |
| `*.sha256` | `shasum -a 256` output with the bare file name, one per archive |
| `release-notes.md` | the CHANGELOG entry for `<v>`, then the download instructions |

Then it checks what a downloader gets: both checksums, the archive holding
exactly `fujimm` and that binary reporting `<v>`, the DMG verifying, mounting,
holding an `Applications` link and a validly signed app whose `fujimm` and
`Info.plist` both say `<v>`. It also stops if an executable still names the
folder it was built in, or the archive the account that made it: the linker and
`tar` write both, and neither belongs in a public file.

`--no-test` skips the test suites; `--clean-only` removes and stops.

## Publish

The author's steps, in this order. Claude Code's project settings deny the
merge, the tag and the release on purpose.

1. Merge the release branch into `main` on GitHub, and update the local
   `main`: `git switch main && git pull --ff-only origin main`.
2. Run `scripts/fresh.sh` on `main`, so the files are built from what the tag
   will name. Then open the app from the DMG once: its item is in the menu bar,
   the panel opens, a card shows. The script does not start it, because a
   packaged app works on the real volumes at once.
3. Tag and push the tag, written as a full ref: a remote *branch* named
   `v1.1.1` exists beside the tag of that name. The tag is `v` and the version
   the files carry. 1.2.0 was published under `v1.1.2`: there is no `v1.2.0`.

   ```bash
   git tag -a v1.3.0 -m "fujimm 1.3.0"
   git push origin refs/tags/v1.3.0
   ```

4. Create the release from `dist/`:

   ```bash
   gh release create v1.3.0 --verify-tag --title "fujimm 1.3.0" \
       --notes-file dist/release-notes.md \
       dist/*.tar.gz dist/*.dmg dist/*.sha256
   ```

No AI attribution in the tag message or the release notes (CLAUDE.md,
"Conventions").
