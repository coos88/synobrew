#!/bin/bash
# Emergency recovery: restore the real brew symlink and install synobrew CLI.
# If bash won't start, use the python one-liner in README instead.
set -euo pipefail

PREFIX_BREW=/home/linuxbrew/.linuxbrew/bin/brew
CLI_DEST="${SYNOBREW_CLI_DEST:-$HOME/.local/bin/synobrew}"
LEGACY_BREW_WRAPPER="$HOME/.local/bin/brew"
HERE="$(cd "$(dirname "$0")" && pwd)"

if [ -L "$PREFIX_BREW" ] && [ "$(readlink "$PREFIX_BREW")" = "../Homebrew/bin/brew" ]; then
  echo "OK: $PREFIX_BREW is already the correct symlink"
else
  echo "==> Restoring $PREFIX_BREW -> ../Homebrew/bin/brew"
  ln -sf ../Homebrew/bin/brew "$PREFIX_BREW"
fi

mkdir -p "$(dirname "$CLI_DEST")"
install -m 0755 "$HERE/synobrew" "$CLI_DEST"
echo "==> Installed synobrew CLI at $CLI_DEST"

if [ -e "$LEGACY_BREW_WRAPPER" ] && [ ! -L "$LEGACY_BREW_WRAPPER" ]; then
  echo "==> Removing legacy ~/.local/bin/brew wrapper"
  rm -f "$LEGACY_BREW_WRAPPER"
fi

echo
echo "Done. Open a new shell and verify:"
echo "  type synobrew       # should be $CLI_DEST"
echo "  synobrew --version"
echo "  ls -la $PREFIX_BREW # should be symlink -> ../Homebrew/bin/brew"