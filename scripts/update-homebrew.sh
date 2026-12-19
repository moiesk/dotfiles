#!/usr/bin/env bash
# Refresh Homebrew before activation without `brew update`.
#
# nix-homebrew keeps brew itself in the Nix store behind a placeholder .git, so
# `brew update` cannot update brew: it fails with "not in a git directory" and
# "update-report should not be called directly!". homebrew.nix therefore sets
# onActivation.autoUpdate = false, and this script does the two useful parts of
# an update itself: select the latest brew-src revision (the interpreter), then
# refresh the taps and the formula/cask API data that `brew upgrade` compares
# against.
#
# The selected revision is not written to flake.lock (that left the lock dirty
# after every rebuild). It is the only thing printed on stdout; callers capture
# it and pass `--override-input brew-src github:Homebrew/brew/<rev>` to every
# darwin-rebuild call so the build and the switch use the same revision. All
# progress output goes to stderr.
set -euo pipefail

exec 3>&1 1>&2

printf '==> resolving the latest Homebrew source revision\n'
if ! brew_rev="$(git ls-remote https://github.com/Homebrew/brew HEAD)"; then
  printf '%s\n' 'error: could not resolve Homebrew HEAD (offline?); refusing to build against the stale brew-src lock entry' >&2
  exit 1
fi
brew_rev="${brew_rev%%[[:space:]]*}"
if [[ ! "$brew_rev" =~ ^[0-9a-f]{40}$ ]]; then
  printf 'error: unexpected Homebrew HEAD revision: %s\n' "$brew_rev" >&2
  exit 1
fi
printf '==> using Homebrew source revision %s\n' "$brew_rev"
printf '%s\n' "$brew_rev" >&3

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
