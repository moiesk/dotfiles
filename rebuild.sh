#!/usr/bin/env bash
# Reapply the configuration after editing the repository.
set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"

usage() {
  cat <<'EOF'
usage: rebuild.sh [--yes] [--help]

Reapply the nix-darwin configuration with darwin-rebuild switch.

Before that preview, scripts/retire-harness-casks.sh uninstalls the Claude Code,
Codex, Grok and Antigravity CLI casks without --zap when they are installed but
no longer declared, after installing official copies for every account. The mini
has no Antigravity CLI, so there a stray cask is only removed. Zapping them
would delete ~/.claude.json and ~/.gemini/antigravity-cli, so this runs even
when --yes skips the preview.

Before switching, the strict Homebrew cleanup (cleanup = "zap") is previewed via
scripts/homebrew-preflight.sh, which lists undeclared formulae, casks, and taps
that the rebuild would remove and requires confirmation before proceeding.

The system closure is then built without activating it (darwin-rebuild build).
This build gate always runs and needs no sudo; a build failure aborts before the
switch mutates the running system. --yes never skips it.

  --yes, -y   Skip the Homebrew delta preview and confirmation. Only use this
              when homebrew.nix already declares everything you want to keep.
              Equivalent to setting REBUILD_YES=1.
  --help, -h  Show this help and exit.

With no opt-out and no interactive terminal, the preflight refuses to proceed
when undeclared items are present rather than silently zapping them.

After a successful switch, scripts/nix-gc.sh reclaims Nix store space at most
once every 7 days, keeping a 30-day rollback window. Set REBUILD_SKIP_GC=1 to
skip garbage collection for a single rebuild.
EOF
}

REBUILD_YES="${REBUILD_YES:-0}"
while [[ $# -gt 0 ]]; do
  case "$1" in
    -y | --yes)
      REBUILD_YES=1
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      printf 'error: unknown argument: %s\n\n' "$1" >&2
      usage >&2
      exit 2
      ;;
  esac
  shift
done

if [[ -e "$HOME/.dotfiles" && ! -L "$HOME/.dotfiles" ]]; then
  printf 'error: %s exists and is not a symlink\n' "$HOME/.dotfiles" >&2
  exit 1
fi

ln -sfn "$DOTFILES_DIR" "$HOME/.dotfiles"

HOST="$("$DOTFILES_DIR/scripts/host.sh")"
printf '==> host: %s\n' "$HOST"
"$DOTFILES_DIR/scripts/check-dotfiles-dir.sh" "$HOST"
"$DOTFILES_DIR/scripts/check-headless-account.sh" "$HOST"

if ! command -v darwin-rebuild >/dev/null 2>&1; then
  printf 'error: darwin-rebuild is missing; run ./bootstrap.sh first\n' >&2
  exit 1
fi

BREW_REV="$("$DOTFILES_DIR/scripts/update-homebrew.sh")"
# Build and switch against the same latest brew-src without writing flake.lock.
BREW_OVERRIDE=(--override-input brew-src "github:Homebrew/brew/$BREW_REV")

"$DOTFILES_DIR/scripts/retire-harness-casks.sh"

if [[ "$REBUILD_YES" == "1" ]]; then
  printf '==> skipping Homebrew cleanup preview (opt-out set)\n'
else
  printf '==> previewing strict Homebrew cleanup\n'
  "$DOTFILES_DIR/scripts/homebrew-preflight.sh"
fi

printf '==> building system closure (no activation)\n'
if ! darwin-rebuild build --flake "$DOTFILES_DIR#$HOST" "${BREW_OVERRIDE[@]}"; then
  printf 'error: the configuration failed to build; aborting before switch\n' >&2
  exit 1
fi

printf '==> applying nix-darwin configuration\n'
sudo darwin-rebuild switch --flake "$DOTFILES_DIR#$HOST" "${BREW_OVERRIDE[@]}"

"$DOTFILES_DIR/scripts/post-switch.sh"

# post-switch.sh installs into the account that runs it, and the mini's agent
# account has no sudo to rebuild, so run it for every other account Home
# Manager configures here. As in Home Manager's own activation, asuser runs it
# in that account's login session, where launchctl reaches its no-mistakes
# daemon; / is a working directory every account can read, unlike the admin's
# home.
home_user_names="$(nix eval --raw "$DOTFILES_DIR#darwinConfigurations.$HOST.config.home-manager.users" \
  --apply 'users: builtins.concatStringsSep " " (builtins.attrNames users)')"
read -r -a home_users <<<"$home_user_names"
for home_user in "${home_users[@]}"; do
  [[ "$home_user" != "$(id -un)" ]] || continue
  printf '==> installing user-scoped tools for %s\n' "$home_user"
  (cd / && sudo launchctl asuser "$(id -u "$home_user")" \
    sudo -u "$home_user" -H "$DOTFILES_DIR/scripts/post-switch.sh")
done

"$DOTFILES_DIR/scripts/nix-gc.sh"
"$DOTFILES_DIR/scripts/doctor.sh"
