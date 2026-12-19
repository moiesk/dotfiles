#!/usr/bin/env bash
# Print the flake host (darwinConfigurations.<host>) for this machine.
# Order: $DOTFILES_HOST, then /etc/dotfiles-host (written by every switch),
# then "mac". On a new machine's first run, set DOTFILES_HOST, for example
# `DOTFILES_HOST=mini ./bootstrap.sh`.
#
# --no-default skips the "mac" fallback and prints nothing when neither source
# names a host. bootstrap.sh uses it so a first run never applies the laptop's
# configuration to another Mac by accident.
set -euo pipefail

fallback=mac
case "${1:-}" in
  "") ;;
  --no-default) fallback="" ;;
  *)
    printf 'usage: host.sh [--no-default]\n' >&2
    exit 2
    ;;
esac

host="${DOTFILES_HOST:-}"
if [[ -z "$host" && -r /etc/dotfiles-host ]]; then
  host="$(tr -d '[:space:]' </etc/dotfiles-host)"
fi
host="${host:-$fallback}"
[[ -n "$host" ]] || exit 0

if [[ ! "$host" =~ ^[a-z0-9][a-z0-9-]*$ ]]; then
  printf 'error: invalid dotfiles host name: %s\n' "$host" >&2
  exit 1
fi
printf '%s\n' "$host"
