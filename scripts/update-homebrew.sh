#!/usr/bin/env bash
# Refresh Homebrew before activation without `brew update`.
#
# nix-homebrew keeps brew itself in the Nix store behind a placeholder .git, so
# `brew update` cannot update brew: it fails with "not in a git directory" and
# "update-report should not be called directly!". homebrew.nix therefore sets
# onActivation.autoUpdate = false, and this script does the two useful parts of
# an update itself: advance the brew-src pin (the interpreter), then refresh the
# taps and the formula/cask API data that `brew upgrade` compares against.
set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"

printf '==> updating the locked Homebrew source\n'
nix flake update brew-src --flake "$DOTFILES_DIR"

# On a fresh machine brew is not installed yet; activation installs it with
# brand-new taps and API data, so there is nothing to refresh.
command -v brew >/dev/null 2>&1 || exit 0

printf '==> refreshing Homebrew taps\n'
# nix-homebrew keeps mutable taps under the prefix, not `brew --repository`.
taps_dir="$(brew --prefix)/Library/Taps"
for tap in "$taps_dir"/*/*; do
  [[ -d "$tap/.git" ]] || continue
  git -C "$tap" pull --quiet --ff-only
done

printf '==> refreshing Homebrew formula and cask data\n'
HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_FORCE_API_AUTO_UPDATE=1 \
  HOMEBREW_NO_ANALYTICS=1 HOMEBREW_NO_ENV_HINTS=1 \
  brew outdated >/dev/null
