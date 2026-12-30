#!/usr/bin/env bash
#
# Start from nothing: remove every build product and cache of this checkout,
# rebuild the CLI and the menu bar app, test both, and package a release into
# dist/:
#
#   fujimm-<v>-macos-<arch>.tar.gz      the CLI binary, laid out as 1.1.1's
#   Fujimm-<v>-macos-<arch>.dmg         the app, ad-hoc signed, fujimm inside
#   <each of the two>.sha256            `shasum -a 256` output, bare file name
#   release-notes.md                    the CHANGELOG entry for <v>, downloads
#
#   scripts/fresh.sh               clean, build, test, package, verify
#   scripts/fresh.sh --no-test     the same without the two test suites
#   scripts/fresh.sh --clean-only  remove build products and caches, and stop
#
# What it removes is a fixed list inside this checkout, plus the Xcode
# DerivedData folders whose workspace is inside it. Nothing else, and nothing
# outside $HOME/Library/Developer/Xcode/DerivedData and this checkout.
#
set -euo pipefail
# A CDPATH holding "." makes cd print where it went, and that text would end
# up inside ROOT below.
unset CDPATH

DO_TEST=1
DO_BUILD=1
for arg in "$@"; do
    case "$arg" in
        --no-test)    DO_TEST=0 ;;
        --clean-only) DO_BUILD=0 ;;
        -h|--help)    sed -n '3,19p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "unknown option: $arg" >&2; exit 2 ;;
    esac
done

# Both spellings of the checkout: the physical one, and the one the shell was
# given. Xcode records whichever it was opened through, and a DerivedData
# folder that matches neither is left alone, which is the safe way to miss.
ROOT="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
ROOT_L="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# The logical spelling counts only when it is the same folder. Reached through
# a symlinked scripts/ folder, ROOT_L would be the folder holding the link, and
# the DerivedData match below would take every Xcode project under it.
[ "$(cd -P "$ROOT_L" 2>/dev/null && pwd -P)" = "$ROOT" ] || ROOT_L="$ROOT"

# Everything below deletes relative to ROOT, so ROOT must be this repository
# and nothing shorter. A copy of the script run from somewhere else stops here.
if [ -z "$ROOT" ] || [ "$ROOT" = "/" ] || [ "$ROOT" = "$HOME" ] \
    || ! grep -q 'name: "fujimm"' "$ROOT/Package.swift" 2>/dev/null \
    || [ ! -f "$ROOT/App/Package.swift" ] \
    || [ ! -x "$ROOT/scripts/bundle-app.sh" ]; then
    echo "error: $ROOT is not the fujimm repository; refusing to clean it" >&2
    exit 1
fi

DD="$HOME/Library/Developer/Xcode/DerivedData"
DIST="$ROOT/dist"

# Checked before anything is removed, so a broken toolchain (an Xcode licence
# not yet accepted, a stale xcode-select) says so instead of wiping the builds
# and stopping in silence. 6.4 is Xcode 27's: App/Package.swift asks for it,
# with the macOS 27 SDK.
if [ "$DO_BUILD" = 1 ]; then
    SWIFT_OUT="$(swift --version 2>&1)" || {
        echo "error: 'swift --version' failed:" >&2
        printf '%s\n' "$SWIFT_OUT" >&2
        exit 1
    }
    SWIFT_VERSION="$(printf '%s\n' "$SWIFT_OUT" \
        | sed -n 's/.*Swift version \([0-9][0-9]*\.[0-9][0-9]*\).*/\1/p' | head -1)"
    MAJ="${SWIFT_VERSION%%.*}"
    MIN="${SWIFT_VERSION#*.}"
    if [ -z "$SWIFT_VERSION" ] || [ "$MAJ" -lt 6 ] || { [ "$MAJ" -eq 6 ] && [ "$MIN" -lt 4 ]; }; then
        echo "error: Swift 6.4 (Xcode 27) or later is needed (found: ${SWIFT_VERSION:-none})" >&2
        exit 1
    fi
    # Release names and notes say arm64 and Apple silicon; refuse to build
    # anything that would make them wrong.
    ARCH="$(uname -m)"
    if [ "$ARCH" != arm64 ]; then
        echo "error: releases are built on Apple silicon (arm64); this is $ARCH" >&2
        exit 1
    fi
fi

# The only rm -rf in the script. It refuses any path that is not strictly
# inside the checkout or strictly inside DerivedData.
remove() {
    case "$1" in
        "$ROOT"/?*|"$DD"/?*) ;;
        *) echo "error: refusing to remove $1" >&2; exit 1 ;;
    esac
    if [ -e "$1" ] || [ -L "$1" ]; then
        rm -rf -- "$1"
        echo "    removed ${1/#$HOME/~}"
    fi
}

echo "==> cleaning"
remove "$ROOT/.build"
remove "$ROOT/App/.build"
remove "$ROOT/App/build"
remove "$DIST"
if [ -d "$DD" ]; then
    for d in "$DD"/*/; do
        d="${d%/}"
        [ -f "$d/info.plist" ] || continue
        WS="$(plutil -extract WorkspacePath raw "$d/info.plist" 2>/dev/null)" || continue
        case "$WS" in
            "$ROOT"|"$ROOT"/*|"$ROOT_L"|"$ROOT_L"/*) remove "$d" ;;
        esac
    done
fi

if [ "$DO_BUILD" = 0 ]; then
    echo "clean."
    exit 0
fi

# One version for everything, read the way bundle-app.sh reads it. The
# CHANGELOG must agree, or the release notes would describe another release.
VERSION="$(sed -n 's/.*static let version = "\([0-9][0-9.]*\)".*/\1/p' \
    "$ROOT/Sources/fujimm/Options.swift" | head -1)"
[ -n "$VERSION" ] || { echo "error: cannot read Options.version" >&2; exit 1; }
FIRST_HEADING="$(sed -n 's/^## //p' "$ROOT/CHANGELOG.md" | head -1)"
if [ "$FIRST_HEADING" != "$VERSION" ]; then
    echo "error: CHANGELOG.md starts at '$FIRST_HEADING', Options.version is $VERSION" >&2
    exit 1
fi
echo "    fujimm $VERSION, $ARCH, Swift $SWIFT_VERSION"

if [ "$DO_TEST" = 1 ]; then
    echo "==> testing the CLI"
    ( cd "$ROOT" && swift test )
    echo "==> testing the app"
    ( cd "$ROOT/App" && FUJIMM_PATH="$ROOT/.build/debug/fujimm" swift test )
fi

# bundle-app.sh builds both packages in release, assembles and signs the app,
# checks the embedded fujimm, and makes the DMG.
echo "==> building"
"$ROOT/scripts/bundle-app.sh" --dmg

# The archive gets the app's own fujimm, not the one in .build: bundle-app.sh
# has taken the paths of this checkout out of it and signed it again.
CLI_BIN="$ROOT/App/build/Fujimm.app/Contents/MacOS/fujimm"
APP_DMG="$ROOT/App/build/Fujimm-$VERSION.dmg"
[ -x "$CLI_BIN" ] || { echo "error: missing $CLI_BIN" >&2; exit 1; }
[ -f "$APP_DMG" ] || { echo "error: missing $APP_DMG" >&2; exit 1; }

TMP="$(mktemp -d "${TMPDIR:-/tmp}/fujimm-fresh.XXXXXX")"
MNT=""
cleanup() {
    if [ -n "$MNT" ] && [ -d "$MNT" ]; then
        hdiutil detach "$MNT" -quiet 2>/dev/null || hdiutil detach "$MNT" -force -quiet 2>/dev/null || true
    fi
    rm -rf -- "$TMP"
}
trap cleanup EXIT

echo "==> packaging into dist/"
mkdir -p "$DIST"
TARBALL="fujimm-$VERSION-macos-$ARCH.tar.gz"
DMG="Fujimm-$VERSION-macos-$ARCH.dmg"

# A staging folder, COPYFILE_DISABLE and bsdtar's own switches, so the archive
# holds the binary and nothing else: no ._ AppleDouble files, no extended
# attributes as pax records (COPYFILE_DISABLE alone does not stop those), no
# ./ prefix, no name of the account that made it.
mkdir "$TMP/stage"
cp "$CLI_BIN" "$TMP/stage/fujimm"
COPYFILE_DISABLE=1 tar --no-xattrs --no-mac-metadata --numeric-owner \
    -czf "$DIST/$TARBALL" -C "$TMP/stage" fujimm
cp "$APP_DMG" "$DIST/$DMG"
( cd "$DIST" && shasum -a 256 "$TARBALL" > "$TARBALL.sha256" \
             && shasum -a 256 "$DMG" > "$DMG.sha256" )

{
    awk -v v="$VERSION" '
        $0 == "## " v { on = 1; next }
        on && /^## / { exit }
        on { print }
    ' "$ROOT/CHANGELOG.md"
    cat <<NOTES

## Downloads

- \`$TARBALL\`: the \`fujimm\` command-line tool, for Apple silicon, macOS 13
  or later.
- \`$DMG\`: Fujimm, the menu bar app, for Apple silicon, macOS 27 or
  later. It carries its own \`fujimm\`.

**The app.** Open the DMG and drag Fujimm to Applications. It is signed ad
hoc and not notarized, so macOS refuses a downloaded copy until you clear the
quarantine flag:

\`\`\`bash
xattr -dr com.apple.quarantine /Applications/Fujimm.app
\`\`\`

**The CLI.** Extract the archive and move \`fujimm\` onto your \`PATH\`. If a
browser downloaded it, run \`xattr -d com.apple.quarantine fujimm\` first. Or
build from source with \`./install.sh\`.

**Checking a download:** \`shasum -a 256 -c <file>.sha256\`, in the folder
that holds both.
NOTES
} > "$DIST/release-notes.md"

echo "==> verifying"
( cd "$DIST" && shasum -a 256 -c "$TARBALL.sha256" && shasum -a 256 -c "$DMG.sha256" )

# What a downloader gets: the archive holds exactly one entry, and it runs.
ENTRIES="$(tar -tzf "$DIST/$TARBALL")"
[ "$ENTRIES" = "fujimm" ] || { echo "error: tarball holds: $ENTRIES" >&2; exit 1; }
mkdir "$TMP/unpack"
tar -xzf "$DIST/$TARBALL" -C "$TMP/unpack"
GOT="$("$TMP/unpack/fujimm" --version)"
[ "$GOT" = "fujimm $VERSION" ] || { echo "error: tarball binary says '$GOT'" >&2; exit 1; }
OWNER="$(tar -tvzf "$DIST/$TARBALL" | awk '{ print $3 "/" $4 }')"
case "$OWNER" in
    *[!0-9/]*) echo "error: the tarball names its owner: $OWNER" >&2; exit 1 ;;
esac
echo "    $TARBALL: $GOT"

hdiutil verify -quiet "$DIST/$DMG"
# Mounted outside the repository, read-only and hidden from Finder, so a
# clean that runs while it is attached cannot reach it.
MNT="$TMP/mnt"
mkdir "$MNT"
hdiutil attach "$DIST/$DMG" -readonly -nobrowse -noautoopen -mountpoint "$MNT" -quiet
[ -L "$MNT/Applications" ] || { echo "error: the DMG has no Applications link" >&2; exit 1; }
codesign --verify --strict "$MNT/Fujimm.app"
GOT="$("$MNT/Fujimm.app/Contents/MacOS/fujimm" --version)"
[ "$GOT" = "fujimm $VERSION" ] || { echo "error: the app's fujimm says '$GOT'" >&2; exit 1; }
PLIST_VERSION="$(plutil -extract CFBundleShortVersionString raw "$MNT/Fujimm.app/Contents/Info.plist")"
[ "$PLIST_VERSION" = "$VERSION" ] || { echo "error: the app says $PLIST_VERSION" >&2; exit 1; }
echo "    $DMG: Fujimm $PLIST_VERSION, signature valid, $GOT inside"

# Neither this checkout nor the home folder is named in what goes out. grep reads
# every byte: `strings -a` skips the table the linker writes the paths in, and
# finds nothing where there are some.
for f in "$TMP/unpack/fujimm" "$MNT/Fujimm.app/Contents/MacOS/"*; do
    if LC_ALL=C grep -q -a -F -e "$ROOT" -e "$ROOT_L" -e "$HOME" "$f"; then
        echo "error: ${f##*/} names the folder it was built in" >&2
        exit 1
    fi
done
echo "    neither names this checkout or the home folder"

echo
echo "dist/ for fujimm $VERSION:"
( cd "$DIST" && ls -lh | sed -n '2,$p' | awk '{ print "    " $5 "\t" $9 }' )
