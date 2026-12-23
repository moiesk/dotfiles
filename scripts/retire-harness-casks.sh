#!/usr/bin/env bash
# Uninstall the Claude Code, Codex, Grok and Antigravity CLI casks before
# Homebrew's zap cleanup can see them as undeclared. The claude-code zap deletes
# ~/.claude.json and the antigravity-cli zap deletes ~/.gemini/antigravity-cli,
# so this never passes --zap. Every account gets the host's official copies
# first; the mini has no Antigravity CLI, so there a stray cask is only removed.
# Does nothing unless one of those casks is installed and no longer declared.
set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
say() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31m!!\033[0m %s\n' "$*" >&2; exit 1; }

RETIRED=(claude-code codex grok-build antigravity-cli)
# Tests point this at a stand-in so the gate never downloads an installer.
install_script="${DOTFILES_INSTALL_AGENT_CLIS:-$DOTFILES_DIR/scripts/install-agent-clis.sh}"

HOST="$("$DOTFILES_DIR/scripts/host.sh")"
[[ -n "$HOST" ]] || die "could not determine the dotfiles host"

brew="$("$DOTFILES_DIR/scripts/homebrew-bin.sh" "$HOST")"
[[ -n "$brew" ]] || exit 0

declared="$(nix eval --raw "$DOTFILES_DIR#darwinConfigurations.$HOST.config.homebrew.casks" \
  --apply 'casks: builtins.concatStringsSep "\n" (map (cask: let name = if builtins.isString cask then cask else cask.name; in baseNameOf name) casks)')"

if ! installed="$("$brew" list --cask)"; then
  die "could not list installed Homebrew casks; refusing to continue"
fi

to_retire=()
for cask in "${RETIRED[@]}"; do
  if printf '%s\n' "$installed" | grep -qx "$cask" \
    && ! printf '%s\n' "$declared" | grep -qx "$cask"; then
    to_retire+=("$cask")
  fi
done

if [[ "${#to_retire[@]}" -eq 0 ]]; then
  exit 0
fi

say "installing the official agent CLIs before removing Homebrew casks: ${to_retire[*]}"

home_user_names="$(nix eval --raw "$DOTFILES_DIR#darwinConfigurations.$HOST.config.home-manager.users" \
  --apply 'users: builtins.concatStringsSep " " (builtins.attrNames users)')"
[[ -n "$home_user_names" ]] || die "no Home Manager accounts to install"
read -r -a home_users <<<"$home_user_names"

# The installer picks its CLIs by host. sudo drops DOTFILES_HOST, and before a
# first switch there is no /etc/dotfiles-host, so hand the resolved host over.
current="$(id -un)"
for home_user in "${home_users[@]}"; do
  if [[ "$home_user" == "$current" ]]; then
    DOTFILES_HOST="$HOST" "$install_script"
  else
    # Same session handoff rebuild.sh uses for the other account's post-switch.
    (cd / && sudo launchctl asuser "$(id -u "$home_user")" \
      sudo -u "$home_user" -H /usr/bin/env DOTFILES_HOST="$HOST" "$install_script")
  fi
done

export HOMEBREW_NO_AUTO_UPDATE=1
export HOMEBREW_NO_ANALYTICS=1
export HOMEBREW_NO_ENV_HINTS=1
for cask in "${to_retire[@]}"; do
  say "uninstalling Homebrew cask $cask without zap"
  "$brew" uninstall --cask "$cask"
done
