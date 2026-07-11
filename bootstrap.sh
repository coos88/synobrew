#!/bin/bash
# synobrew bootstrap — build the image, clone Homebrew into the host-mounted
# prefix, run brew update, install the synobrew CLI.
#
# Configurable via env vars:
#   SYNOBREW_PREFIX_HOST   default: $HOME/linuxbrew
#   SYNOBREW_IMAGE         default: synobrew
#   SYNOBREW_CLI_DEST      default: $HOME/.local/bin/synobrew
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
PREFIX_HOST="${SYNOBREW_PREFIX_HOST:-$HOME/linuxbrew}"
PREFIX_LINK=/home/linuxbrew
IMAGE="${SYNOBREW_IMAGE:-synobrew}"
CLI_DEST="${SYNOBREW_CLI_DEST:-$HOME/.local/bin/synobrew}"
LEGACY_BREW_WRAPPER="$HOME/.local/bin/brew"

if ! docker version >/dev/null 2>&1; then
  echo "ERROR: docker is not accessible. Add yourself to the 'docker' group and re-login." >&2
  exit 1
fi

mkdir -p "$PREFIX_HOST"

if [ ! -e "$PREFIX_LINK" ]; then
  cat <<EOF >&2
ERROR: $PREFIX_LINK does not exist on the host.

Brew bakes /home/linuxbrew/.linuxbrew into the ELF interpreter and RPATHs of
every binary it builds, so this exact path must resolve on the host (not just
inside the container) for installed tools to run natively.

Run once as root, then re-run this script:

  sudo mkdir -p /home
  sudo chmod 755 /home
  sudo ln -s "$PREFIX_HOST" "$PREFIX_LINK"

EOF
  exit 1
fi

LINK_TARGET="$(readlink -f "$PREFIX_LINK" 2>/dev/null || true)"
EXPECTED_TARGET="$(readlink -f "$PREFIX_HOST" 2>/dev/null || echo "$PREFIX_HOST")"
if [ -n "$LINK_TARGET" ] && [ "$LINK_TARGET" != "$EXPECTED_TARGET" ]; then
  echo "WARNING: $PREFIX_LINK resolves to '$LINK_TARGET'" >&2
  echo "         but SYNOBREW_PREFIX_HOST resolves to '$EXPECTED_TARGET'." >&2
  echo "         Update one to match, or unset SYNOBREW_PREFIX_HOST." >&2
fi

echo "==> Building $IMAGE image"
docker build -t "$IMAGE" "$HERE"

if [ -d "$PREFIX_LINK/.linuxbrew/Homebrew" ]; then
  echo "==> Homebrew already cloned at $PREFIX_LINK/.linuxbrew, skipping clone"
else
  echo "==> Cloning Homebrew into $PREFIX_LINK/.linuxbrew"
  docker run --rm \
    --user "$(id -u):$(id -g)" \
    -v /etc/passwd:/etc/passwd:ro \
    -v /etc/group:/etc/group:ro \
    -v /home/linuxbrew:/home/linuxbrew \
    -e HOME="$HOME" \
    -e BASH_ENV= \
    -e ENV= \
    "$IMAGE" \
    bash -ec '
      mkdir -p /home/linuxbrew/.linuxbrew/bin
      git clone --depth=1 https://github.com/Homebrew/brew /home/linuxbrew/.linuxbrew/Homebrew
    '
fi

mkdir -p "$PREFIX_LINK/.linuxbrew/bin"
ln -sf ../Homebrew/bin/brew "$PREFIX_LINK/.linuxbrew/bin/brew"
echo "==> Linked $PREFIX_LINK/.linuxbrew/bin/brew -> Homebrew/bin/brew"

REAL_BREW=/home/linuxbrew/.linuxbrew/Homebrew/bin/brew

run_brew() {
  docker run --rm \
    --user "$(id -u):$(id -g)" \
    -v /etc/passwd:/etc/passwd:ro \
    -v /etc/group:/etc/group:ro \
    -v /home/linuxbrew:/home/linuxbrew \
    -v "$HOME":"$HOME" \
    -e HOME="$HOME" \
    -e BASH_ENV= \
    -e ENV= \
    "$IMAGE" \
    "$REAL_BREW" "$@"
}

echo "==> brew update"
run_brew update --force --quiet

echo "==> Ensuring portable Ruby"
run_brew vendor-install ruby

mkdir -p "$(dirname "$CLI_DEST")"
install -m 0755 "$HERE/synobrew" "$CLI_DEST"
echo "==> Installed synobrew CLI at $CLI_DEST"

if [ -e "$LEGACY_BREW_WRAPPER" ] && [ ! -L "$LEGACY_BREW_WRAPPER" ]; then
  echo "==> Removing legacy ~/.local/bin/brew wrapper (use synobrew instead)" >&2
  rm -f "$LEGACY_BREW_WRAPPER"
elif [ -L "$LEGACY_BREW_WRAPPER" ]; then
  echo "WARNING: $LEGACY_BREW_WRAPPER is a symlink — remove manually if undesired." >&2
fi

cat <<EOF

Done. Add ~/.local/bin to PATH if needed:

  export PATH="\$HOME/.local/bin:/home/linuxbrew/.linuxbrew/bin:/home/linuxbrew/.linuxbrew/sbin:\$PATH"

Use synobrew for package management (runs in Docker):

  synobrew install jq
  jq --version

Keep /home/linuxbrew/.linuxbrew/bin/brew for shellenv only — do not replace it.
EOF