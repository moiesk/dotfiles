#!/usr/bin/env bash
# Install user-scoped tools that nix-darwin's Homebrew module does not model.
set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
say() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
refresh_gpg_keybox() {
  command -v gpgconf >/dev/null 2>&1 || return 0
  gpgconf --kill keyboxd 2>/dev/null || true
  gpgconf --launch keyboxd 2>/dev/null || true
}
export PATH="$HOME/.nix-profile/bin:/etc/profiles/per-user/$USER/bin:$HOME/.local/bin:$HOME/.bun/bin:/opt/homebrew/bin:$PATH"

HOST="$("$DOTFILES_DIR/scripts/host.sh")"
FLAKE="$DOTFILES_DIR"
# Nix's git fetcher refuses a checkout owned by another account, such as the
# one the mini's agent account reads; path: reads it as plain files.
[[ -O "$DOTFILES_DIR" ]] || FLAKE="path:$DOTFILES_DIR"
FIRSTMATE="$(nix eval --json "$FLAKE#darwinConfigurations.$HOST.config.dotfiles.firstmate.enable")"

# Activation installs missing declared packages without upgrading installed
# ones. Upgrade declared packages here, excluding Rex. Transitive formulae
# (e.g. sqlite and pkgconf under vips, fluid-synth under scummvm) can remain
# outdated when their declared leaf is current, so upgrade those separately.
# Only the account that owns Homebrew (the admin) can upgrade it; other
# accounts, such as the mini's agent account, skip this step. Test the Cellar,
# not the prefix: nix-homebrew creates the prefix as root and gives the Cellar
# to the admin.
if command -v brew >/dev/null 2>&1 && [[ -O "$(brew --prefix)/Cellar" ]]; then
  say "upgrading declared Homebrew packages except Rex"
  nix eval --raw "$DOTFILES_DIR#darwinConfigurations.$HOST.config.homebrew.brewfile" | \
    HOMEBREW_BUNDLE_CASK_SKIP=rex-app HOMEBREW_NO_AUTO_UPDATE=1 \
    HOMEBREW_NO_ANALYTICS=1 HOMEBREW_NO_ENV_HINTS=1 brew bundle --file=- --upgrade
  say "upgrading Homebrew dependency closure to latest"
  HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ANALYTICS=1 HOMEBREW_NO_ENV_HINTS=1 \
    brew upgrade --formula
fi

say "installing mise runtimes"
if ! mise install --jobs=1; then
  say "refreshing the GPG public-key service before retrying mise"
  refresh_gpg_keybox
  mise install --jobs=1
fi

# Installs the locked tree committed in $DOTFILES_DIR/$1 into ~/.local/share/$1.
install_locked_tools() {
  local prefix="$HOME/.local/share/$1"
  mkdir -p "$prefix"
  cp "$DOTFILES_DIR/$1/package.json" "$prefix/package.json"
  cp "$DOTFILES_DIR/$1/package-lock.json" "$prefix/package-lock.json"
  cp "$DOTFILES_DIR/$1/.npmrc" "$prefix/.npmrc"
  # npm rejects `ci --prefix`: it resolves the lockfile from the current directory
  # and then refuses to install into a different tree, so the isolated install has
  # to run from inside the prefix itself (same rule as .github/workflows/npm-security.yml).
  (cd "$prefix" && mise exec -- npm ci)
}
audit_tools() {
  "$DOTFILES_DIR/scripts/npm-audit.sh" "$HOME/.local/share/$1"
  mise exec -- npm audit signatures --prefix "$HOME/.local/share/$1"
}

say "installing locked npm agent tools"
AGENT_TOOLS_PREFIX="$HOME/.local/share/agent-tools"
install_locked_tools agent-tools

# Pi is a first-party harness (decisions #34/#36): it deliberately rolls to the
# latest published release on every rebuild, like the official Claude Code,
# Codex and Grok installers — no pin, no cooldown. It is therefore installed
# on top of the pinned, lockfile-driven tools above rather than being listed
# in package.json/-lock.
# This is the one sanctioned latest-install; validate.sh exempts exactly it.
mise exec -- npm install --prefix "$AGENT_TOOLS_PREFIX" \
  @earendil-works/pi-coding-agent@latest

audit_tools agent-tools

# After the signature check, because this runs the downloaded Pi. A failure only
# warns here, so the rebuild finishes; doctor.sh then fails at its end.
if ! mise exec -- "$DOTFILES_DIR/scripts/use-installed-pi-libraries.sh" "$AGENT_TOOLS_PREFIX"; then
  printf '%s\n' "warning: carrying on with pi not switched to its installed libraries" >&2
fi

if [[ "$FIRSTMATE" == true ]]; then
  say "installing locked npm Firstmate tools"
  install_locked_tools firstmate-tools
  audit_tools firstmate-tools
fi

# Pi used to be installed separately by Bun. Remove the stale copy after the
# locked npm installation succeeds so it cannot shadow the Nix-managed wrapper.
if [[ -d "$HOME/.bun/install/global/node_modules/@earendil-works/pi-coding-agent" ]]; then
  bun remove --global @earendil-works/pi-coding-agent
fi

# Older revisions installed npm's Node-dependent bin links directly in
# ~/.local/bin, where they shadow the Nix-managed, pinned-Node wrappers.
for legacy_link in \
  "$HOME/.local/bin/gh-axi" \
  "$HOME/.local/bin/chrome-devtools-axi" \
  "$HOME/.local/bin/lavish-axi" \
  "$HOME/.local/bin/quota-axi" \
  "$HOME/.local/bin/tasks-axi"; do
  if [[ -L "$legacy_link" ]]; then
    rm "$legacy_link"
  fi
done

if [[ "$FIRSTMATE" == true ]]; then
  say "installing Firstmate agent distro"
  FIRSTMATE_DIR="$HOME/firstmate"
  if [[ ! -e "$FIRSTMATE_DIR" ]]; then
    (cd "$HOME" && gh-axi repo clone kunchenguid/firstmate)
  elif [[ -d "$FIRSTMATE_DIR/.git" ]] &&
    git -C "$FIRSTMATE_DIR" remote get-url origin 2>/dev/null | rg -q '(^|[:/])kunchenguid/firstmate(?:\.git)?$'; then
    say "Firstmate already exists; leaving its mutable clone unchanged"
  else
    printf '%s\n' "warning: $FIRSTMATE_DIR exists but is not the expected Firstmate clone; leaving it unchanged" >&2
  fi
fi

say "installing uv tools"
if ! uv tool list | rg -q '^batrachian-toad v0\.5\.35$'; then
  uv tool install --force batrachian-toad==0.5.35
fi
if ! uv tool list | rg -q '^interrogate v1\.7\.0$'; then
  uv tool install --force interrogate==1.7.0
fi

say "installing official agent CLIs"
"$DOTFILES_DIR/scripts/install-agent-clis.sh"

# The no-mistakes daemon takes its PATH from a login-shell probe at startup, so
# it only sees shell changes (such as mise's shims) after a restart. Without
# --force, restart refuses while pipeline runs are active; never interrupt them.
# The daemon is a LaunchAgent in the account's GUI (Aqua) session. An account
# without one, such as the mini's admin rebuilding over SSH while the agent
# account holds the console, cannot host it (launchctl exits 125), so skip.
if command -v no-mistakes >/dev/null 2>&1 &&
  ! launchctl print "gui/$(id -u)" >/dev/null 2>&1; then
  say "skipping the no-mistakes daemon restart: $USER has no GUI login session here"
elif command -v no-mistakes >/dev/null 2>&1; then
  say "restarting the no-mistakes daemon"
  if ! restart_output="$(no-mistakes daemon restart 2>&1)"; then
    if [[ "$restart_output" == *"active pipeline runs are in progress"* ]]; then
      printf '%s\n' "warning: skipped no-mistakes daemon restart because pipeline runs are active; run 'no-mistakes daemon restart' once they finish" >&2
    else
      printf '%s\n' "$restart_output" >&2
      exit 1
    fi
  fi
fi

say "user-scoped tools are current"
