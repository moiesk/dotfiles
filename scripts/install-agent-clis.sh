#!/usr/bin/env bash
# Install or update Claude Code, Codex and Grok for the account that runs this.
# Each vendor installer writes under $HOME. The restricted PATH keeps it from
# finding a Homebrew copy and from appending a PATH block to a shell file:
# those installers edit a startup file only when ~/.local/bin is off PATH or
# another copy is found.
set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
say() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31m!!\033[0m %s\n' "$*" >&2; exit 1; }

# Destination overrides would install outside the account home doctor checks.
unset CODEX_HOME CODEX_INSTALL_DIR GROK_HOME

INSTALLER_PATH="$HOME/.local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
# home.nix adds this directory to fpath before compinit. Keep the two in step.
COMPLETIONS="$HOME/.local/share/zsh/site-functions"
SETTINGS="$DOTFILES_DIR/home/.claude/settings.portable.json"

channel="$(sed -nE 's/^[[:space:]]*"autoUpdatesChannel"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p' "$SETTINGS")"
[[ -n "$channel" ]] || die "autoUpdatesChannel is missing from home/.claude/settings.portable.json"
[[ "$channel" =~ ^(stable|latest|[0-9]+\.[0-9]+\.[0-9]+(-[^[:space:]]+)?)$ ]] || die "unsupported Claude channel: $channel"

# A regular file here is a hand-made wrapper. The installer would replace it.
# Never overwrite an earlier backup: that would delete the only copy.
move_regular_aside() {
  local name="$1"
  local path="$HOME/.local/bin/$name"
  local backup="$HOME/.local/bin/${name}.dotfiles-backup"
  if [[ -f "$path" && ! -L "$path" ]]; then
    if [[ -e "$backup" || -L "$backup" ]]; then
      die "$backup already exists; leaving $path in place"
    fi
    mv "$path" "$backup"
    say "moved $path aside to ${name}.dotfiles-backup"
  fi
}

# True when the command is a symlink whose final target sits under root.
resolves_under() {
  local path="$1" root="$2" next="" dir="" seen=0
  [[ -L "$path" && -d "$root" ]] || return 1
  while [[ -L "$path" && "$seen" -lt 16 ]]; do
    next="$(readlink "$path")" || return 1
    if [[ "$next" != /* ]]; then
      dir="$(cd "$(dirname "$path")" && pwd -P)" || return 1
      next="$dir/$next"
    fi
    path="$next"
    seen=$((seen + 1))
  done
  [[ -e "$path" ]] || return 1
  dir="$(cd "$(dirname "$path")" && pwd -P)" || return 1
  root="$(cd "$root" && pwd -P)" || return 1
  path="$dir/$(basename "$path")"
  [[ "$path" == "$root" || "$path" == "$root"/* ]]
}

download() {
  curl --proto '=https' --tlsv1.2 -fsSL --retry 2 -o "$2" "$1"
}

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$HOME/.local/bin"

for name in claude codex grok agent; do
  move_regular_aside "$name"
done

if resolves_under "$HOME/.local/bin/claude" "$HOME/.local/share/claude"; then
  say "updating Claude Code"
  PATH="$INSTALLER_PATH" "$HOME/.local/bin/claude" update
else
  say "installing Claude Code ($channel)"
  download "https://claude.ai/install.sh" "$tmp/claude-install.sh"
  PATH="$INSTALLER_PATH" bash "$tmp/claude-install.sh" "$channel"
fi

if resolves_under "$HOME/.local/bin/codex" "$HOME/.codex/packages/standalone"; then
  say "updating Codex"
else
  say "installing Codex"
fi
# The installer skips the binary download when the standalone copy is current.
# codex update is not used: it restarts Codex's background server.
download "https://chatgpt.com/codex/install.sh" "$tmp/codex-install.sh"
PATH="$INSTALLER_PATH" CODEX_NON_INTERACTIVE=1 bash "$tmp/codex-install.sh"

if resolves_under "$HOME/.local/bin/grok" "$HOME/.grok"; then
  say "updating Grok"
  PATH="$INSTALLER_PATH" "$HOME/.local/bin/grok" update
else
  say "installing Grok"
  download "https://x.ai/cli/unified/install.sh" "$tmp/grok-install.sh"
  PATH="$INSTALLER_PATH" bash "$tmp/grok-install.sh"
fi

mkdir -p "$COMPLETIONS"
PATH="$INSTALLER_PATH" "$HOME/.local/bin/codex" completion zsh >"$tmp/_codex"
PATH="$INSTALLER_PATH" "$HOME/.local/bin/grok" completions zsh >"$tmp/_grok"
[[ -s "$tmp/_codex" && -s "$tmp/_grok" ]] || die "zsh completion output was empty"
mv "$tmp/_codex" "$COMPLETIONS/_codex"
mv "$tmp/_grok" "$COMPLETIONS/_grok"
say "wrote zsh completions to $COMPLETIONS"
