#!/bin/bash
# synobrew bootstrap — build the image, clone Homebrew into the host-mounted
# prefix, run brew update, install the wrapper.
#
# Configurable via env vars:
#   SYNOBREW_PREFIX_HOST   default: $HOME/linuxbrew
#   SYNOBREW_IMAGE         default: synobrew
#   SYNOBREW_WRAPPER_DEST  default: $HOME/.local/bin/brew
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
PREFIX_HOST="${SYNOBREW_PREFIX_HOST:-$HOME/linuxbrew}"
PREFIX_LINK=/home/linuxbrew
IMAGE="${SYNOBREW_IMAGE:-synobrew}"
WRAPPER_DEST="${SYNOBREW_WRAPPER_DEST:-$HOME/.local/bin/brew}"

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
    -v /home/linuxbrew:/home/linuxbrew \
    -e HOME="$HOME" \
    "$IMAGE" \
    bash -ec '
      mkdir -p /home/linuxbrew/.linuxbrew
      git clone --depth=1 https://github.com/Homebrew/brew /home/linuxbrew/.linuxbrew/Homebrew
      mkdir -p /home/linuxbrew/.linuxbrew/bin
      ln -sf ../Homebrew/bin/brew /home/linuxbrew/.linuxbrew/bin/brew
    '
fi

echo "==> brew update"
docker run --rm \
  --user "$(id -u):$(id -g)" \
  -v /etc/passwd:/etc/passwd:ro \
  -v /home/linuxbrew:/home/linuxbrew \
  -v "$HOME":"$HOME" \
  -e HOME="$HOME" \
  "$IMAGE" \
  /home/linuxbrew/.linuxbrew/bin/brew update --force --quiet

mkdir -p "$(dirname "$WRAPPER_DEST")"
install -m 0755 "$HERE/brew" "$WRAPPER_DEST"
echo "==> Installed wrapper at $WRAPPER_DEST"

cat <<EOF

Done. Make sure the wrapper and brew prefix are on PATH:

  export PATH="\$HOME/.local/bin:/home/linuxbrew/.linuxbrew/bin:/home/linuxbrew/.linuxbrew/sbin:\$PATH"

Open a new shell and try:

  brew install jq
  jq --version
EOF
