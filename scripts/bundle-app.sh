#!/usr/bin/env bash
#
# Assemble App/build/Fujimm.app from the two packages, ad-hoc signed.
#
# There is no paid Apple Developer account and there will not be one (see
# docs/menubar-app.md, decision 7), so the bundle is signed with `codesign
# --sign -` and never notarized. That is not laziness about signing: on Apple
# Silicon an executable with no signature at all does not run, so the ad-hoc
# signature is load-bearing. What it does not do is satisfy Gatekeeper for
# anyone who downloads the app — see `--dmg` below and the README.
#
#   scripts/bundle-app.sh             build and assemble the bundle
#   scripts/bundle-app.sh --install   also copy it into /Applications
#   scripts/bundle-app.sh --dmg       also build a DMG to hand out
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$ROOT/App"
BUILD="$APP/build"
BUNDLE="$BUILD/Fujimm.app"
CONTENTS="$BUNDLE/Contents"

DO_INSTALL=0
DO_DMG=0
for arg in "$@"; do
    case "$arg" in
        --install) DO_INSTALL=1 ;;
        --dmg)     DO_DMG=1 ;;
        -h|--help) sed -n '3,16p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "unknown option: $arg" >&2; exit 2 ;;
    esac
done

# One source of truth for the version: the CLI's Options.version, which the
# CHANGELOG and HelpTests already agree with. Fail rather than guess — a bundle
# claiming the wrong version is worse than no bundle.
VERSION="$(sed -n 's/.*static let version = "\([0-9][0-9.]*\)".*/\1/p' \
    "$ROOT/Sources/fujimm/Options.swift" | head -1)"
if [ -z "$VERSION" ]; then
    echo "error: cannot read Options.version from Sources/fujimm/Options.swift" >&2
    exit 1
fi

# What App/Package.swift builds for. The two have to agree: a lower one here
# would let the app be opened on a system it crashes on.
MINIMUM_MACOS="$(sed -n 's/.*platforms: \[\.macOS(\.v\([0-9][0-9]*\))\].*/\1.0/p' "$APP/Package.swift")"
if [ -z "$MINIMUM_MACOS" ]; then
    echo "error: cannot read the minimum macOS from App/Package.swift" >&2
    exit 1
fi

echo "==> building fujimm (CLI, release)"
( cd "$ROOT" && swift build -c release )
echo "==> building FujimmBar (app, release)"
( cd "$APP" && swift build -c release )

CLI_BIN="$ROOT/.build/release/fujimm"
APP_BIN="$APP/.build/release/FujimmBar"
for f in "$CLI_BIN" "$APP_BIN"; do
    [ -x "$f" ] || { echo "error: missing build product: $f" >&2; exit 1; }
done

echo "==> assembling $BUNDLE"
rm -rf "$BUNDLE"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"

# The app is Fujimm everywhere a person reads its name, and its executable is
# not: beside `fujimm`, on a disk that does not tell case apart, `Fujimm` would
# be the same file.
cp "$APP_BIN" "$CONTENTS/MacOS/FujimmBar"
# The app runs this copy, not whatever is on PATH, so the two can never drift
# apart: CLIEngine.locate() looks in the bundle first. FUJIMM_PATH still
# overrides it for development.
cp "$CLI_BIN" "$CONTENTS/MacOS/fujimm"
# The linker names every object file by its full path, for a debugger to find:
# the folder this was built in, and the account it belongs to, would go out with
# the app. -S takes that out and leaves the function names, for crash reports.
strip -S "$CONTENTS/MacOS/FujimmBar" "$CONTENTS/MacOS/fujimm"

# The icon is an Icon Composer document. One actool call writes both forms of
# it, the Liquid Glass one that follows the user's icon style (Assets.car) and
# a plain AppIcon.icns, and the two Info.plist keys that name them. actool
# comes with Xcode, not with the Command Line Tools. Fail without it: a release
# with the generic icon looks like a release.
echo "==> compiling the icon"
ICON="$APP/Resources/AppIcon.icon"
ICON_PLIST="$BUILD/AppIcon-partial.plist"
xcrun actool --output-format human-readable-text --notices --warnings --errors \
    --app-icon AppIcon --platform macosx --minimum-deployment-target "$MINIMUM_MACOS" \
    --target-device mac --standalone-icon-behavior all \
    --output-partial-info-plist "$ICON_PLIST" \
    --compile "$CONTENTS/Resources" "$ICON"
[ -f "$CONTENTS/Resources/Assets.car" ] || {
    echo "error: actool wrote no Assets.car from $ICON (it needs Xcode 27)" >&2
    exit 1
}

# Quoted heredoc, placeholders substituted afterwards. An unquoted one expands
# whatever it contains, and the first draft of this script had the words
# `swift run` in a comment below: backticks, so the shell ran it, spliced its
# output into the plist, and on a machine with a card inserted would have
# started a real import from a build script. Nothing in a generated file should
# be able to execute.
cat > "$CONTENTS/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>Fujimm</string>
    <key>CFBundleDisplayName</key>
    <string>Fujimm</string>
    <key>CFBundleIdentifier</key>
    <string>com.isitanth.FujimmBar</string>
    <key>CFBundleExecutable</key>
    <string>FujimmBar</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>@VERSION@</string>
    <key>CFBundleVersion</key>
    <string>@VERSION@</string>
    <key>LSMinimumSystemVersion</key>
    <string>@MINIMUM_MACOS@</string>
    <!-- A menu bar app: no Dock icon, no main menu. LSUIElement is what
         replaces the setActivationPolicy(.accessory) call, which now runs only
         when the app is started outside a bundle by swift run. -->
    <key>LSUIElement</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>MIT</string>
</dict>
</plist>
PLIST

sed -i '' -e "s/@VERSION@/$VERSION/g" -e "s/@MINIMUM_MACOS@/$MINIMUM_MACOS/g" "$CONTENTS/Info.plist"
# CFBundleIconFile names the plain icon, and is there only if actool wrote one.
for key in CFBundleIconName CFBundleIconFile; do
    value="$(/usr/libexec/PlistBuddy -c "Print :$key" "$ICON_PLIST" 2>/dev/null)" || continue
    /usr/libexec/PlistBuddy -c "Add :$key string $value" "$CONTENTS/Info.plist"
done
ICON_NAME="$(plutil -extract CFBundleIconName raw "$CONTENTS/Info.plist")"
echo "    icon: $ICON_NAME"

plutil -lint "$CONTENTS/Info.plist"

# Inner binary first, then the bundle: signing the bundle seals what is inside
# it, so a later signature on an inner file invalidates the outer one. Not
# --deep, which is deprecated and signs in an order Apple no longer recommends.
echo "==> ad-hoc signing"
codesign --force --sign - "$CONTENTS/MacOS/fujimm"
codesign --force --sign - "$BUNDLE"
codesign --verify --verbose=2 "$BUNDLE"

# The embedded binary has to work, not merely be present: a bundle that ships a
# fujimm it cannot run looks, from the panel, exactly like a card with nothing
# on it.
EMBEDDED_VERSION="$("$CONTENTS/MacOS/fujimm" --version)"
if [ "$EMBEDDED_VERSION" != "fujimm $VERSION" ]; then
    echo "error: embedded binary reports '$EMBEDDED_VERSION', expected 'fujimm $VERSION'" >&2
    exit 1
fi

if [ "$DO_INSTALL" = 1 ]; then
    echo "==> installing to /Applications"
    # Quit a running copy first, or the copy lands under a running binary.
    osascript -e 'tell application id "com.isitanth.FujimmBar" to quit' 2>/dev/null || true
    pkill -x FujimmBar 2>/dev/null || true
    # FujimmBar.app is what it was called before. Left beside the new one it
    # would be a second app with the same identifier.
    rm -rf "/Applications/FujimmBar.app" "/Applications/Fujimm.app"
    cp -R "$BUNDLE" "/Applications/Fujimm.app"
    echo "    /Applications/Fujimm.app"
fi

if [ "$DO_DMG" = 1 ]; then
    echo "==> building DMG"
    STAGE="$BUILD/dmg"
    rm -rf "$STAGE" "$BUILD/Fujimm-$VERSION.dmg"
    mkdir -p "$STAGE"
    cp -R "$BUNDLE" "$STAGE/Fujimm.app"
    ln -s /Applications "$STAGE/Applications"
    # hdiutil create fails now and then with "Resource busy" while XProtect
    # or Spotlight is still reading the freshly copied bundle. Retry on any
    # failure, with a clean slate each time, rather than match the message:
    # hdiutil prints it in the system language ("Ressource occupée" here), so
    # a text match would never fire. A real failure costs 14 s more.
    DMG_OUT="$BUILD/Fujimm-$VERSION.dmg"
    for wait in 2 4 8 0; do
        rm -f "$DMG_OUT"
        if OUT="$(hdiutil create -srcfolder "$STAGE" -volname "Fujimm $VERSION" \
                -format UDZO "$DMG_OUT" 2>&1)"; then
            break
        fi
        echo "$OUT" >&2
        if [ "$wait" = 0 ]; then
            echo "error: hdiutil create failed four times" >&2
            exit 1
        fi
        echo "    hdiutil create failed; retrying in ${wait}s" >&2
        sleep "$wait"
    done
    rm -rf "$STAGE"
    echo "    $BUILD/Fujimm-$VERSION.dmg"
fi

echo
echo "Fujimm $VERSION — $BUNDLE"
echo "ad-hoc signed, not notarized: anyone who DOWNLOADS this needs"
echo "  xattr -dr com.apple.quarantine /Applications/Fujimm.app"
echo "Copying it locally, as --install does, sets no quarantine flag."
