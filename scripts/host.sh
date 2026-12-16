#!/usr/bin/env bash
# Print the flake host (darwinConfigurations.<host>) for this machine.
# Order: $DOTFILES_HOST, then /etc/dotfiles-host (written by every switch),
# then "mac". On a new machine's first run, set DOTFILES_HOST, for example
# `DOTFILES_HOST=mini ./bootstrap.sh`.
set -euo pipefail

host="${DOTFILES_HOST:-}"
if [[ -z "$host" && -r /etc/dotfiles-host ]]; then
  host="$(tr -d '[:space:]' </etc/dotfiles-host)"
fi
host="${host:-mac}"

if [[ ! "$host" =~ ^[a-z0-9][a-z0-9-]*$ ]]; then
  printf 'error: invalid dotfiles host name: %s\n' "$host" >&2
  exit 1
fi
printf '%s\n' "$host"
