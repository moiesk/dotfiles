#!/usr/bin/env bash
# Fail unless this checkout is where the host's home.nix links point.
# Each host sets dotfilesDir in flake.nix (the mini uses a shared path the
# agent account can read). Usage: check-dotfiles-dir.sh HOST
set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
HOST="${1:?usage: check-dotfiles-dir.sh HOST}"

expected="$(nix eval --raw \
  "$DOTFILES_DIR#darwinConfigurations.$HOST.config.home-manager.extraSpecialArgs.dotfilesDir")"
expected_real="$(cd "$expected" 2>/dev/null && pwd -P || true)"
if [[ "$expected_real" != "$DOTFILES_DIR" ]]; then
  printf 'error: host %s expects the checkout at %s, but this one is %s\n' \
    "$HOST" "$expected" "$DOTFILES_DIR" >&2
  exit 1
fi
