#!/usr/bin/env bash
# Install or update Claude Code, Codex and Grok, and on the laptop Antigravity
# CLI, for the account that runs this.
# Each vendor installer writes under $HOME. The restricted PATH keeps it from
# finding a Homebrew copy and from appending a PATH block to a shell file:
# the first three edit a startup file only when ~/.local/bin is off PATH or
# another copy is found. Antigravity's always edits one; see below.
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

HOST="$("$DOTFILES_DIR/scripts/host.sh")"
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

# True when path's canonical target sits in root. /bin/realpath is on sudo's
# secure_path, so the other account's handoff resolves links without a user PATH.
resolves_under() {
  local path="$1" root="$2" real="" real_root=""
  [[ -e "$path" || -L "$path" ]] || return 1
  [[ -d "$root" ]] || return 1
  real="$(/bin/realpath -q "$path")" || return 1
  real_root="$(/bin/realpath -q "$root")" || return 1
  [[ "$real" == "$real_root" || "$real" == "$real_root"/* ]]
}

# Apple's curl 8.14.1 exits 0 after a failed or cut-off download when --retry is
# set but the error is not one it retries, and half an installer would then run.
# --retry-all-errors keeps the real exit code.
download() {
  curl --proto '=https' --tlsv1.2 -fsSL --retry 2 --retry-all-errors -o "$2" "$1"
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

if [[ "$HOST" == "mac" ]]; then
  agy="$HOME/.local/bin/agy"
  if "$DOTFILES_DIR/scripts/check-official-agy.sh" "$agy"; then
    say "updating Antigravity CLI"
    PATH="$INSTALLER_PATH" "$agy" update
  else
    say "installing Antigravity CLI"
    download "https://antigravity.google/cli/install.sh" "$tmp/agy-install.sh"
    # The installer ends by adding PATH lines to ~/.zshrc and ~/.zprofile, even
    # with ~/.local/bin on PATH, and it rejects the --skip-path flag Google
    # documents. A throwaway HOME keeps it off the real files, and lets the
    # download be checked before it replaces anything. Without that HOME's bin
    # on PATH, it tells people to add the folder, deleted below, to their
    # shell profile.
    mkdir "$tmp/agy-home"
    staged="$tmp/agy-home/.local/bin/agy"
    HOME="$tmp/agy-home" PATH="${staged%/*}:$INSTALLER_PATH" bash "$tmp/agy-install.sh"
    "$DOTFILES_DIR/scripts/check-official-agy.sh" "$staged" ||
      die "the Antigravity installer did not produce Google's signed CLI"
    if [[ -L "$agy" ]]; then
      say "replacing the link $agy -> $(readlink "$agy")"
      rm "$agy"
    fi
    move_regular_aside agy
    mv "$staged" "$agy"
  fi
  "$DOTFILES_DIR/scripts/check-official-agy.sh" "$agy" ||
    die "$agy is not Google's standalone Antigravity CLI"
  say "Antigravity CLI is at $agy"
fi

mkdir -p "$COMPLETIONS"
PATH="$INSTALLER_PATH" "$HOME/.local/bin/codex" completion zsh >"$tmp/_codex"
PATH="$INSTALLER_PATH" "$HOME/.local/bin/grok" completions zsh >"$tmp/_grok"
[[ -s "$tmp/_codex" && -s "$tmp/_grok" ]] || die "zsh completion output was empty"
mv "$tmp/_codex" "$COMPLETIONS/_codex"
mv "$tmp/_grok" "$COMPLETIONS/_grok"
say "wrote zsh completions to $COMPLETIONS"
