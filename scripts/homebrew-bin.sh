#!/usr/bin/env bash
# Print the brew that activation runs for a host, or nothing when Homebrew is
# not installed there yet. Activation zaps undeclared packages from the
# configured prefix, so a brew found on PATH may describe a different inventory.
# Usage: homebrew-bin.sh HOST
set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
HOST="${1:?usage: homebrew-bin.sh HOST}"

prefix="$(nix eval --raw "$DOTFILES_DIR#darwinConfigurations.$HOST.config.homebrew.prefix")"
if [[ -x "$prefix/bin/brew" ]]; then
  printf '%s\n' "$prefix/bin/brew"
  exit 0
fi

# Activation installs a missing brew and then zaps what these folders hold.
for inventory in "$prefix/Caskroom" "$prefix/Cellar"; do
  [[ -e "$inventory" ]] || continue
  if ! packages="$(ls "$inventory")" || [[ -n "$packages" ]]; then
    printf 'error: %s has Homebrew packages, but %s is missing, so they cannot be checked before cleanup; reinstall Homebrew, then rerun\n' \
      "$inventory" "$prefix/bin/brew" >&2
    exit 1
  fi
done
