#!/bin/bash
# Build fujimm and put it on your PATH.
set -euo pipefail

cd "$(dirname "$0")"

# --- Preflight ---------------------------------------------------------------
# Without these a macOS 12 user gets a raw SwiftPM platform error and a user
# with no toolchain at all gets a wall of SwiftPM diagnostics instead of a
# pointer at what to install.

if ! command -v swift >/dev/null 2>&1; then
    echo "error: swift was not found on PATH." >&2
    echo "Install Xcode 15.3 or later from the App Store, then:" >&2
    echo "  xcode-select --switch /Applications/Xcode.app" >&2
    exit 1
fi

if ! xcode-select -p >/dev/null 2>&1; then
    echo "error: no active developer directory." >&2
    echo "Run:  sudo xcode-select --install" >&2
    exit 1
fi

macos_version="$(sw_vers -productVersion)"
macos_major="${macos_version%%.*}"
if [ "$macos_major" -lt 13 ]; then
    echo "error: fujimm needs macOS 13 or later (this is macOS $macos_version)." >&2
    exit 1
fi

echo "Building fujimm (release)…"
swift build -c release

BIN="$(swift build -c release --show-bin-path)/fujimm"
[ -x "$BIN" ] || { echo "build produced no binary at $BIN" >&2; exit 1; }

# --- Install ------------------------------------------------------------------
# 1. /usr/local/bin, if already writable — where a previous install may live,
#    so existing users keep getting the same location.
# 2. ~/.local/bin, created on demand — writable on every normal Mac, so a clean
#    install lands here without sudo. The old check required the directory to
#    already exist, which it never did on a clean Mac, so this branch never
#    fired and the sudo prompt it was meant to avoid always did.
# 3. /usr/local/bin via sudo — last resort when neither of the above is possible.
if [ -w /usr/local/bin ]; then
    DEST=/usr/local/bin
    install -m 755 "$BIN" "$DEST/fujimm"
elif mkdir -p "$HOME/.local/bin" && [ -w "$HOME/.local/bin" ]; then
    DEST="$HOME/.local/bin"
    install -m 755 "$BIN" "$DEST/fujimm"
else
    echo "Cannot write to /usr/local/bin or create $HOME/.local/bin; using sudo."
    sudo install -d -m 755 /usr/local/bin
    sudo install -m 755 "$BIN" /usr/local/bin/fujimm
    DEST=/usr/local/bin
fi

echo "Installed: $DEST/fujimm"

case ":$PATH:" in
    *":$DEST:"*) ;;
    *)
        echo
        echo "$DEST is not on your PATH. Add it with:"
        echo "  echo 'export PATH=\"$DEST:\$PATH\"' >> ~/.zshrc && exec zsh"
        ;;
esac

# A fujimm earlier on PATH would shadow the one we just installed — e.g. an
# install to ~/.local/bin while /usr/local/bin still holds an old copy.
if command -v fujimm >/dev/null 2>&1; then
    shadow="$(command -v fujimm)"
    if [ "$shadow" != "$DEST/fujimm" ]; then
        echo
        echo "note: $shadow is earlier on your PATH and will shadow $DEST/fujimm."
        echo "      Remove or rename it, or put $DEST first in your PATH."
    fi
fi

echo
echo "Try it:  fujimm --dry-run"